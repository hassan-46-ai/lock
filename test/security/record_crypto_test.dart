import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';

void main() {
  final crypto = CryptoService();
  final rc = RecordCrypto(crypto);
  const payload = RecordPayload(
    name: 'GitHub',
    username: 'alice@example.com',
    password: 'Zx9\$kLm2#pQ',
    notes: 'work',
  );

  test('seal/open round trip', () async {
    final vk = await crypto.generateKey();
    final sealed = await rc.seal(
      recordId: 'r1',
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    final opened = await rc.open(sealed, vk);
    expect(opened.name, 'GitHub');
    expect(opened.username, 'alice@example.com');
    expect(opened.password, payload.password);
  });

  test('stored/uploaded JSON contains no plaintext fields', () async {
    final vk = await crypto.generateKey();
    final sealed = await rc.seal(
      recordId: 'r1',
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    final json = jsonEncode(sealed.toJson());
    for (final secret in [
      'GitHub',
      'alice@example.com',
      payload.password,
      'work',
    ]) {
      expect(json.contains(secret), isFalse, reason: secret);
    }
    expect(json.contains(base64Encode(vk)), isFalse);
  });

  test('every seal uses an independent DEK', () async {
    final vk = await crypto.generateKey();
    final a = await rc.seal(
      recordId: 'r1',
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    final b = await rc.seal(
      recordId: 'r1',
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    expect(a.wrappedDek.cipherText, isNot(b.wrappedDek.cipherText));
    expect(a.payload.cipherText, isNot(b.payload.cipherText));
    // Mixing record A's payload with record B's wrapped DEK must fail:
    // the DEKs are different keys.
    final franken = SealedRecord(
      recordId: 'r1',
      version: 1,
      payload: a.payload,
      wrappedDek: b.wrappedDek,
    );
    await expectLater(rc.open(franken, vk), throwsA(isA<CryptoException>()));
  });

  test('new password version = new DEK; old versions still open', () async {
    final vk = await crypto.generateKey();
    final v1 = await rc.seal(
      recordId: 'r1',
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    const next = RecordPayload(name: 'GitHub', password: 'NewPass#2024x');
    final v2 = await rc.seal(
      recordId: 'r1',
      version: 2,
      payload: next,
      vaultKey: vk,
    );
    expect(v1.wrappedDek.cipherText, isNot(v2.wrappedDek.cipherText));
    expect((await rc.open(v1, vk)).password, payload.password);
    expect((await rc.open(v2, vk)).password, 'NewPass#2024x');
  });

  test(
    'server cannot swap records, roll back versions or use another vault key',
    () async {
      final vk = await crypto.generateKey();
      final a = await rc.seal(
        recordId: 'A',
        version: 3,
        payload: payload,
        vaultKey: vk,
      );

      SealedRecord relabel({String? id, int? v}) => SealedRecord(
        recordId: id ?? a.recordId,
        version: v ?? a.version,
        payload: a.payload,
        wrappedDek: a.wrappedDek,
      );

      await expectLater(
        rc.open(relabel(id: 'B'), vk),
        throwsA(isA<CryptoException>()),
      );
      await expectLater(
        rc.open(relabel(v: 2), vk),
        throwsA(isA<CryptoException>()),
      );
      final otherVk = await crypto.generateKey();
      await expectLater(rc.open(a, otherVk), throwsA(isA<CryptoException>()));
    },
  );

  test('SealedRecord JSON round trip', () async {
    final vk = await crypto.generateKey();
    final s = await rc.seal(
      recordId: 'r1',
      version: 1,
      payload: payload,
      vaultKey: vk,
    );
    final back = SealedRecord.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
    );
    expect((await rc.open(back, vk)).password, payload.password);
  });
}
