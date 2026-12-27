import '../security/record_crypto.dart';

class StoreConflictException implements Exception {
  final String message;
  const StoreConflictException(this.message);
  @override
  String toString() => 'StoreConflictException: $message';
}

class RecordMeta {
  final String id;
  final int currentVersion;
  final int createdAt;
  final int updatedAt;
  final bool deleted;
  final int? deletedAt;

  /// Highest version known to exist on the server for this record (0 = never uploaded).
  final int syncedVersion;

  /// Device that wrote the current version.
  final String? lastDeviceId;

  const RecordMeta({
    required this.id,
    required this.currentVersion,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
    this.deletedAt,
    this.syncedVersion = 0,
    this.lastDeviceId,
  });
}

class VersionInfo {
  final int version;
  final int createdAt;
  const VersionInfo(this.version, this.createdAt);
}

/// An encrypted version together with the time it was written.
class StoredVersion {
  final SealedRecord sealed;
  final int createdAt;
  const StoredVersion(this.sealed, this.createdAt);
}

/// Full replacement of one record's local state (used by sync).
class ReplaceRecord {
  final String id;
  final int version;
  final bool deleted;
  final int createdAt;
  final int updatedAt;
  final String deviceId;
  final List<StoredVersion> versions; // ascending; empty for tombstones
  final int syncedVersion;

  /// true: the result still has to be uploaded (queues an outbox item).
  /// false: the result equals the server state (clears any outbox item).
  final bool queueUpload;

  const ReplaceRecord({
    required this.id,
    required this.version,
    required this.deleted,
    required this.createdAt,
    required this.updatedAt,
    required this.deviceId,
    required this.versions,
    required this.syncedVersion,
    required this.queueUpload,
  });
}

enum OutboxOp { upsert, delete }

/// One pending sync operation per record (later changes replace earlier ones).
class OutboxItem {
  final String recordId;
  final OutboxOp op;
  final int version; // record version when queued
  final int queuedAt;
  const OutboxItem(this.recordId, this.op, this.version, this.queuedAt);
}

/// Storage of ENCRYPTED records only. Nothing here ever sees plaintext or keys.
/// Every mutating method is atomic: the record change and its outbox entry are
/// committed together or not at all.
abstract class VaultStore {
  static const int defaultHistoryLimit = 10;
  static const int maxHistoryLimit = 100;

  /// First version (must be version 1). Throws [StoreConflictException] if the id exists.
  Future<void> insertRecord(SealedRecord first, {required int now});

  /// Adds version current+1, then keeps only the newest [keepHistory] older versions.
  Future<void> addVersion(
    SealedRecord next, {
    required int now,
    required int keepHistory,
  });

  /// Replaces the record with a tombstone: ciphertext versions are deleted and
  /// the version number is bumped so the deletion wins over older edits.
  Future<void> tombstone(String id, {required int now});

  Future<RecordMeta?> getMeta(String id);
  Future<List<RecordMeta>> listMeta({bool includeDeleted = false});
  Future<SealedRecord?> getCurrent(String id);
  Future<SealedRecord?> getVersion(String id, int version);
  Future<List<VersionInfo>> listVersions(String id); // newest first
  Future<List<StoredVersion>> allVersions(String id); // oldest first

  Future<int> getHistoryLimit();
  Future<void> setHistoryLimit(int limit); // prunes existing records too

  // ---- sync support ----
  Future<void> replaceRecord(ReplaceRecord r);
  Future<List<OutboxItem>> pendingOutbox();
  Future<OutboxItem?> outboxFor(String id);

  /// Records that [version] is on the server, and clears the pending outbox item
  /// only if it still refers to that same version.
  Future<void> markSynced(String id, int version);

  /// Removes the pending item only if it still refers to [version].
  Future<void> ackOutbox(String recordId, int version);

  Future<int> getSyncCursor();
  Future<void> setSyncCursor(int cursor);

  /// Random id identifying this installation (used for conflict tie-breaks).
  Future<String> deviceId();

  /// Small non-secret key/value storage (cached key bundles, etc.).
  Future<String?> getKv(String key);
  Future<void> setKv(String key, String value);

  Future<void> close();
}
