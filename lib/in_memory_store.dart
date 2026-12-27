import 'record_crypto.dart';
import 'vault_store.dart';

class _Ver {
  final SealedRecord sealed;
  final int createdAt;
  _Ver(this.sealed, this.createdAt);
}

class _Rec {
  RecordMeta meta;
  final Map<int, _Ver> versions = {};
  _Rec(this.meta);
}

/// Reference implementation of [VaultStore] used for fast tests that need no
/// native SQLite. Must behave exactly like [SqliteVaultStore]; both run the
/// same contract tests.
class InMemoryVaultStore implements VaultStore {
  final Map<String, _Rec> _recs = {};
  final Map<String, OutboxItem> _outbox = {};
  int _limit = VaultStore.defaultHistoryLimit;

  void _queue(String id, OutboxOp op, int version, int now) =>
      _outbox[id] = OutboxItem(id, op, version, now);

  void _prune(_Rec r, int keep) {
    final sorted = r.versions.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final v in sorted.skip(keep + 1)) {
      r.versions.remove(v);
    }
  }

  @override
  Future<void> insertRecord(SealedRecord first, {required int now}) async {
    if (first.version != 1) {
      throw const StoreConflictException('First version must be 1');
    }
    if (_recs.containsKey(first.recordId)) {
      throw StoreConflictException('Record exists: ${first.recordId}');
    }
    final r = _Rec(RecordMeta(
        id: first.recordId,
        currentVersion: 1,
        createdAt: now,
        updatedAt: now,
        deleted: false));
    r.versions[1] = _Ver(first, now);
    _recs[first.recordId] = r;
    _queue(first.recordId, OutboxOp.upsert, 1, now);
  }

  @override
  Future<void> addVersion(SealedRecord next,
      {required int now, required int keepHistory}) async {
    final r = _recs[next.recordId];
    if (r == null || r.meta.deleted) {
      throw StoreConflictException('No live record: ${next.recordId}');
    }
    if (next.version != r.meta.currentVersion + 1) {
      throw StoreConflictException(
          'Expected version ${r.meta.currentVersion + 1}, got ${next.version}');
    }
    r.versions[next.version] = _Ver(next, now);
    r.meta = RecordMeta(
        id: r.meta.id,
        currentVersion: next.version,
        createdAt: r.meta.createdAt,
        updatedAt: now,
        deleted: false);
    _prune(r, keepHistory);
    _queue(next.recordId, OutboxOp.upsert, next.version, now);
  }

  @override
  Future<void> tombstone(String id, {required int now}) async {
    final r = _recs[id];
    if (r == null || r.meta.deleted) {
      throw StoreConflictException('No live record: $id');
    }
    final v = r.meta.currentVersion + 1;
    r.versions.clear();
    r.meta = RecordMeta(
        id: id,
        currentVersion: v,
        createdAt: r.meta.createdAt,
        updatedAt: now,
        deleted: true,
        deletedAt: now);
    _queue(id, OutboxOp.delete, v, now);
  }

  @override
  Future<RecordMeta?> getMeta(String id) async => _recs[id]?.meta;

  @override
  Future<List<RecordMeta>> listMeta({bool includeDeleted = false}) async {
    final l = _recs.values
        .map((r) => r.meta)
        .where((m) => includeDeleted || !m.deleted)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return l;
  }

  @override
  Future<SealedRecord?> getCurrent(String id) async {
    final r = _recs[id];
    if (r == null || r.meta.deleted) return null;
    return r.versions[r.meta.currentVersion]?.sealed;
  }

  @override
  Future<SealedRecord?> getVersion(String id, int version) async =>
      _recs[id]?.versions[version]?.sealed;

  @override
  Future<List<VersionInfo>> listVersions(String id) async {
    final r = _recs[id];
    if (r == null) return [];
    final l = r.versions.entries
        .map((e) => VersionInfo(e.key, e.value.createdAt))
        .toList()
      ..sort((a, b) => b.version.compareTo(a.version));
    return l;
  }

  @override
  Future<int> getHistoryLimit() async => _limit;

  @override
  Future<void> setHistoryLimit(int limit) async {
    if (limit < 0 || limit > VaultStore.maxHistoryLimit) {
      throw ArgumentError('History limit must be 0..${VaultStore.maxHistoryLimit}');
    }
    _limit = limit;
    for (final r in _recs.values) {
      _prune(r, limit);
    }
  }

  @override
  Future<List<OutboxItem>> pendingOutbox() async =>
      _outbox.values.toList()..sort((a, b) => a.queuedAt.compareTo(b.queuedAt));

  @override
  Future<void> ackOutbox(String recordId, int version) async {
    if (_outbox[recordId]?.version == version) _outbox.remove(recordId);
  }

  @override
  Future<void> close() async {}
}
