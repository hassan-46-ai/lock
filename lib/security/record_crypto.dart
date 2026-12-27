import 'dart:convert';
import 'dart:typed_data';

import 'crypto_service.dart';

/// Everything sensitive about one version of an account. The whole object is
/// encrypted as one blob, so the cloud sees no names, usernames or notes.
class RecordPayload {
  final String name;
  final String username;
  final String password;
  final String notes;

  const RecordPayload({
    required this.name,
    this.username = '',
    required this.password,
    this.notes = '',
  });

  Uint8List toBytes() => Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'name': name,
        'username': username,
        'password': password,
        'notes': notes,
      }),
    ),
  );

  factory RecordPayload.fromBytes(Uint8List b) {
    final j = jsonDecode(utf8.decode(b)) as Map<String, dynamic>;
    return RecordPayload(
      name: j['name'] as String,
      username: j['username'] as String,
      password: j['password'] as String,
      notes: j['notes'] as String,
    );
  }
}

/// What is stored locally and uploaded: no plaintext, no plaintext keys.
class SealedRecord {
  final String recordId;
  final int version;
  final EncryptedBlob payload;
  final EncryptedBlob wrappedDek;

  const SealedRecord({
    required this.recordId,
    required this.version,
    required this.payload,
    required this.wrappedDek,
  });

  Map<String, dynamic> toJson() => {
    'id': recordId,
    'v': version,
    'payload': payload.toJson(),
    'dek': wrappedDek.toJson(),
  };

  factory SealedRecord.fromJson(Map<String, dynamic> j) => SealedRecord(
    recordId: j['id'] as String,
    version: j['v'] as int,
    payload: EncryptedBlob.fromJson(j['payload'] as Map<String, dynamic>),
    wrappedDek: EncryptedBlob.fromJson(j['dek'] as Map<String, dynamic>),
  );
}

/// Envelope encryption: every record version gets its own random 256-bit DEK.
/// The DEK encrypts the payload, and the vault key (VK) wraps the DEK.
///
/// Both ciphertexts are bound by AAD to (recordId, version, purpose), so a
/// malicious server cannot swap blobs between records or roll a record back
/// to an older version without detection.
class RecordCrypto {
  final CryptoService _crypto;
  RecordCrypto(this._crypto);

  Uint8List _aad(String id, int version, String purpose) =>
      Uint8List.fromList(utf8.encode('vault.v1|record|$id|$version|$purpose'));

  Future<SealedRecord> seal({
    required String recordId,
    required int version,
    required RecordPayload payload,
    required Uint8List vaultKey,
  }) async {
    if (version < 1) throw ArgumentError('version must be >= 1');
    final dek = await _crypto.generateKey(); // unique per record version
    final plain = payload.toBytes();
    try {
      final enc = await _crypto.encrypt(
        plain,
        key: dek,
        aad: _aad(recordId, version, 'payload'),
      );
      final wrapped = await _crypto.encrypt(
        dek,
        key: vaultKey,
        aad: _aad(recordId, version, 'dek'),
      );
      return SealedRecord(
        recordId: recordId,
        version: version,
        payload: enc,
        wrappedDek: wrapped,
      );
    } finally {
      wipe(dek);
      wipe(plain);
    }
  }

  Future<RecordPayload> open(SealedRecord r, Uint8List vaultKey) async {
    final dek = await _crypto.decrypt(
      r.wrappedDek,
      key: vaultKey,
      aad: _aad(r.recordId, r.version, 'dek'),
    );
    Uint8List? plain;
    try {
      plain = await _crypto.decrypt(
        r.payload,
        key: dek,
        aad: _aad(r.recordId, r.version, 'payload'),
      );
      return RecordPayload.fromBytes(plain);
    } finally {
      wipe(dek);
      if (plain != null) wipe(plain);
    }
  }
}
