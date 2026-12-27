import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'crypto_service.dart';

class KdfParams {
  final int memoryKiB;
  final int iterations;
  final int parallelism;
  const KdfParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  /// OWASP minimum for Argon2id (19 MiB, t=2, p=1).
  static const KdfParams production = KdfParams(
    memoryKiB: 19456,
    iterations: 2,
    parallelism: 1,
  );

  bool isAtLeast(KdfParams min) =>
      memoryKiB >= min.memoryKiB &&
      iterations >= min.iterations &&
      parallelism >= min.parallelism;

  Map<String, dynamic> toJson() => {
    'm': memoryKiB,
    't': iterations,
    'p': parallelism,
  };
  factory KdfParams.fromJson(Map<String, dynamic> j) => KdfParams(
    memoryKiB: j['m'] as int,
    iterations: j['t'] as int,
    parallelism: j['p'] as int,
  );
}

/// Vault key wrapped by a key derived from the vault passphrase (Argon2id).
class PassphraseBundle {
  final KdfParams kdf;
  final Uint8List salt;
  final EncryptedBlob wrappedVaultKey;
  const PassphraseBundle({
    required this.kdf,
    required this.salt,
    required this.wrappedVaultKey,
  });

  Map<String, dynamic> toJson() => {
    'kdf': kdf.toJson(),
    'salt': base64Encode(salt),
    'wrapped': wrappedVaultKey.toJson(),
  };
  factory PassphraseBundle.fromJson(Map<String, dynamic> j) => PassphraseBundle(
    kdf: KdfParams.fromJson(j['kdf'] as Map<String, dynamic>),
    salt: base64Decode(j['salt'] as String),
    wrappedVaultKey: EncryptedBlob.fromJson(
      j['wrapped'] as Map<String, dynamic>,
    ),
  );
}

/// Vault key wrapped directly by a random 256-bit recovery key.
class RecoveryBundle {
  final EncryptedBlob wrappedVaultKey;
  const RecoveryBundle({required this.wrappedVaultKey});
  Map<String, dynamic> toJson() => {'wrapped': wrappedVaultKey.toJson()};
  factory RecoveryBundle.fromJson(Map<String, dynamic> j) => RecoveryBundle(
    wrappedVaultKey: EncryptedBlob.fromJson(
      j['wrapped'] as Map<String, dynamic>,
    ),
  );
}

class NewVault {
  /// Plaintext vault key: keep in memory only, and wrap it locally with the
  /// Android Keystore (Stage 3).
  final Uint8List vaultKey;
  final PassphraseBundle passphraseBundle; // safe to upload
  final RecoveryBundle recoveryBundle; // safe to upload
  /// Show to the user ONCE. Never stored or uploaded.
  final String recoveryKey;
  const NewVault({
    required this.vaultKey,
    required this.passphraseBundle,
    required this.recoveryBundle,
    required this.recoveryKey,
  });
}

/// Creates and unlocks the vault key (VK) using the passphrase or recovery key.
/// Only the two wrapped bundles may ever leave the device, never the VK, the passphrase
/// or the recovery key.
class VaultKeyService {
  static const int minPassphraseLength = 8;
  static const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  final CryptoService _crypto;
  final KdfParams kdf; // used when creating
  final KdfParams minKdf; // floor enforced when unlocking

  VaultKeyService(
    this._crypto, {
    this.kdf = KdfParams.production,
    this.minKdf = KdfParams.production,
  });

