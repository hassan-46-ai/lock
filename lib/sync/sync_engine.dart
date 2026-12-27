import 'dart:typed_data';

import '../security/crypto_service.dart';
import '../security/record_crypto.dart';
import '../vault/vault_store.dart';
import 'remote_models.dart';
import 'remote_vault.dart';

class SyncReport {
  final int pulled; // remote records applied or merged locally
  final int pushed; // local records uploaded
  final int conflicts; // conflicts resolved without losing data
  final int pending; // local changes still waiting to upload
  final bool offline;
  final bool skippedLocked;
  const SyncReport({
    this.pulled = 0,
    this.pushed = 0,
    this.conflicts = 0,
    this.pending = 0,
    this.offline = false,
    this.skippedLocked = false,
  });
}

class _Mine {
  final RecordPayload payload;
  final int at;
  _Mine(this.payload, this.at);
}

/// Pull-then-push synchronisation.
///
/// - Pull: fetch records changed on the server since the stored cursor.
/// - Push: upload each queued local change, guarded by an optimistic version
///   check inside a server transaction, so nothing is silently overwritten.
/// - Conflicts (both sides changed the same record) are merged so NO version is
///   lost: both contents are kept in history, and the user is told.
/// - Sync needs the vault key (conflict merging re-encrypts), so it only runs
///   while the vault is unlocked.
class SyncEngine {
  final VaultStore store;
  final RemoteVault remote;
  final RecordCrypto crypto;
  final Uint8List? Function() vaultKey;
  final int Function() _clock;
  final int maxRounds;

  SyncEngine({
    required this.store,
    required this.remote,
    required this.crypto,
    required this.vaultKey,
    int Function()? clock,
    this.maxRounds = 3,
  }) : _clock = clock ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  Future<SyncReport>? _inFlight;

  /// Concurrent callers share one running sync.
  Future<SyncReport> sync() =>
      _inFlight ??= _run().whenComplete(() => _inFlight = null);

  Future<SyncReport> _run() async {
    final vk = vaultKey();
    if (vk == null) return const SyncReport(skippedLocked: true);
    var pulled = 0, pushed = 0, conflicts = 0;
    var offline = false;
    try {
      for (var round = 0; round < maxRounds; round++) {
        final pull = await _pull(vk);
        pulled += pull.applied;
        conflicts += pull.conflicts;
        final push = await _push();
        pushed += push.pushed;
        if (push.rejected == 0) break;
      }
    } on RemoteUnavailable {
      offline = true;
    } finally {
      wipe(vk);
    }
    return SyncReport(
      pulled: pulled,
      pushed: pushed,
      conflicts: conflicts,
      pending: (await store.pendingOutbox()).length,
      offline: offline,
    );
  }

  // ---------------- pull ----------------

  Future<({int applied, int conflicts})> _pull(Uint8List vk) async {
    var applied = 0, conflicts = 0;
    var cursor = await store.getSyncCursor();
    while (true) {
      final page = await remote.fetchChanges(cursor);
      for (final r in page.records) {
        final result = await _applyRemote(r, vk);
        if (result != _Applied.skipped) applied++;
        if (result == _Applied.conflict) conflicts++;
      }
      // Advance only after the whole page was applied. Re-applying a page after
      // a crash is harmless because applying is idempotent.
      if (page.newCursor > cursor) {
        cursor = page.newCursor;
        await store.setSyncCursor(cursor);
      }
      if (!page.hasMore) break;
    }
    return (applied: applied, conflicts: conflicts);
  }

  Future<_Applied> _applyRemote(RemoteRecord r, Uint8List vk) async {
    final local = await store.getMeta(r.id);
    if (local == null) {
      await _replaceFromRemote(r);
      return _Applied.applied;
    }
    final pending = await store.outboxFor(r.id);
    if (r.version <= local.syncedVersion) return _Applied.skipped; // echo / old
    if (pending == null) {
      await _replaceFromRemote(r);
      return _Applied.applied;
    }
    // Local has unsynced changes AND the server moved on: real conflict.
    await _resolveConflict(local, r, vk);
    return _Applied.conflict;
  }

  Future<void> _replaceFromRemote(RemoteRecord r) => store.replaceRecord(
    ReplaceRecord(
      id: r.id,
      version: r.version,
      deleted: r.deleted,
      createdAt: r.createdAt,
      updatedAt: r.updatedAt,
      deviceId: r.deviceId,
      versions: r.deleted ? const [] : r.toStored(),
      syncedVersion: r.version,
      queueUpload: false,
    ),
  );

