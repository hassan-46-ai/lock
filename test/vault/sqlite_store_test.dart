@Tags(['sqlite'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';
import 'package:lock/vault/sqlite_store.dart';
import 'package:lock/vault/vault_service.dart';

import 'store_contract.dart';

void main() {
  sqfliteFfiInit();

  runStoreContract(
    'SqliteVaultStore',
    () => SqliteVaultStore.open(databaseFactoryFfi, inMemoryDatabasePath),
  );

  group('SQLite integration', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('vault_test_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'data survives restart; no plaintext on disk (incl. journal/WAL)',
      () async {
        final path = '${dir.path}/vault.db';
        final crypto = CryptoService();
        final vk = await crypto.generateKey();

        var store = await SqliteVaultStore.open(databaseFactoryFfi, path);
        var svc = VaultService(store: store, crypto: RecordCrypto(crypto));
        await svc.unlock(vk);
        final id = await svc.create(
          name: 'SuperSecretBank',
          username: 'bob@bank.example',
          password: 'P@ssw0rd-UNIQUE-4711',
        );
        await svc.update(id, password: 'Second-UNIQUE-9922');
        svc.lock();
        await store.close();

        // Reopen: simulates an app restart.
        store = await SqliteVaultStore.open(databaseFactoryFfi, path);
        svc = VaultService(store: store, crypto: RecordCrypto(crypto));
        await svc.unlock(vk);
        expect(svc.list().single.name, 'SuperSecretBank');
        expect((await svc.reveal(id)).password, 'Second-UNIQUE-9922');
        expect(
          (await svc.revealVersion(id, 1)).password,
          'P@ssw0rd-UNIQUE-4711',
        );
        await store.close();

        // Scan raw bytes of every file the database produced.
        final b64vk = base64Encode(vk);
        for (final f in dir.listSync().whereType<File>()) {
          final text = latin1.decode(f.readAsBytesSync());
          for (final secret in [
            'SuperSecretBank',
            'bob@bank.example',
            'P@ssw0rd-UNIQUE-4711',
            'Second-UNIQUE-9922',
            b64vk,
          ]) {
            expect(
              text.contains(secret),
              isFalse,
              reason: '${f.path}: $secret',
            );
          }
        }
      },
    );
  });
}