  Future<NewVault> createVault(String passphrase) async {
    if (passphrase.length < minPassphraseLength) {
      throw ArgumentError(
        'Passphrase must be at least $minPassphraseLength characters.',
      );
    }
    final vk = await _crypto.generateKey();

    final rnd = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => rnd.nextInt(256)),
    );
    final kek = await _derive(passphrase, salt, kdf);
    final pWrapped = await _crypto.encrypt(
      vk,
      key: kek,
      aad: _passphraseAad(kdf, salt),
    );
    wipe(kek);

    final rk = await _crypto.generateKey();
    final rWrapped = await _crypto.encrypt(vk, key: rk, aad: _recoveryAad);
    final rkText = _formatRecoveryKey(rk);
    wipe(rk);

    return NewVault(
      vaultKey: vk,
      passphraseBundle: PassphraseBundle(
        kdf: kdf,
        salt: salt,
        wrappedVaultKey: pWrapped,
      ),
      recoveryBundle: RecoveryBundle(wrappedVaultKey: rWrapped),
      recoveryKey: rkText,
    );
  }

  Future<Uint8List> unlockWithPassphrase(
    String passphrase,
    PassphraseBundle b,
  ) async {
    // A malicious server could hand us weak KDF parameters to make
    // brute-forcing cheap, so refuse anything below our floor.
    if (!b.kdf.isAtLeast(minKdf)) {
      throw const CryptoException(
        'KDF parameters below minimum (possible tampering)',
      );
    }
    final kek = await _derive(passphrase, b.salt, b.kdf);
    try {
      return await _crypto.decrypt(
        b.wrappedVaultKey,
        key: kek,
        aad: _passphraseAad(b.kdf, b.salt),
      );
    } on CryptoException {
      throw const CryptoException('Wrong passphrase or corrupted data');
    } finally {
      wipe(kek);
    }
  }

  Future<Uint8List> unlockWithRecoveryKey(
    String recoveryKeyText,
    RecoveryBundle b,
  ) async {
    final rk = _parseRecoveryKey(recoveryKeyText);
    try {
      return await _crypto.decrypt(
        b.wrappedVaultKey,
        key: rk,
        aad: _recoveryAad,
      );
    } on CryptoException {
      throw const CryptoException('Wrong recovery key or corrupted data');
    } finally {
      wipe(rk);
    }
  }

  // ---- internals ----

  Future<Uint8List> _derive(String pass, Uint8List salt, KdfParams p) async {
    final algo = Argon2id(
      memory: p.memoryKiB,
      parallelism: p.parallelism,
      iterations: p.iterations,
      hashLength: 32,
    );
    final k = await algo.deriveKeyFromPassword(password: pass, nonce: salt);
    return Uint8List.fromList(await k.extractBytes());
  }

  Uint8List _passphraseAad(KdfParams p, Uint8List salt) => Uint8List.fromList([
    ...utf8.encode(
      'vault.v1|vk|passphrase|m=${p.memoryKiB}|t=${p.iterations}|p=${p.parallelism}|',
    ),
    ...salt,
  ]);

  Uint8List get _recoveryAad =>
      Uint8List.fromList(utf8.encode('vault.v1|vk|recovery'));

  // Recovery key text: base32, 52 chars, grouped as XXXX-XXXX-...
  String _formatRecoveryKey(Uint8List key) {
    var bits = 0, value = 0;
    final sb = StringBuffer();
    for (final b in key) {
      value = (value << 8) | b;
      bits += 8;
      while (bits >= 5) {
        sb.write(_alphabet[(value >> (bits - 5)) & 31]);
        bits -= 5;
      }
      value &= (1 << bits) - 1;
    }
    if (bits > 0) sb.write(_alphabet[(value << (5 - bits)) & 31]);
    final s = sb.toString();
    return [
      for (var i = 0; i < s.length; i += 4)
        s.substring(i, min(i + 4, s.length)),
    ].join('-');
  }

  Uint8List _parseRecoveryKey(String text) {
    final s = text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    final out = <int>[];
    var bits = 0, value = 0;
    for (final ch in s.split('')) {
      final idx = _alphabet.indexOf(ch);
      if (idx < 0) throw const CryptoException('Invalid recovery key format');
      value = (value << 5) | idx;
      bits += 5;
      if (bits >= 8) {
        out.add((value >> (bits - 8)) & 0xFF);
        bits -= 8;
        value &= (1 << bits) - 1;
      }
    }
    if (out.length != CryptoService.keyLength) {
      throw const CryptoException('Invalid recovery key length');
    }
    return Uint8List.fromList(out);
  }
}
