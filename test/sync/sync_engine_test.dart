import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';
import 'package:lock/sync/sync_engine.dart';
import 'package:lock/vault/in_memory_store.dart';
import 'package:lock/vault/vault_service.dart';

import '../helpers/fake_remote.dart';

class Device {
  final InMemoryVaultStore store = InMemoryVaultStore();
  late final VaultService svc;
  late final SyncEngine engine;
  int time;
  bool locked = false;

  Device(FakeRemoteVault remote, Uint8List vk, this.time) {
    final crypto = CryptoService();
    svc = VaultService(
      store: store,
      crypto: RecordCrypto(crypto),
      clock: () => time++,
    );
    engine = SyncEngine(
      store: store,
      remote: remote,
      crypto: RecordCrypto(crypto),
      vaultKey: () => locked ? null : Uint8List.fromList(vk),
      clock: () => time++,
    );
  }

  Future<SyncReport> sync() async {
    final r = await engine.sync();
    await svc.reload();
    return r;
  }
}

void main() {
  final crypto = CryptoService();
  late FakeRemoteVault remote;
  late Uint8List vk;
  late Device a, b;

  setUp(() async {
    remote = FakeRemoteVault();
    vk = await crypto.generateKey();
    a = Device(remote, vk, 1000);
    b = Device(remote, vk, 1000);
    await a.svc.unlock(vk);
    await b.svc.unlock(vk);
  });

  test('new record uploads, other device downloads and can read it', () async {
    final id = await a.svc.create(
      name: 'GitHub',
      username: 'al',
      password: 'pw1',
    );
    final r = await a.sync();
    expect(r.pushed, 1);
    expect(r.pending, 0);
    expect((await a.store.getMeta(id))!.syncedVersion, 1);

    final rb = await b.sync();
    expect(rb.pulled, 1);
    expect(b.svc.list().single.name, 'GitHub');
    expect((await b.svc.reveal(id)).password, 'pw1');
  });

  test('a second sync with no changes does nothing', () async {
    await a.svc.create(name: 'A', password: 'p');
    await a.sync();
    final pushes = remote.pushCount;
    final r = await a.sync();
    expect(r.pushed, 0);
    expect(r.pulled, 0);
    expect(remote.pushCount, pushes);
  });

  test('edits propagate and history travels with the record', () async {
    final id = await a.svc.create(name: 'A', password: 'one');
    await a.sync();
    await b.sync();
    await a.svc.update(id, password: 'two');
    await a.sync();
    await b.sync();
    expect((await b.svc.reveal(id)).password, 'two');
    expect((await b.svc.history(id)).map((h) => h.version), [2, 1]);
    expect((await b.svc.revealVersion(id, 1)).password, 'one');
  });

  test('deletion propagates and deleted records never reappear', () async {
    final id = await a.svc.create(name: 'A', password: 'p');
    await a.sync();
    await b.sync();
    await b.svc.delete(id);
    await b.sync();
    await a.sync();
    expect(a.svc.list(), isEmpty);
    for (var i = 0; i < 2; i++) {
      await a.sync();
      await b.sync();
    }
    expect(a.svc.list(), isEmpty);
    expect(b.svc.list(), isEmpty);
    expect(remote.docs[id]!['deleted'], isTrue);
    expect((remote.docs[id]!['versions'] as Map), isEmpty);
  });

  test('record created and deleted offline is never uploaded', () async {
    final id = await a.svc.create(name: 'A', password: 'p');
    await a.svc.delete(id);
    final r = await a.sync();
    expect(remote.docs, isEmpty);
    expect(r.pending, 0);
  });

  test(
    'offline: changes queue, then sync automatically when back online',
    () async {
      remote.online = false;
      final id = await a.svc.create(name: 'A', password: 'p');
      await a.svc.update(id, password: 'q');
      final r1 = await a.sync();
      expect(r1.offline, isTrue);
      expect(r1.pending, 1);
      expect(remote.docs, isEmpty);

      remote.online = true;
      final r2 = await a.sync();
      expect(r2.offline, isFalse);
      expect(r2.pushed, 1);
      expect(r2.pending, 0);
      expect(remote.docs[id]!['v'], 2);
    },
  );

  test('pagination: all pages are pulled', () async {
    remote.pageSize = 2;
    for (var i = 0; i < 5; i++) {
      await a.svc.create(name: 'N$i', password: 'p$i');
    }
    await a.sync();
    final r = await b.sync();
    expect(r.pulled, 5);
    expect(b.svc.list().length, 5);
  });

  test('locked vault does not sync', () async {
    await a.svc.create(name: 'A', password: 'p');
    a.locked = true;
    final r = await a.engine.sync();
    expect(r.skippedLocked, isTrue);
    expect(remote.docs, isEmpty);
  });

  test('cloud documents contain no plaintext and no keys', () async {
    await a.svc.create(
      name: 'SecretBank',
      username: 'bob@bank.example',
      password: 'Pw-UNIQUE-77',
    );
    await a.sync();
    final dump = jsonEncode(remote.docs);
    for (final s in [
      'SecretBank',
      'bob@bank.example',
      'Pw-UNIQUE-77',
      base64Encode(vk),
    ]) {
      expect(dump.contains(s), isFalse, reason: s);
    }
  });

  group('conflicts never silently lose data', () {
    late String id;
    setUp(() async {
      id = await a.svc.create(name: 'Site', password: 'base');
      await a.sync();
      await b.sync();
    });

    test('edit vs edit, local edit is later: it becomes current, remote edit kept in history', () async {
      a.time = 2000;
      await a.svc.update(id, password: 'fromA');
      await a.sync();
      b.time = 5000;
      await b.svc.update(id, password: 'fromB');
      final r = await b.sync();
      expect(r.conflicts, 1);
      expect(r.pending, 0);
      expect((await b.svc.reveal(id)).password, 'fromB');
      expect((await b.svc.revealVersion(id, 2)).password, 'fromA');
      expect((await b.svc.history(id)).map((h) => h.version), [3, 2, 1]);

      await a.sync();
      expect((await a.svc.reveal(id)).password, 'fromB');
      expect((await a.svc.revealVersion(id, 2)).password, 'fromA');
    });

    test('edit vs edit, remote edit is later: it stays current, local edit kept in history', () async {
      a.time = 9000;
      await a.svc.update(id, password: 'fromA');
      await a.sync();
      b.time = 100;
      await b.svc.update(id, password: 'fromB');
      final r = await b.sync();
      expect(r.conflicts, 1);
      expect((await b.svc.reveal(id)).password, 'fromA');
      final h = await b.svc.history(id);
      final passwords = <String>[
        for (final x in h) (await b.svc.revealVersion(id, x.version)).password,
      ];
      expect(passwords, containsAll(['base', 'fromA', 'fromB']));

      await a.sync();
      expect((await a.svc.reveal(id)).password, 'fromA');
      expect(
        (await a.store.getMeta(id))!.currentVersion,
        (await b.store.getMeta(id))!.currentVersion,
      );
    });

    test(
      'remote deleted, local edited offline: edit is kept as a new record',
      () async {
        await a.svc.delete(id);
        await a.sync();
        await b.svc.update(id, password: 'editedOffline');
        final r = await b.sync();
        expect(r.conflicts, 1);
        final list = b.svc.list();
        expect(list.length, 1);
        expect(list.single.id, isNot(id));
        expect((await b.svc.reveal(list.single.id)).password, 'editedOffline');
        expect((await b.store.getMeta(id))!.deleted, isTrue);

        await a.sync();
        expect(a.svc.list().single.name, 'Site');
        expect(
          (await a.svc.reveal(a.svc.list().single.id)).password,
          'editedOffline',
        );
      },
    );

    test('local deleted, remote edited: the edit is kept', () async {
      await b.svc.delete(id);
      await a.svc.update(id, password: 'editedElsewhere');
      await a.sync();
      final r = await b.sync();
      expect(r.conflicts, 1);
      expect(r.pending, 0);
      expect((await b.svc.reveal(id)).password, 'editedElsewhere');
    });
  });

  test('crash after upload but before local bookkeeping is recovered without duplicates', () async {
    final id = await a.svc.create(name: 'A', password: 'p');
    // Simulate: the upload succeeded, then the app died before markSynced.
    final meta = (await a.store.getMeta(id))!;
    await remote.push(
      RemoteRecordFactory.from(meta, await a.store.allVersions(id)),
      expectedRemoteVersion: 0,
    );
    final r = await a.sync();
    expect(r.pending, 0);
    expect(remote.docs.length, 1);
    expect(a.svc.list().length, 1);
    expect((await a.store.getMeta(id))!.syncedVersion, 1);
  });
}
