import 'dart:typed_data';

/// Where the vault key is kept on this device (biometric-gated Keystore file).
abstract class DeviceKeys {
  Future<bool> isAvailable();
  bool has(String uid);
  Future<void> save(String uid, Uint8List vaultKey);
  Future<Uint8List?> read(String uid);
  Future<void> delete(String uid);
}
