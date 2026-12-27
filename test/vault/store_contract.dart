import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';
import 'package:lock/vault/vault_store.dart';

SealedRecord fake(String id, int v) => SealedRecord(
  recordId: id,
  version: v,
  payload: EncryptedBlob(
    nonce: Uint8List(12),
    cipherText: Uint8List.fromList([v, 1, 2]),
    tag: Uint8List(16),
  ),
  wrappedDek: EncryptedBlob(
    nonce: Uint8List(12),
    cipherText: Uint8List.fromList([v, 9]),
    tag: Uint8List(16),
  ),
);

/// Behaviour every [VaultStore] must have. Run against each implementation.
void runStoreContract(String name, Future<VaultStore> Function() make) {
  group('VaultStore contract: $name', () {
    late VaultStore s;
    setUp(() async => s = await make());
    tearDown(() => s.close());

    test('insert then read back', () async {
      await s.insertRecord(fake('a', 1), now: 100);
      final m = (await s.getMeta('a'))!;
      expect(m.currentVersion, 1);
      expect(m.createdAt, 100);
      expect(m.deleted, isFalse);
      final cur = (await s.getCurrent('a'))!;
      expect(cur.version, 1);
      expect(cur.payload.cipherText, [1, 1, 2]);
      expect(cur.wrappedDek.cipherText, [1, 9]);
    });

    test('duplicate id and non-1 first version are rejected', () async {
      await s.insertRecord(fake('a', 1), now: 1);
      await expectLater(
        s.insertRecord(fake('a', 1), now: 2),
        throwsA(isA<StoreConflictException>()),
      );
      await expectLater(
        s.insertRecord(fake('b', 2), now: 2),
        throwsA(isA<StoreConflictException>()),
      );
    });

    test('addVersion requires exactly current+1', () async {
      await s.insertRecord(fake('a', 1), now: 1);
      await s.addVersion(fake('a', 2), now: 2, keepHistory: 10);
      expect((await s.getMeta('a'))!.currentVersion, 2);
      expect((await s.getMeta('a'))!.updatedAt, 2);
      await expectLater(
        s.addVersion(fake('a', 2), now: 3, keepHistory: 10),
        throwsA(isA<StoreConflictException>()),
      );
      await expectLater(
        s.addVersion(fake('a', 4), now: 3, keepHistory: 10),
        throwsA(isA<StoreConflictException>()),
      );
      await expectLater(
        s.addVersion(fake('zzz', 2), now: 3, keepHistory: 10),
        throwsA(isA<StoreConflictException>()),
      );
    });

    test('listVersions newest first; pruning keeps current + N', () async {
      await s.insertRecord(fake('a', 1), now: 1);
      for (var v = 2; v <= 6; v++) {
        await s.addVersion(fake('a', v), now: v, keepHistory: 2);
      }
      expect((await s.listVersions('a')).map((v) => v.version), [6, 5, 4]);
      expect(await s.getVersion('a', 3), isNull);
    });

    test('keepHistory 0 keeps only the current version', () async {
      await s.insertRecord(fake('a', 1), now: 1);
      await s.addVersion(fake('a', 2), now: 2, keepHistory: 0);
      expect((await s.listVersions('a')).map((v) => v.version), [2]);
    });

    test(
      'history limit defaults to 10, persists, validates, prunes existing',
      () async {
        expect(await s.getHistoryLimit(), 10);
        await s.insertRecord(fake('a', 1), now: 1);
        for (var v = 2; v <= 5; v++) {
          await s.addVersion(fake('a', v), now: v, keepHistory: 10);
        }
        expect((await s.listVersions('a')).length, 5);
        await s.setHistoryLimit(1);
        expect(await s.getHistoryLimit(), 1);
        expect((await s.listVersions('a')).map((v) => v.version), [5, 4]);
        await expectLater(s.setHistoryLimit(-1), throwsArgumentError);
        await expectLater(s.setHistoryLimit(101), throwsArgumentError);
      },
    );

    test('tombstone removes ciphertext, bumps version, hides record', () async {
      await s.insertRecord(fake('a', 1), now: 1);
      await s.addVersion(fake('a', 2), now: 2, keepHistory: 10);
      await s.tombstone('a', now: 5);
      final m = (await s.getMeta('a'))!;
      expect(m.deleted, isTrue);
      expect(m.currentVersion, 3);
      expect(m.deletedAt, 5);
      expect(await s.getCurrent('a'), isNull);
      expect(await s.listVersions('a'), isEmpty);
      expect(await s.listMeta(), isEmpty);
      expect((await s.listMeta(includeDeleted: true)).length, 1);
      await expectLater(
        s.addVersion(fake('a', 4), now: 6, keepHistory: 10),
        throwsA(isA<StoreConflictException>()),
      );
      await expectLater(
        s.tombstone('a', now: 7),
        throwsA(isA<StoreConflictException>()),
      );
      // Re-inserting the same id must not resurrect a deleted record.
      await expectLater(
        s.insertRecord(fake('a', 1), now: 8),
        throwsA(isA<StoreConflictException>()),
      );
    });

    test(
      'outbox keeps one item per record with the latest op/version',
      () async {
        await s.insertRecord(fake('a', 1), now: 1);
        await s.addVersion(fake('a', 2), now: 2, keepHistory: 10);
        var p = await s.pendingOutbox();
        expect(p.length, 1);
        expect(p.first.op, OutboxOp.upsert);
        expect(p.first.version, 2);
        await s.tombstone('a', now: 3);
        p = await s.pendingOutbox();
        expect(p.length, 1);
        expect(p.first.op, OutboxOp.delete);
        expect(p.first.version, 3);
      },
    );

    test('ack only clears the item if the version still matches', () async {
      await s.insertRecord(fake('a', 1), now: 1);
      await s.addVersion(fake('a', 2), now: 2, keepHistory: 10);
      await s.ackOutbox('a', 1); // stale ack: record changed while syncing
      expect((await s.pendingOutbox()).length, 1);
      await s.ackOutbox('a', 2);
      expect(await s.pendingOutbox(), isEmpty);
    });

    test(
      'replaceRecord replaces state wholesale; queueUpload controls the outbox',
      () async {
        await s.insertRecord(fake('a', 1), now: 1);
        await s.replaceRecord(
          ReplaceRecord(
            id: 'a',
            version: 4,
            deleted: false,
            createdAt: 1,
            updatedAt: 50,
            deviceId: 'dev-x',
            versions: [
              StoredVersion(fake('a', 3), 30),
              StoredVersion(fake('a', 4), 40),
            ],
            syncedVersion: 4,
            queueUpload: false,
          ),
        );
        final m = (await s.getMeta('a'))!;
        expect(m.currentVersion, 4);
        expect(m.syncedVersion, 4);
        expect(m.lastDeviceId, 'dev-x');
        expect((await s.listVersions('a')).map((v) => v.version), [4, 3]);
        expect((await s.allVersions('a')).map((v) => v.sealed.version), [3, 4]);
        expect(
          await s.pendingOutbox(),
          isEmpty,
        ); // cleared: equals server state

        await s.replaceRecord(
          ReplaceRecord(
            id: 'a',
            version: 5,
            deleted: false,
            createdAt: 1,
            updatedAt: 60,
            deviceId: 'dev-y',
            versions: [StoredVersion(fake('a', 5), 60)],
            syncedVersion: 4,
            queueUpload: true,
          ),
        );
        expect((await s.pendingOutbox()).single.version, 5);
        expect((await s.getMeta('a'))!.syncedVersion, 4);
      },
    );

    test('replaceRecord can create unknown records and tombstones', () async {
      await s.replaceRecord(
        ReplaceRecord(
          id: 'z',
          version: 3,
          deleted: true,
          createdAt: 1,
          updatedAt: 9,
          deviceId: 'd',
          versions: const [],
          syncedVersion: 3,
          queueUpload: false,
        ),
      );
      final m = (await s.getMeta('z'))!;
      expect(m.deleted, isTrue);
      expect(await s.getCurrent('z'), isNull);
      expect(await s.listMeta(), isEmpty);
    });

    test(
      'markSynced records the server version and clears a matching outbox item',
      () async {
        await s.insertRecord(fake('a', 1), now: 1);
        await s.markSynced('a', 1);
        expect((await s.getMeta('a'))!.syncedVersion, 1);
        expect(await s.pendingOutbox(), isEmpty);

        await s.addVersion(fake('a', 2), now: 2, keepHistory: 10);
        await s.markSynced('a', 1); // stale: must not go backwards or clear v2
        expect((await s.getMeta('a'))!.syncedVersion, 1);
        expect((await s.outboxFor('a'))!.version, 2);
      },
    );

    test('sync cursor, kv storage and device id', () async {
      expect(await s.getSyncCursor(), 0);
      await s.setSyncCursor(123456789);
      expect(await s.getSyncCursor(), 123456789);
      expect(await s.getKv('x'), isNull);
      await s.setKv('x', 'y');
      await s.setKv('x', 'z');
      expect(await s.getKv('x'), 'z');
      final d1 = await s.deviceId();
      expect(d1.length, greaterThan(10));
      expect(await s.deviceId(), d1);
    });

    test('listMeta is ordered by creation time', () async {
      await s.insertRecord(fake('b', 1), now: 20);
      await s.insertRecord(fake('a', 1), now: 10);
      expect((await s.listMeta()).map((m) => m.id), ['a', 'b']);
    });
  });
}
