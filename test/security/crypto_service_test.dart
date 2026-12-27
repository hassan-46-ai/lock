import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  final crypto = CryptoService();
  final aad = b('ctx');

  test('encrypt/decrypt round trip', () async {
    final key = await crypto.generateKey();
    final blob = await crypto.encrypt(b('hunter2!'), key: key, aad: aad);
    final clear = await crypto.decrypt(blob, key: key, aad: aad);
    expect(utf8.decode(clear), 'hunter2!');
    expect(blob.nonce.length, 12);
    expect(blob.tag.length, 16);
  });

  test('keys are 256-bit and unique', () async {
    final keys = <String>{};
    for (var i = 0; i < 200; i++) {
      final k = await crypto.generateKey();
      expect(k.length, 32);
      keys.add(base64Encode(k));
    }
    expect(keys.length, 200);
  });

  test('nonce never repeats under the same key', () async {
    final key = await crypto.generateKey();
    final nonces = <String>{};
    for (var i = 0; i < 5000; i++) {
      final blob = await crypto.encrypt(b('x'), key: key, aad: aad);
      nonces.add(base64Encode(blob.nonce));
    }
    expect(nonces.length, 5000);
  });

  test('same plaintext gives different ciphertext each time', () async {
    final key = await crypto.generateKey();
    final a = await crypto.encrypt(b('same'), key: key, aad: aad);
    final c = await crypto.encrypt(b('same'), key: key, aad: aad);
    expect(a.cipherText, isNot(c.cipherText));
  });

  test(
    'tampered ciphertext, tag, nonce, wrong key and wrong AAD all fail',
    () async {
      final key = await crypto.generateKey();
      final blob = await crypto.encrypt(b('secret'), key: key, aad: aad);

      EncryptedBlob flip(
        EncryptedBlob x, {
        bool c = false,
        bool t = false,
        bool n = false,
      }) {
        Uint8List f(Uint8List v) => Uint8List.fromList(v)..[0] ^= 1;
        return EncryptedBlob(
          nonce: n ? f(x.nonce) : x.nonce,
          cipherText: c ? f(x.cipherText) : x.cipherText,
          tag: t ? f(x.tag) : x.tag,
        );
      }

      for (final bad in [
        flip(blob, c: true),
        flip(blob, t: true),
        flip(blob, n: true),
      ]) {
        await expectLater(
          crypto.decrypt(bad, key: key, aad: aad),
          throwsA(isA<CryptoException>()),
        );
      }
      final other = await crypto.generateKey();
      await expectLater(
        crypto.decrypt(blob, key: other, aad: aad),
        throwsA(isA<CryptoException>()),
      );
      await expectLater(
        crypto.decrypt(blob, key: key, aad: b('other')),
        throwsA(isA<CryptoException>()),
      );
    },
  );

  test('rejects keys that are not 256-bit', () async {
    await expectLater(
      crypto.encrypt(b('x'), key: Uint8List(16), aad: aad),
      throwsA(isA<CryptoException>()),
    );
  });

  test('blob JSON round trip', () async {
    final key = await crypto.generateKey();
    final blob = await crypto.encrypt(b('data'), key: key, aad: aad);
    final back = EncryptedBlob.fromJson(
      jsonDecode(jsonEncode(blob.toJson())) as Map<String, dynamic>,
    );
    expect(utf8.decode(await crypto.decrypt(back, key: key, aad: aad)), 'data');
  });
}
