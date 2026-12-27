import 'package:cloud_firestore/cloud_firestore.dart';

import 'remote_models.dart';
import 'remote_vault.dart';

/// Firestore layout (all under the signed-in user's own path):
///   users/{uid}/vault/meta        wrapped key bundles
///   users/{uid}/records/{id}      one document per account, ciphertext only
class FirestoreRemoteVault implements RemoteVault {
  final FirebaseFirestore _db;
  final String _uid;
  static const int pageSize = 200;

  FirestoreRemoteVault(this._db, this._uid);

  DocumentReference<Map<String, dynamic>> get _meta =>
      _db.collection('users').doc(_uid).collection('vault').doc('meta');

  CollectionReference<Map<String, dynamic>> get _records =>
      _db.collection('users').doc(_uid).collection('records');

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on FirebaseException catch (e) {
      if (const {
        'unavailable',
        'deadline-exceeded',
        'network-request-failed',
      }.contains(e.code)) {
        throw RemoteUnavailable(e.code);
      }
      rethrow;
    }
  }

  @override
  Future<KeyBundles?> fetchKeyBundles() => _guard(() async {
    final snap = await _meta.get(const GetOptions(source: Source.server));
    final data = snap.data();
    return data == null ? null : KeyBundles.fromMap(data);
  });

  @override
  Future<void> putKeyBundles(KeyBundles bundles) => _guard(() async {
    // Security rules allow create only: existing bundles can never be replaced.
    await _meta.set(bundles.toMap());
  });

  static int _micros(Timestamp t) =>
      t.seconds * 1000000 + t.nanoseconds ~/ 1000;
  static Timestamp _ts(int micros) =>
      Timestamp(micros ~/ 1000000, (micros % 1000000) * 1000);

  @override
  Future<RemoteChanges> fetchChanges(int cursor) => _guard(() async {
    // Source.server: a stale cached answer must never advance the cursor.
    final snap = await _records
        .where('syncedAt', isGreaterThan: _ts(cursor))
        .orderBy('syncedAt')
        .limit(pageSize)
        .get(const GetOptions(source: Source.server));
    var newCursor = cursor;
    final out = <RemoteRecord>[];
    for (final d in snap.docs) {
      out.add(RemoteRecord.fromMap(d.id, d.data()));
      final at = d.data()['syncedAt'];
      if (at is Timestamp) {
        final m = _micros(at);
        if (m > newCursor) newCursor = m;
      }
    }
    return RemoteChanges(out, newCursor, hasMore: snap.docs.length >= pageSize);
  });

  @override
  Future<void> push(
    RemoteRecord record, {
    required int expectedRemoteVersion,
  }) => _guard(() async {
    final ref = _records.doc(record.id);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final remoteVersion = snap.exists
          ? (snap.data()!['v'] as num).toInt()
          : 0;
      if (remoteVersion != expectedRemoteVersion) {
        throw PushRejected(record.id);
      }
      tx.set(ref, {
        ...record.toMap(),
        'syncedAt': FieldValue.serverTimestamp(),
      });
    });
  });
}
