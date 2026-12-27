import 'record_crypto.dart';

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
  const RecordMeta({
    required this.id,
    required this.currentVersion,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
    this.deletedAt,
  });
}

class VersionInfo {
  final int version;
  final int createdAt;
  const VersionInfo(this.version, this.createdAt);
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
  Future<void> addVersion(SealedRecord next,
      {required int now, required int keepHistory});

  /// Replaces the record with a tombstone: ciphertext versions are deleted and
  /// the version number is bumped so the deletion wins over older edits.
  Future<void> tombstone(String id, {required int now});

  Future<RecordMeta?> getMeta(String id);
  Future<List<RecordMeta>> listMeta({bool includeDeleted = false});
  Future<SealedRecord?> getCurrent(String id);
  Future<SealedRecord?> getVersion(String id, int version);
  Future<List<VersionInfo>> listVersions(String id); // newest first

  Future<int> getHistoryLimit();
  Future<void> setHistoryLimit(int limit); // prunes existing records too

  Future<List<OutboxItem>> pendingOutbox();

  /// Removes the pending item only if it still refers to [version]; if the
  /// record changed again while syncing, the newer item stays queued.
  Future<void> ackOutbox(String recordId, int version);

  Future<void> close();
}
