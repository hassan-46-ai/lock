import '../security/crypto_service.dart';
import '../security/record_crypto.dart';
import '../security/vault_keys.dart';
import '../vault/vault_store.dart';

/// One encrypted version as stored in the cloud.
class RemoteVersion {
  final int version;
  final int createdAt;
  final EncryptedBlob payload;
  final EncryptedBlob dek;
  const RemoteVersion(this.version, this.createdAt, this.payload, this.dek);
}

/// One record as stored in the cloud. Everything sensitive is inside the
/// encrypted blobs; the cloud sees only ids, version numbers and timestamps.
class RemoteRecord {
  final String id;
  final int version;
  final bool deleted;
  final int createdAt;
  final int updatedAt;
  final String deviceId;
  final List<RemoteVersion> versions; // ascending; empty for tombstones

  const RemoteRecord({
    required this.id,
    required this.version,
    required this.deleted,
    required this.createdAt,
    required this.updatedAt,
    required this.deviceId,
    required this.versions,
  });

  factory RemoteRecord.fromLocal(RecordMeta m, List<StoredVersion> versions) =>
      RemoteRecord(
        id: m.id,
        version: m.currentVersion,
        deleted: m.deleted,
        createdAt: m.createdAt,
        updatedAt: m.updatedAt,
        deviceId: m.lastDeviceId ?? '',
        versions: [
          for (final v in versions)
            RemoteVersion(
              v.sealed.version,
              v.createdAt,
              v.sealed.payload,
              v.sealed.wrappedDek,
            ),
        ],
      );

  List<StoredVersion> toStored() => [
    for (final v in versions)
      StoredVersion(
        SealedRecord(
          recordId: id,
          version: v.version,
          payload: v.payload,
          wrappedDek: v.dek,
        ),
        v.createdAt,
      ),
  ];

  /// Firestore document body (the repository adds the server timestamp).
  Map<String, dynamic> toMap() => {
    'v': version,
    'deleted': deleted,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'deviceId': deviceId,
    'versions': {
      for (final v in versions)
        '${v.version}': {
          'at': v.createdAt,
          'p': v.payload.toJson(),
          'd': v.dek.toJson(),
        },
    },
  };

  factory RemoteRecord.fromMap(String id, Map<String, dynamic> m) {
    final raw = (m['versions'] as Map?)?.cast<String, dynamic>() ?? {};
    final list = [
      for (final e in raw.entries)
        RemoteVersion(
          int.parse(e.key),
          ((e.value as Map)['at'] as num).toInt(),
          EncryptedBlob.fromJson(
            ((e.value as Map)['p'] as Map).cast<String, dynamic>(),
          ),
          EncryptedBlob.fromJson(
            ((e.value as Map)['d'] as Map).cast<String, dynamic>(),
          ),
        ),
    ]..sort((a, b) => a.version.compareTo(b.version));
    return RemoteRecord(
      id: id,
      version: (m['v'] as num).toInt(),
      deleted: m['deleted'] as bool,
      createdAt: (m['createdAt'] as num).toInt(),
      updatedAt: (m['updatedAt'] as num).toInt(),
      deviceId: m['deviceId'] as String,
      versions: list,
    );
  }
}

/// A page of changes. [newCursor] is the server-side commit time (microseconds)
/// of the newest record returned.
class RemoteChanges {
  final List<RemoteRecord> records;
  final int newCursor;
  final bool hasMore;
  const RemoteChanges(this.records, this.newCursor, {this.hasMore = false});
}

/// The wrapped vault keys stored in the cloud. The cloud cannot unwrap them.
class KeyBundles {
  final PassphraseBundle passphrase;
  final RecoveryBundle recovery;
  const KeyBundles(this.passphrase, this.recovery);

  Map<String, dynamic> toMap() => {
    'schema': 1,
    'passphrase': passphrase.toJson(),
    'recovery': recovery.toJson(),
    'updatedAt': DateTime.now().toUtc().millisecondsSinceEpoch,
  };

  factory KeyBundles.fromMap(Map<String, dynamic> m) => KeyBundles(
    PassphraseBundle.fromJson((m['passphrase'] as Map).cast<String, dynamic>()),
    RecoveryBundle.fromJson((m['recovery'] as Map).cast<String, dynamic>()),
  );
}
