import 'dart:async';
import 'dart:typed_data';

import '../security/crypto_service.dart';
import '../security/password_health.dart';
import '../security/record_crypto.dart';
import 'models.dart';
import 'uuid.dart';
import 'vault_store.dart';

/// Domain layer: CRUD, history, search and stats over the encrypted store.
///
/// - The vault key lives only in memory while unlocked; [lock] wipes it.
/// - Each operation works on its own copy of the key and wipes that copy.
/// - Account names and usernames are encrypted at rest, so search runs over an
///   in-memory index built at unlock time. The index never contains passwords.
/// - Operations are serialized, so read-modify-write sequences cannot interleave.
class VaultService {
  final VaultStore _store;
  final RecordCrypto _crypto;
  final int Function() _clock;
  final String Function() _newId;

  VaultService({
    required VaultStore store,
    required RecordCrypto crypto,
    int Function()? clock,
    String Function()? idGenerator,
  }) : _store = store,
       _crypto = crypto,
       _clock = clock ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch),
       _newId = idGenerator ?? generateUuidV4;

  Uint8List? _vk;
  int _epoch = 0;
  final Map<String, EntrySummary> _index = {};
  final Map<String, String> _digests =
      {}; // in-memory only, for reuse detection
  final List<String> _corrupt = [];
  Future<void> _tail = Future.value();

  bool get isUnlocked => _vk != null;

  /// Private copy of the vault key for the sync engine. The caller must wipe it.
  Uint8List? snapshotKey() {
    final k = _vk;
    return k == null ? null : Uint8List.fromList(k);
  }

  /// Records that failed to decrypt at unlock (corruption or wrong key).
  List<String> get corruptRecordIds => List.unmodifiable(_corrupt);

  // ---------------- lock / unlock ----------------

  Future<void> unlock(Uint8List vaultKey) async {
    lock();
    final vk = Uint8List.fromList(vaultKey);
    _vk = vk;
    await _rebuildIndex(vk, _epoch);
  }

  /// Rebuilds the search index from the store (after a sync changed records).
  Future<void> reload() => _exclusive(() async {
    final master = _vk;
    if (master == null) return;
    final vk = Uint8List.fromList(master);
    try {
      await _rebuildIndex(vk, _epoch);
    } finally {
      wipe(vk);
    }
  });

  Future<void> _rebuildIndex(Uint8List vk, int epoch) async {
    final index = <String, EntrySummary>{};
    final digests = <String, String>{};
    final corrupt = <String>[];
    for (final m in await _store.listMeta()) {
      if (epoch != _epoch) return; // locked again while loading
      final sealed = await _store.getCurrent(m.id);
      if (sealed == null) continue;
      try {
        final p = await _crypto.open(sealed, vk);
        index[m.id] = EntrySummary(
          id: m.id,
          name: p.name,
          username: p.username,
          version: m.currentVersion,
          createdAt: m.createdAt,
          updatedAt: m.updatedAt,
          weak: PasswordHealth.isWeak(p.password),
        );
        digests[m.id] = PasswordHealth.digest(p.password);
      } on CryptoException {
        corrupt.add(m.id);
      }
    }
    if (epoch != _epoch) return;
    _index
      ..clear()
      ..addAll(index);
    _digests
      ..clear()
      ..addAll(digests);
    _corrupt
      ..clear()
      ..addAll(corrupt);
  }

  void lock() {
    final k = _vk;
    if (k != null) wipe(k);
    _vk = null;
    _epoch++;
    _index.clear();
    _digests.clear();
    _corrupt.clear();
  }

  // ---------------- read ----------------

  /// Search over name and username. Every word you type must match somewhere
  /// ("git alice" finds GitHub with username alice). Results are ranked: names that
  /// start with the word first, then word starts, then anywhere in the name, then
  /// usernames. An empty query lists everything by name.
  List<EntrySummary> list({String query = ''}) {
    _requireUnlocked();
    final tokens = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    int rank(EntrySummary e) {
      if (tokens.isEmpty) return 0;
      final name = e.name.toLowerCase();
      final user = e.username.toLowerCase();
      var total = 0;
      for (final t in tokens) {
        if (name.startsWith(t)) {
          total += 0;
        } else if (name.contains(' $t')) {
          total += 1;
        } else if (name.contains(t)) {
          total += 2;
        } else if (user.startsWith(t)) {
          total += 3;
        } else if (user.contains(t)) {
          total += 4;
        } else {
          return -1; // this word matches nothing: not a result
        }
      }
      return total;
    }

    final scored =
        <(int, EntrySummary)>[
          for (final e in _index.values)
            if (rank(e) >= 0) (rank(e), e),
        ]..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          return c != 0
              ? c
              : a.$2.name.toLowerCase().compareTo(b.$2.name.toLowerCase());
        });
    return [for (final x in scored) x.$2];
  }

  VaultStats stats({int recent = 5}) {
    _requireUnlocked();
    final all = _index.values.toList();
    final added = [...all]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final modified = all.where((e) => e.version > 1).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final counts = <String, int>{};
    for (final d in _digests.values) {
      counts[d] = (counts[d] ?? 0) + 1;
    }
    final reused = _digests.values.where((d) => counts[d]! > 1).length;
    final weak = all.where((e) => e.weak).length;
    return VaultStats(
      total: all.length,
      weakCount: weak,
      reusedCount: reused,
      healthScore: PasswordHealth.score(
        total: all.length,
        weak: weak,
        reused: reused,
      ),
      recentlyAdded: added.take(recent).toList(),
      recentlyModified: modified.take(recent).toList(),
    );
  }

  Future<VaultEntry> reveal(String id) => _run((vk, _) async {
    final meta = await _liveMeta(id);
    final sealed = await _store.getCurrent(id);
    if (sealed == null) throw EntryNotFoundException(id);
    final p = await _crypto.open(sealed, vk);
    return _entry(meta, p, meta.currentVersion, meta.updatedAt);
  });

  Future<List<HistoryItem>> history(String id) => _run((vk, _) async {
    final meta = await _liveMeta(id);
    return [
      for (final v in await _store.listVersions(id))
        HistoryItem(
          version: v.version,
          createdAt: v.createdAt,
          isCurrent: v.version == meta.currentVersion,
        ),
    ];
  });

  Future<VaultEntry> revealVersion(String id, int version) =>
      _run((vk, _) async {
        final meta = await _liveMeta(id);
        final sealed = await _store.getVersion(id, version);
        if (sealed == null) {
          throw const VaultException('That version is no longer retained');
        }
        final info = (await _store.listVersions(id))
            .firstWhere((v) => v.version == version);
        final p = await _crypto.open(sealed, vk);
        return _entry(meta, p, version, info.createdAt);
      });

  // ---------------- write ----------------

  Future<String> create({
    required String name,
    String username = '',
    required String password,
    String notes = '',
  }) => _run((vk, epoch) async {
    if (name.trim().isEmpty) {
      throw const VaultException('Account name is required');
    }
    if (password.isEmpty) {
      throw const VaultException('Password is required');
    }
    final id = _newId();
    final now = _clock();
    final payload = RecordPayload(
      name: name.trim(),
      username: username.trim(),
      password: password,
      notes: notes,
    );
    final sealed = await _crypto.seal(
      recordId: id,
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    await _store.insertRecord(sealed, now: now);
    if (epoch == _epoch) _put(id, payload, 1, now, now);
    return id;
  });

  /// Any change creates a new version with a NEW random DEK; the previous
  /// version moves into history.
  Future<void> update(
    String id, {
    String? name,
    String? username,
    String? password,
    String? notes,
  }) => _run((vk, epoch) async {
    final meta = await _liveMeta(id);
    final cur = await _openCurrent(id, vk);
    final next = RecordPayload(
      name: (name ?? cur.name).trim(),
      username: (username ?? cur.username).trim(),
      password: password ?? cur.password,
      notes: notes ?? cur.notes,
    );
    if (next.name.isEmpty) {
      throw const VaultException('Account name is required');
    }
    if (next.password.isEmpty) {
      throw const VaultException('Password is required');
    }
    if (next.name == cur.name &&
        next.username == cur.username &&
        next.password == cur.password &&
        next.notes == cur.notes) {
      return; // nothing changed, no new version
    }
    await _writeNextVersion(meta, next, vk, epoch);
  });

  /// Restoring creates a NEW current version holding the old content; history
  /// is never rewritten.
  Future<void> restore(String id, int version) => _run((vk, epoch) async {
    final meta = await _liveMeta(id);
    if (version == meta.currentVersion) {
      throw const VaultException('That version is already current');
    }
    final sealed = await _store.getVersion(id, version);
    if (sealed == null) {
      throw const VaultException('That version is no longer retained');
    }
    final old = await _crypto.open(sealed, vk);
    await _writeNextVersion(meta, old, vk, epoch);
  });

  Future<void> delete(String id) => _run((vk, epoch) async {
    await _liveMeta(id);
    await _store.tombstone(id, now: _clock());
    _index.remove(id);
    _digests.remove(id);
  });

  Future<int> getHistoryLimit() => _store.getHistoryLimit();
  Future<void> setHistoryLimit(int limit) =>
      _exclusive(() => _store.setHistoryLimit(limit));

  // ---------------- internals ----------------

  Future<void> _writeNextVersion(
    RecordMeta meta,
    RecordPayload payload,
    Uint8List vk,
    int epoch,
  ) async {
    final version = meta.currentVersion + 1;
    final now = _clock();
    final sealed = await _crypto.seal(
      recordId: meta.id,
      version: version,
      payload: payload,
      vaultKey: vk,
    );
    await _store.addVersion(
      sealed,
      now: now,
      keepHistory: await _store.getHistoryLimit(),
    );
    if (epoch == _epoch) {
      _put(meta.id, payload, version, meta.createdAt, now);
    }
  }

  Future<RecordPayload> _openCurrent(String id, Uint8List vk) async {
    final sealed = await _store.getCurrent(id);
    if (sealed == null) throw EntryNotFoundException(id);
    return _crypto.open(sealed, vk);
  }

  Future<RecordMeta> _liveMeta(String id) async {
    final m = await _store.getMeta(id);
    if (m == null || m.deleted) throw EntryNotFoundException(id);
    return m;
  }

  void _put(String id, RecordPayload p, int version, int created, int updated) {
    _index[id] = EntrySummary(
      id: id,
      name: p.name,
      username: p.username,
      version: version,
      createdAt: created,
      updatedAt: updated,
      weak: PasswordHealth.isWeak(p.password),
    );
    _digests[id] = PasswordHealth.digest(p.password);
  }

  VaultEntry _entry(
    RecordMeta m,
    RecordPayload p,
    int version,
    int updatedAt,
  ) => VaultEntry(
    id: m.id,
    name: p.name,
    username: p.username,
    password: p.password,
    notes: p.notes,
    version: version,
    createdAt: m.createdAt,
    updatedAt: updatedAt,
  );

  void _requireUnlocked() {
    if (_vk == null) throw const VaultLockedException();
  }

  Future<T> _run<T>(Future<T> Function(Uint8List vk, int epoch) body) =>
      _exclusive(() async {
        final master = _vk;
        if (master == null) throw const VaultLockedException();
        final vk = Uint8List.fromList(
          master,
        ); // private copy for this operation
        final epoch = _epoch;
        try {
          return await body(vk, epoch);
        } finally {
          wipe(vk);
        }
      });

  Future<T> _exclusive<T>(Future<T> Function() f) {
    final c = Completer<T>();
    final prev = _tail;
    _tail = c.future.then((_) {}, onError: (_) {});
    prev.then((_) async {
      try {
        c.complete(await f());
      } catch (e, s) {
        c.completeError(e, s);
      }
    });
    return c.future;
  }
}
