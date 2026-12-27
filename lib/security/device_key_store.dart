import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'device_keys.dart';

/// Keeps the vault key on THIS device only; it is never uploaded.
///
///  * Storage: flutter_secure_storage, which encrypts the value with a key held in
///    the Android Keystore.
///  * Access: every read first shows the system biometric / device-credential
///    prompt (local_auth). If it is cancelled or fails, nothing is returned.
///
/// If the phone has no secure lock screen or biometrics, nothing is stored and the
/// user unlocks with the vault passphrase instead.
///
/// Note: the prompt is enforced by the app, not by the Keystore key itself. A
/// fully hardware-enforced gate would need a Keystore key that requires
/// authentication on every use; the passphrase remains the strongest fallback.
class DeviceKeyStore implements DeviceKeys {
  final SharedPreferences _prefs;
  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;

  DeviceKeyStore(
    this._prefs, {
    LocalAuthentication? auth,
    FlutterSecureStorage? storage,
  }) : _auth = auth ?? LocalAuthentication(),
       _storage = storage ?? const FlutterSecureStorage();

  String _flag(String uid) => 'device_key_present_$uid';
  String _key(String uid) => 'lock_vk_$uid';

  @override
  Future<bool> isAvailable() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  bool has(String uid) => _prefs.getBool(_flag(uid)) ?? false;

  @override
  Future<void> save(String uid, Uint8List vaultKey) async {
    await _storage.write(key: _key(uid), value: base64Encode(vaultKey));
    await _prefs.setBool(_flag(uid), true);
  }

  /// Shows the biometric prompt, then returns the key. Returns null on cancel,
  /// failure, or if the stored key can no longer be read.
  @override
  Future<Uint8List?> read(String uid) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'Unlock your Lock vault',
      );
      if (!ok) return null;
      final s = await _storage.read(key: _key(uid));
      return s == null ? null : base64Decode(s);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> delete(String uid) async {
    try {
      await _storage.delete(key: _key(uid));
    } catch (_) {}
    await _prefs.remove(_flag(uid));
  }
}
