import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/vault_keys.dart';

void main() {
  final crypto = CryptoService();
  // Cheap parameters keep unit tests fast. Production uses KdfParams.production.
  const fast = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);
  final svc = VaultKeyService(crypto, kdf: fast, minKdf: fast);
  const pass = 'correct horse battery staple';

  test('passphrase unlock returns the same vault key', () async {
    final v = await svc.createVault(pass);
    final vk = await svc.unlockWithPassphrase(pass, v.passphraseBundle);
    expect(vk, v.vaultKey);
  });

  test(
    'recovery key unlock returns the same vault key (new-phone flow)',
    () async {
      final v = await svc.createVault(pass);
      final vk = await svc.unlockWithRecoveryKey(
        v.recoveryKey,
        v.recoveryBundle,
      );
      expect(vk, v.vaultKey);
      // Tolerates lowercase and extra spaces when the user types it in.
      final typed = v.recoveryKey.toLowerCase().replaceAll('-', '  ');
      expect(
        await svc.unlockWithRecoveryKey(typed, v.recoveryBundle),
        v.vaultKey,
      );
    },
  );

  test('bundles survive JSON (what Firestore would hold)', () async {
    final v = await svc.createVault(pass);
    final pb = PassphraseBundle.fromJson(
      jsonDecode(jsonEncode(v.passphraseBundle.toJson()))
          as Map<String, dynamic>,
    );
    expect(await svc.unlockWithPassphrase(pass, pb), v.vaultKey);
  });

  test('wrong passphrase or wrong recovery key fails', () async {
    final v = await svc.createVault(pass);
    await expectLater(
      svc.unlockWithPassphrase('wrong passphrase!!', v.passphraseBundle),
      throwsA(isA<CryptoException>()),
    );
    final other = await svc.createVault(pass);
    await expectLater(
      svc.unlockWithRecoveryKey(other.recoveryKey, v.recoveryBundle),
      throwsA(isA<CryptoException>()),
    );
    await expectLater(
      svc.unlockWithRecoveryKey('not-a-key', v.recoveryBundle),
      throwsA(isA<CryptoException>()),
    );
  });

  test('uploadable bundles never contain the vault key, passphrase or recovery key', () async {
    final v = await svc.createVault(pass);
    final uploaded = jsonEncode({
      'p': v.passphraseBundle.toJson(),
      'r': v.recoveryBundle.toJson(),
    });
    expect(uploaded.contains(base64Encode(v.vaultKey)), isFalse);
    expect(uploaded.contains(pass), isFalse);
    expect(uploaded.contains(v.recoveryKey.replaceAll('-', '')), isFalse);
  });

  test('downgraded KDF parameters from the server are refused', () async {
    final v = await svc.createVault(pass);
    final strict = VaultKeyService(crypto, kdf: fast); // minKdf = production
    await expectLater(
      strict.unlockWithPassphrase(pass, v.passphraseBundle),
      throwsA(isA<CryptoException>()),
    );
  });

  test('tampering with the stored KDF params or salt is detected', () async {
    final v = await svc.createVault(pass);
    final b = v.passphraseBundle;
    final higher = PassphraseBundle(
      kdf: const KdfParams(memoryKiB: 128, iterations: 1, parallelism: 1),
      salt: b.salt,
      wrappedVaultKey: b.wrappedVaultKey,
    );
    await expectLater(
      svc.unlockWithPassphrase(pass, higher),
      throwsA(isA<CryptoException>()),
    );
  });

  test('short passphrase is rejected; two vaults get different keys', () async {
    await expectLater(svc.createVault('short'), throwsArgumentError);
    final a = await svc.createVault(pass);
    final c = await svc.createVault(pass);
    expect(a.vaultKey, isNot(c.vaultKey));
    expect(a.recoveryKey, isNot(c.recoveryKey));
  });

  test('passphrase minimum is 8 characters', () async {
    expect(VaultKeyService.minPassphraseLength, 8);
    await expectLater(svc.createVault('1234567'), throwsArgumentError);
    final v = await svc.createVault('12345678');
    expect(
      await svc.unlockWithPassphrase('12345678', v.passphraseBundle),
      v.vaultKey,
    );
  });

  test('recovery key format: 52 base32 chars in groups of 4', () async {
    final v = await svc.createVault(pass);
    expect(v.recoveryKey.replaceAll('-', '').length, 52);
    expect(
      RegExp(r'^([A-Z2-7]{4}-){12}[A-Z2-7]{4}$').hasMatch(v.recoveryKey),
      isTrue,
    );
  });
}
