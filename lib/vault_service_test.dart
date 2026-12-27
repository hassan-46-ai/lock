import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'crypto_service.dart';
import 'record_crypto.dart';
import 'in_memory_store.dart';
import 'models.dart';
import 'vault_service.dart';
import 'vault_store.dart';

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
        store: store, crypto: RecordCrypto(crypto), clock: () => t += 10);
    await svc.unlock(vk);
  });

  test('create, list and reveal', () async {
    final id = await svc.create(
        name: 'GitHub', username: 'alice', password: 'pw-1', notes: 'n');
    final l = svc.list();
    expect(l.single.name, 'GitHub');
    expect(l.single.username, 'alice');
    final e = await svc.reveal(id);
    expect(e.password, 'pw-1');
    expect(e.notes, 'n');
    expect(e.version, 1);
  });

  test('create validates input', () async {
    expect(svc.create(name: '  ', password: 'x'), throwsA(isA<VaultException>()));
    expect(svc.create(name: 'A', password: ''), throwsA(isA<VaultException>()));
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

  test('locked vault refuses everything; unlock restores access', () async {
    final id = await svc.create(name: 'A', password: 'p');
    svc.lock();
    expect(svc.isUnlocked, isFalse);
    expect(() => svc.list(), throwsA(isA<VaultLockedException>()));
    expect(svc.reveal(id), throwsA(isA<VaultLockedException>()));
    expect(svc.create(name: 'B', password: 'p'),
        throwsA(isA<VaultLockedException>()));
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

  test('update creates a new version with a new DEK; old password in history',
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
  });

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
    expect(svc.restore(id, 3), throwsA(isA<VaultException>())); // already current
    expect(svc.restore(id, 99), throwsA(isA<VaultException>())); // not retained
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
    expect(svc.setHistoryLimit(500), throwsArgumentError);
  });

  test('delete tombstones, hides, and queues a delete', () async {
    final id = await svc.create(name: 'A', password: 'p');
    await svc.delete(id);
    expect(svc.list(), isEmpty);
    expect(svc.reveal(id), throwsA(isA<EntryNotFoundException>()));
    expect(svc.delete(id), throwsA(isA<EntryNotFoundException>()));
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

  test('concurrent updates are serialized: no lost writes, no conflicts',
      () async {
    final id = await svc.create(name: 'A', password: 'start');
    await Future.wait([
      for (var i = 0; i < 10; i++) svc.update(id, password: 'pw-$i'),
    ]);
    expect((await store.getMeta(id))!.currentVersion, 11);
    expect((await svc.history(id)).length, 11);
  });

  test('wrong vault key: records reported corrupt, nothing leaks', () async {
    final id = await svc.create(name: 'A', password: 'p');
    final other = VaultService(store: store, crypto: RecordCrypto(crypto));
    await other.unlock(await crypto.generateKey());
    expect(other.list(), isEmpty);
    expect(other.corruptRecordIds, [id]);
    expect(other.reveal(id), throwsA(isA<CryptoException>()));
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

  test('summaries never expose passwords (type-level check)', () async {
    await svc.create(name: 'A', password: 'secret-pw');
    final s = svc.list().single;
    expect(s.toString().contains('secret-pw'), isFalse);
  });
}