  Future<void> _resolveConflict(
    RecordMeta local,
    RemoteRecord r,
    Uint8List vk,
  ) async {
    if (local.deleted && r.deleted) {
      await _replaceFromRemote(r); // both deleted: nothing to merge
    } else if (r.deleted) {
      // Remote deleted it, but we edited it offline. Keep our edit as a NEW
      // record (deterministic id, so a retry cannot duplicate it) and accept
      // the deletion of the old one.
      final head = await store.getCurrent(local.id);
      if (head != null) {
        final payload = await crypto.open(head, vk);
        final copyId = '${local.id}-kept${r.version}';
        final sealed = await crypto.seal(
          recordId: copyId,
          version: 1,
          payload: payload,
          vaultKey: vk,
        );
        try {
          await store.insertRecord(sealed, now: _clock());
        } on StoreConflictException {
          // Already created by an earlier, interrupted attempt.
        }
      }
      await _replaceFromRemote(r);
    } else if (local.deleted) {
      // We deleted it, but someone edited it meanwhile: keep the edit.
      await _replaceFromRemote(r);
    } else {
      await _mergeEdits(local, r, vk);
    }
  }

  Future<void> _mergeEdits(
    RecordMeta local,
    RemoteRecord r,
    Uint8List vk,
  ) async {
    final unsynced = (await store.allVersions(local.id))
        .where((v) => v.sealed.version > local.syncedVersion)
        .toList();
    final mine = <_Mine>[];
    for (final v in unsynced) {
      mine.add(_Mine(await crypto.open(v.sealed, vk), v.createdAt));
    }
    if (mine.isEmpty) {
      final head = await store.getCurrent(local.id);
      if (head == null) {
        await _replaceFromRemote(r);
        return;
      }
      mine.add(_Mine(await crypto.open(head, vk), local.updatedAt));
    }
    final remoteHeadVersion = r.toStored().last;
    final remoteHead = await crypto.open(remoteHeadVersion.sealed, vk);
    final localHead = mine.last.payload;

    if (_same(localHead, remoteHead)) {
      await _replaceFromRemote(r); // same content on both sides
      return;
    }

    // Later edit wins as the current version; ties broken by device id.
    final localWins =
        local.updatedAt > r.updatedAt ||
        (local.updatedAt == r.updatedAt &&
            (local.lastDeviceId ?? '').compareTo(r.deviceId) > 0);

    final chain = <StoredVersion>[...r.toStored()];
    var v = r.version;
    for (final m in mine) {
      v++;
      chain.add(
        StoredVersion(
          await crypto.seal(
            recordId: r.id,
            version: v,
            payload: m.payload,
            vaultKey: vk,
          ),
          m.at,
        ),
      );
    }
    if (!localWins) {
      v++;
      chain.add(
        StoredVersion(
          await crypto.seal(
            recordId: r.id,
            version: v,
            payload: remoteHead,
            vaultKey: vk,
          ),
          r.updatedAt,
        ),
      );
    }
    await store.replaceRecord(
      ReplaceRecord(
        id: r.id,
        version: v,
        deleted: false,
        createdAt: r.createdAt,
        updatedAt: _clock(),
        deviceId: await store.deviceId(),
        versions: chain,
        syncedVersion: r.version,
        queueUpload: true,
      ),
    );
  }

  bool _same(RecordPayload a, RecordPayload b) =>
      a.name == b.name &&
      a.username == b.username &&
      a.password == b.password &&
      a.notes == b.notes;

  // ---------------- push ----------------

  Future<({int pushed, int rejected})> _push() async {
    var pushed = 0, rejected = 0;
    for (final item in await store.pendingOutbox()) {
      final meta = await store.getMeta(item.recordId);
      if (meta == null) {
        await store.ackOutbox(item.recordId, item.version);
        continue;
      }
      // Created and deleted before ever being uploaded: nothing to tell the server.
      if (meta.deleted && meta.syncedVersion == 0) {
        await store.markSynced(meta.id, meta.currentVersion);
        continue;
      }
      final versions = meta.deleted
          ? <StoredVersion>[]
          : await store.allVersions(meta.id);
      final rec = RemoteRecord.fromLocal(meta, versions);
      try {
        await remote.push(rec, expectedRemoteVersion: meta.syncedVersion);
        await store.markSynced(meta.id, rec.version);
        pushed++;
      } on PushRejected {
        rejected++; // the next pull will bring the newer server copy and resolve it
      }
    }
    return (pushed: pushed, rejected: rejected);
  }
}

enum _Applied { applied, conflict, skipped }
