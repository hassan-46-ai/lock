import 'dart:convert';

import 'package:lock/sync/remote_models.dart';
import 'package:lock/sync/remote_vault.dart';

/// In-memory server with the same semantics as the Firestore implementation:
/// optimistic version check on push, commit-time cursor, ciphertext only.
class FakeRemoteVault implements RemoteVault {
  final Map<String, Map<String, dynamic>> docs = {};
  final Map<String, int> _committedAt = {};
  KeyBundles? bundles;
  bool online = true;
  int pageSize;
  int _clock = 0;
  int pushCount = 0;

  FakeRemoteVault({this.pageSize = 1000});

  void _check() {
    if (!online) throw const RemoteUnavailable('offline');
  }

  @override
  Future<KeyBundles?> fetchKeyBundles() async {
    _check();
    return bundles;
  }

  @override
  Future<void> putKeyBundles(KeyBundles b) async {
    _check();
    if (bundles != null) throw StateError('bundles already exist');
    bundles = b;
  }

  @override
  Future<RemoteChanges> fetchChanges(int cursor) async {
    _check();
    final ids = _committedAt.entries.where((e) => e.value > cursor).toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    final page = ids.take(pageSize).toList();
    final records = [
      for (final e in page) RemoteRecord.fromMap(e.key, docs[e.key]!),
    ];
    return RemoteChanges(
      records,
      page.isEmpty ? cursor : page.last.value,
      hasMore: ids.length > page.length,
    );
  }

  @override
  Future<void> push(
    RemoteRecord record, {
    required int expectedRemoteVersion,
  }) async {
    _check();
    final current = docs[record.id]?['v'] as int? ?? 0;
    if (current != expectedRemoteVersion) throw PushRejected(record.id);
    // JSON round trip, like a real backend: catches serialisation bugs.
    docs[record.id] =
        jsonDecode(jsonEncode(record.toMap())) as Map<String, dynamic>;
    _committedAt[record.id] = ++_clock;
    pushCount++;
  }
}

class RemoteRecordFactory {
  static RemoteRecord from(dynamic meta, dynamic versions) =>
      RemoteRecord.fromLocal(meta, versions);
}
