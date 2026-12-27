import '../security/record_crypto.dart';
import 'uuid.dart';
import 'vault_store.dart';

class _Rec {
  RecordMeta meta;
  final Map<int, StoredVersion> versions = {};
  _Rec(this.meta);
}

/// Reference implementation of [VaultStore] used for fast tests that need no
/// native SQLite. Must behave exactly like [SqliteVaultStore]; both run the
/// same contract tests.
class InMemoryVaultStore implements VaultStore {
  final Map<String, _Rec> _recs = {};
  final Map<String, OutboxItem> _outbox = {};
  final Map<String, String> _kv = {};

  void _queue(String id, OutboxOp op, int version, int now) =>
      _outbox[id] = OutboxItem(id, op, version, now);

  void _prune(_Rec r, int keep) {
    final sorted = r.versions.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final v in sorted.skip(keep + 1)) {
      r.versions.remove(v);
    }
  }

  @override
  Future<String> deviceId() async => _kv['device_id'] ??= generateUuidV4();

  @override
  Future<void> insertRecord(SealedRecord first, {required int now}) async {
    if (first.version != 1) {
      throw const StoreConflictException('First version must be 1');
    }
    if (_recs.containsKey(first.recordId)) {
      throw StoreConflictException('Record exists: ${first.recordId}');
    }
    final dev = await deviceId();
    final r = _Rec(
      RecordMeta(
        id: first.recordId,
        currentVersion: 1,
        createdAt: now,
        updatedAt: now,
        deleted: false,
        lastDeviceId: dev,
      ),
    );
    r.versions[1] = StoredVersion(first, now);
    _recs[first.recordId] = r;
    _queue(first.recordId, OutboxOp.upsert, 1, now);
  }

  @override
  Future<void> addVersion(
    SealedRecord next, {
    required int now,
    required int keepHistory,
  }) async {
    final r = _recs[next.recordId];
    if (r == null || r.meta.deleted) {
      throw StoreConflictException('No live record: ${next.recordId}');
    }
    if (next.version != r.meta.currentVersion + 1) {
      throw StoreConflictException(
        'Expected version ${r.meta.currentVersion + 1}, got ${next.version}',
      );
    }
    final dev = await deviceId();
    r.versions[next.version] = StoredVersion(next, now);
    r.meta = RecordMeta(
      id: r.meta.id,
      currentVersion: next.version,
      createdAt: r.meta.createdAt,
      updatedAt: now,
      deleted: false,
      syncedVersion: r.meta.syncedVersion,
      lastDeviceId: dev,
    );
    _prune(r, keepHistory);
    _queue(next.recordId, OutboxOp.upsert, next.version, now);
  }

  @override
  Future<void> tombstone(String id, {required int now}) async {
    final r = _recs[id];
    if (r == null || r.meta.deleted) {
      throw StoreConflictException('No live record: $id');
    }
    final dev = await deviceId();
    final v = r.meta.currentVersion + 1;
    r.versions.clear();
    r.meta = RecordMeta(
      id: id,
      currentVersion: v,
      createdAt: r.meta.createdAt,
      updatedAt: now,
      deleted: true,
      deletedAt: now,
      syncedVersion: r.meta.syncedVersion,
      lastDeviceId: dev,
    );
    _queue(id, OutboxOp.delete, v, now);
  }

  @override
  Future<RecordMeta?> getMeta(String id) async => _recs[id]?.meta;

  @override
  Future<List<RecordMeta>> listMeta({bool includeDeleted = false}) async {
    return _recs.values
        .map((r) => r.meta)
        .where((m) => includeDeleted || !m.deleted)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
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
    return r.versions.entries
        .map((e) => VersionInfo(e.key, e.value.createdAt))
        .toList()
      ..sort((a, b) => b.version.compareTo(a.version));
  }

  @override
  Future<List<StoredVersion>> allVersions(String id) async {
    final r = _recs[id];
    if (r == null) return [];
    final keys = r.versions.keys.toList()..sort();
    return [for (final k in keys) r.versions[k]!];
  }

  @override
  Future<int> getHistoryLimit() async =>
      int.parse(_kv['history_limit'] ?? '${VaultStore.defaultHistoryLimit}');

  @override
  Future<void> setHistoryLimit(int limit) async {
    if (limit < 0 || limit > VaultStore.maxHistoryLimit) {
      throw ArgumentError(
        'History limit must be 0..${VaultStore.maxHistoryLimit}',
      );
    }
    _kv['history_limit'] = '$limit';
    for (final r in _recs.values) {
      _prune(r, limit);
    }
  }

  @override
  Future<void> replaceRecord(ReplaceRecord req) async {
    final r = _Rec(
      RecordMeta(
        id: req.id,
        currentVersion: req.version,
        createdAt: req.createdAt,
        updatedAt: req.updatedAt,
        deleted: req.deleted,
        deletedAt: req.deleted ? req.updatedAt : null,
        syncedVersion: req.syncedVersion,
        lastDeviceId: req.deviceId,
      ),
    );
    for (final v in req.versions) {
      r.versions[v.sealed.version] = v;
    }
    if (!req.deleted) _prune(r, await getHistoryLimit());
    _recs[req.id] = r;
    if (req.queueUpload) {
      _queue(
        req.id,
        req.deleted ? OutboxOp.delete : OutboxOp.upsert,
        req.version,
        req.updatedAt,
      );
    } else {
      _outbox.remove(req.id);
    }
  }

  @override
  Future<List<OutboxItem>> pendingOutbox() async =>
      _outbox.values.toList()..sort((a, b) => a.queuedAt.compareTo(b.queuedAt));

  @override
  Future<OutboxItem?> outboxFor(String id) async => _outbox[id];

  @override
  Future<void> markSynced(String id, int version) async {
    final r = _recs[id];
    if (r != null && r.meta.syncedVersion < version) {
      final m = r.meta;
      r.meta = RecordMeta(
        id: m.id,
        currentVersion: m.currentVersion,
        createdAt: m.createdAt,
        updatedAt: m.updatedAt,
        deleted: m.deleted,
        deletedAt: m.deletedAt,
        syncedVersion: version,
        lastDeviceId: m.lastDeviceId,
      );
    }
    await ackOutbox(id, version);
  }

  @override
  Future<void> ackOutbox(String recordId, int version) async {
    if (_outbox[recordId]?.version == version) _outbox.remove(recordId);
  }

  @override
  Future<int> getSyncCursor() async => int.parse(_kv['sync_cursor'] ?? '0');

  @override
  Future<void> setSyncCursor(int cursor) async =>
      _kv['sync_cursor'] = '$cursor';

  @override
  Future<String?> getKv(String key) async => _kv[key];

  @override
  Future<void> setKv(String key, String value) async => _kv[key] = value;

  @override
  Future<void> close() async {}
}
