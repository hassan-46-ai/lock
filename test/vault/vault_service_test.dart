import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';
import 'package:lock/vault/in_memory_store.dart';
import 'package:lock/vault/models.dart';
import 'package:lock/vault/vault_service.dart';
import 'package:lock/vault/vault_store.dart';

void main() {
  final crypto = CryptoService();
  late InMemoryVaultStore store;
  late VaultService svc;
  late Uint8List vk;
  var t = 0;

  setUp(() async {
    t = 1000;
    store = InMemoryVaultStore();
    vk = await crypto.generateKey();
    svc = VaultService(
      store: store,
      crypto: RecordCrypto(crypto),
      clock: () => t += 10,
    );
    await svc.unlock(vk);
  });

  test('create, list and reveal', () async {
    final id = await svc.create(
      name: 'GitHub',
      username: 'alice',
      password: 'pw-1',
      notes: 'n',
    );
    final l = svc.list();
    expect(l.single.name, 'GitHub');
    expect(l.single.username, 'alice');
    final e = await svc.reveal(id);
    expect(e.password, 'pw-1');
    expect(e.notes, 'n');
    expect(e.version, 1);
  });

  test('create validates input', () async {
    await expectLater(
      svc.create(name: '  ', password: 'x'),
      throwsA(isA<VaultException>()),
    );
    await expectLater(
      svc.create(name: 'A', password: ''),
      throwsA(isA<VaultException>()),
    );
  });

  test('search matches name or username, case-insensitive', () async {
    await svc.create(name: 'GitHub', username: 'alice@x.com', password: 'a');
    await svc.create(name: 'Gmail', username: 'bob', password: 'b');
    await svc.create(name: 'Bank', username: 'ALICE', password: 'c');
    expect(svc.list(query: 'git').map((e) => e.name), ['GitHub']);
    expect(svc.list(query: 'alice').map((e) => e.name), ['Bank', 'GitHub']);
    expect(svc.list(query: 'zzz'), isEmpty);
    expect(svc.list().length, 3);
  });

  test(
    'search ranks name matches first and needs every word to match',
    () async {
      await svc.create(name: 'Digital Ocean', username: 'zed', password: 'a');
      await svc.create(name: 'GitHub', username: 'alice@x.com', password: 'b');
      await svc.create(name: 'My Git Server', username: 'bob', password: 'c');
      await svc.create(name: 'Gmail', username: 'github-fan', password: 'd');
      expect(svc.list(query: 'git').map((e) => e.name), [
        'GitHub',
        'My Git Server',
        'Digital Ocean',
        'Gmail',
      ]);
      expect(svc.list(query: 'git alice').map((e) => e.name), ['GitHub']);
      expect(svc.list(query: '  GIT   ocean ').map((e) => e.name), [
        'Digital Ocean',
      ]);
      expect(svc.list(query: 'nothing-like-this'), isEmpty);
      expect(svc.list().length, 4);
    },
  );

  test('locked vault refuses everything; unlock restores access', () async {
    final id = await svc.create(name: 'A', password: 'p');
    svc.lock();
    expect(svc.isUnlocked, isFalse);
    expect(() => svc.list(), throwsA(isA<VaultLockedException>()));
    await expectLater(svc.reveal(id), throwsA(isA<VaultLockedException>()));
    await expectLater(
      svc.create(name: 'B', password: 'p'),
      throwsA(isA<VaultLockedException>()),
    );
    await svc.unlock(vk);
    expect(svc.list().single.name, 'A');
  });

  test('unlock copies the key, so the caller can wipe theirs', () async {
    await svc.create(name: 'A', password: 'p');
    final copy = Uint8List.fromList(vk);
    svc.lock();
    await svc.unlock(copy);
    wipe(copy);
    expect(svc.list().length, 1);
    expect((await svc.reveal(svc.list().single.id)).password, 'p');
  });

  test(
    'update creates a new version with a new DEK; old password in history',
    () async {
      final id = await svc.create(name: 'A', password: 'old');
      await svc.update(id, password: 'new');
      expect((await svc.reveal(id)).password, 'new');
      final h = await svc.history(id);
      expect(h.map((x) => x.version), [2, 1]);
      expect(h.first.isCurrent, isTrue);
      expect((await svc.revealVersion(id, 1)).password, 'old');
      final v1 = (await store.getVersion(id, 1))!;
      final v2 = (await store.getVersion(id, 2))!;
      expect(v1.wrappedDek.cipherText, isNot(v2.wrappedDek.cipherText));
    },
  );

  test('editing only name/username keeps the password', () async {
    final id = await svc.create(name: 'A', username: 'u', password: 'keep');
    await svc.update(id, name: 'A2', username: 'u2');
    final e = await svc.reveal(id);
    expect(e.name, 'A2');
    expect(e.username, 'u2');
    expect(e.password, 'keep');
    expect(svc.list(query: 'A2').length, 1);
  });

  test('no-op update does not create a version', () async {
    final id = await svc.create(name: 'A', password: 'p');
    await svc.update(id, name: 'A', password: 'p');
    expect((await store.getMeta(id))!.currentVersion, 1);
  });

  test('restore creates a NEW current version and keeps all history', () async {
    final id = await svc.create(name: 'A', password: 'p1');
    await svc.update(id, password: 'p2');
    await svc.restore(id, 1);
    expect((await svc.reveal(id)).password, 'p1');
    final h = await svc.history(id);
    expect(h.map((x) => x.version), [3, 2, 1]);
    expect((await svc.revealVersion(id, 2)).password, 'p2');
    await expectLater(
      svc.restore(id, 3),
      throwsA(isA<VaultException>()),
    ); // already current
    await expectLater(
      svc.restore(id, 99),
      throwsA(isA<VaultException>()),
    ); // not retained
  });

  test('history limit is enforced and configurable', () async {
    await svc.setHistoryLimit(2);
    final id = await svc.create(name: 'A', password: 'p0');
    for (var i = 1; i <= 5; i++) {
      await svc.update(id, password: 'p$i');
    }
    expect((await svc.history(id)).map((h) => h.version), [6, 5, 4]);
    await svc.setHistoryLimit(0);
    expect((await svc.history(id)).length, 1);
    await expectLater(svc.setHistoryLimit(500), throwsArgumentError);
  });

  test('delete tombstones, hides, and queues a delete', () async {
    final id = await svc.create(name: 'A', password: 'p');
    await svc.delete(id);
    expect(svc.list(), isEmpty);
    await expectLater(svc.reveal(id), throwsA(isA<EntryNotFoundException>()));
    await expectLater(svc.delete(id), throwsA(isA<EntryNotFoundException>()));
    expect(await store.getCurrent(id), isNull);
    final p = await store.pendingOutbox();
    expect(p.single.op, OutboxOp.delete);
    // A fresh service (app restart) must not show it either.
    final svc2 = VaultService(store: store, crypto: RecordCrypto(crypto));
    await svc2.unlock(vk);
    expect(svc2.list(), isEmpty);
  });

  test('offline edits queue exactly one pending op per record', () async {
    final id = await svc.create(name: 'A', password: 'p');
    await svc.update(id, password: 'q');
    final p = await store.pendingOutbox();
    expect(p.length, 1);
    expect(p.single.version, 2);
  });

  test(
    'concurrent updates are serialized: no lost writes, no conflicts',
    () async {
      final id = await svc.create(name: 'A', password: 'start');
      await Future.wait([
        for (var i = 0; i < 10; i++) svc.update(id, password: 'pw-$i'),
      ]);
      expect((await store.getMeta(id))!.currentVersion, 11);
      expect((await svc.history(id)).length, 11);
    },
  );

  test('wrong vault key: records reported corrupt, nothing leaks', () async {
    final id = await svc.create(name: 'A', password: 'p');
    final other = VaultService(store: store, crypto: RecordCrypto(crypto));
    await other.unlock(await crypto.generateKey());
    expect(other.list(), isEmpty);
    expect(other.corruptRecordIds, [id]);
    await expectLater(other.reveal(id), throwsA(isA<CryptoException>()));
  });

  test('stats: total, recently added, recently modified', () async {
    final a = await svc.create(name: 'A', password: 'p');
    await svc.create(name: 'B', password: 'p');
    await svc.create(name: 'C', password: 'p');
    await svc.update(a, password: 'q');
    final s = svc.stats(recent: 2);
    expect(s.total, 3);
    expect(s.recentlyAdded.map((e) => e.name), ['C', 'B']);
    expect(s.recentlyModified.map((e) => e.name), ['A']);
  });

  test('health: weak and reused passwords lower the score; strong unique ones do not', () async {
    await svc.create(name: 'A', password: 'Str0ng!Unique#Pass1');
    await svc.create(name: 'B', password: 'An0ther!Unique#Pass2');
    expect(svc.stats().healthScore, 100);
    await svc.create(name: 'C', password: 'short');
    await svc.create(name: 'D', password: 'Reused!Pass#12345');
    await svc.create(name: 'E', password: 'Reused!Pass#12345');
    final s = svc.stats();
    expect(s.total, 5);
    expect(s.weakCount, 1);
    expect(s.reusedCount, 2);
    expect(s.healthScore, 40); // 3 of 5 entries need attention
  });

  test(
    'reload picks up records written behind the service (e.g. by sync)',
    () async {
      final other = VaultService(store: store, crypto: RecordCrypto(crypto));
      await other.unlock(vk);
      await other.create(name: 'FromElsewhere', password: 'p');
      expect(svc.list(), isEmpty);
      await svc.reload();
      expect(svc.list().single.name, 'FromElsewhere');
    },
  );

  test('summaries never expose passwords (type-level check)', () async {
    await svc.create(name: 'A', password: 'secret-pw');
    final s = svc.list().single;
    expect(s.toString().contains('secret-pw'), isFalse);
  });
}
