import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../auth/auth_gateway.dart';
import '../security/clipboard_port.dart';
import '../security/crypto_service.dart';
import '../security/device_keys.dart';
import '../security/record_crypto.dart';
import '../security/vault_keys.dart';
import '../settings/app_settings.dart';
import '../sync/remote_models.dart';
import '../sync/remote_vault.dart';
import '../sync/sync_engine.dart';
import '../vault/vault_service.dart';
import '../vault/vault_store.dart';
import 'json_helpers.dart';
import 'vault_controller.dart';

enum SessionPhase {
  booting,
  signedOut,
  unreachable, // signed in, but cannot tell whether a vault exists (offline first run)
  needsVaultSetup,
  showRecoveryKey,
  locked,
  unlocked,
}

/// App-level state machine: sign-in -> vault setup / unlock -> unlocked.
///
/// Key handling:
///  - The vault key (VK) exists in memory only while unlocked.
///  - Two wrapped copies (passphrase, recovery key) live in the cloud and in the
///    local database; the cloud cannot unwrap them.
///  - A third copy is wrapped by a biometric-gated Android Keystore key and
///    never leaves this device.
class SessionController extends ChangeNotifier {
  final AuthGateway auth;
  final DeviceKeys deviceKeys;
  final SettingsController settings;
  final ClipboardPort clipboard;
  final Future<VaultStore> Function(String uid) openStore;
  final RemoteVault Function(String uid) remoteFor;
  final Future<void> Function(VaultStore store) destroyStore;
  final SyncEngine Function(
    VaultStore store,
    VaultService service,
    RemoteVault remote,
  )
  syncFactory;
  final KdfParams kdf;
  final KdfParams minKdf;
  final bool useIsolate;
  final int Function() _clock;

  SessionController({
    required this.auth,
    required this.deviceKeys,
    required this.settings,
    required this.clipboard,
    required this.openStore,
    required this.remoteFor,
    required this.destroyStore,
    required this.syncFactory,
    this.kdf = KdfParams.production,
    this.minKdf = KdfParams.production,
    this.useIsolate = true,
    int Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  SessionPhase phase = SessionPhase.booting;
  bool busy = false;
  String? error;
  String? email;
  String? recoveryKey; // shown once during setup
  VaultController? vault;

  String? _uid;
  VaultStore? _store;
  RemoteVault? _remote;
  KeyBundles? _bundles;
  NewVault? _pending; // vault being created, not yet uploaded
  StreamSubscription<AuthUser?>? _sub;
  Future<void> _chain = Future.value();
  bool _disposed = false;

  bool get biometricUnlockAvailable => _uid != null && deviceKeys.has(_uid!);
  int get lockoutSeconds => settings.lockoutRemainingSeconds(_clock());

  /// Completes when all queued auth events have been processed (used by tests).
  Future<void> settle() => _chain;

  void start() {
    _sub = auth.userChanges.listen((u) {
      _chain = _chain.then((_) => _onUser(u)).catchError((_) {});
    });
  }

  // ------------------------------------------------------------ auth events

  Future<void> _onUser(AuthUser? u) async {
    if (u == null) {
      await _teardown();
      _uid = null;
      email = null;
      _set(SessionPhase.signedOut);
      return;
    }
    if (_uid == u.uid && phase != SessionPhase.booting) return;
    await _teardown();
    _uid = u.uid;
    email = u.email;
    await _bootstrap();
  }

  Future<void> _bootstrap() async {
    final uid = _uid!;
    error = null;
    try {
      _store ??= await openStore(uid);
      _remote ??= remoteFor(uid);
      _bundles = await _cachedBundles();
      if (_bundles == null) {
        try {
          _bundles = await _remote!.fetchKeyBundles();
          if (_bundles != null) await _cacheBundles(_bundles!);
        } on RemoteUnavailable {
          error = 'No internet connection. Connect once to set up or restore your vault.';
          _set(SessionPhase.unreachable);
          return;
        }
      }
      _set(
        _bundles == null ? SessionPhase.needsVaultSetup : SessionPhase.locked,
      );
    } catch (e, st) {
      if (kDebugMode) debugPrint('Bootstrap error: $e\n$st');
      error = 'Could not open your vault. Please try again.';
      _set(SessionPhase.unreachable);
    }
  }

  Future<void> retryBootstrap() async {
    _chain = _chain.then((_) => _bootstrap()).catchError((_) {});
    await _chain;
  }

  // ------------------------------------------------------------ create vault

  /// Step 1: derive keys and show the recovery key. Nothing is uploaded yet, so
  /// quitting here cannot leave a vault whose recovery key was never seen.
  Future<void> createVault(String passphrase) async {
    if (passphrase.length < VaultKeyService.minPassphraseLength) {
      return _fail(
        'Use at least ${VaultKeyService.minPassphraseLength} characters.',
      );
    }
    await _busy(() async {
      final nv = await _deriveNewVault(passphrase);
      _pending = nv;
      recoveryKey = nv.recoveryKey;
      _set(SessionPhase.showRecoveryKey);
    });
  }

  /// Step 2: the user confirmed they saved the recovery key. Upload the wrapped
  /// key bundles, then unlock.
  Future<void> confirmRecoveryKeySaved() async {
    final nv = _pending;
    if (nv == null) return;
    await _busy(() async {
      final bundles = KeyBundles(nv.passphraseBundle, nv.recoveryBundle);
      try {
        await _remote!.putKeyBundles(bundles);
      } on RemoteUnavailable {
        return _fail('No internet connection. Connect and try again.');
      }
      _bundles = bundles;
      await _cacheBundles(bundles);
      _pending = null;
      recoveryKey = null;
      await _enterUnlocked(nv.vaultKey, persist: true);
    });
  }

  // ------------------------------------------------------------ unlock

  Future<void> unlockWithPassphrase(String passphrase) async {
    if (!_checkLockout()) return;
    await _busy(() async {
      final res = await _unwrapWithPassphrase(passphrase, _bundles!.passphrase);
      final vk = res.$1;
      if (vk == null) {
        await settings.registerUnlockFailure(_clock());
        return _fail(_attemptsMessage('Wrong passphrase.'));
      }
      await settings.resetUnlockFailures();
      await _enterUnlocked(vk, persist: true);
    });
  }

  Future<void> unlockWithRecoveryKey(String key) async {
    if (!_checkLockout()) return;
    await _busy(() async {
      try {
        final vk = await VaultKeyService(
          CryptoService(),
          minKdf: minKdf,
        ).unlockWithRecoveryKey(key, _bundles!.recovery);
        await settings.resetUnlockFailures();
        await _enterUnlocked(vk, persist: true);
      } on CryptoException {
        await settings.registerUnlockFailure(_clock());
        return _fail(_attemptsMessage('That recovery key is not correct.'));
      }
    });
  }

  /// Shows the biometric prompt. Returns false if cancelled or unavailable.
  Future<bool> unlockWithBiometrics() async {
    final uid = _uid;
    if (uid == null || !deviceKeys.has(uid) || phase != SessionPhase.locked) {
      return false;
    }
    var ok = false;
    await _busy(() async {
      final vk = await deviceKeys.read(uid);
      if (vk == null) {
        return _fail(
          'Biometric unlock was cancelled or is no longer valid. Use your passphrase.',
        );
      }
      await _enterUnlocked(vk, persist: false);
      ok = true;
    });
    return ok;
  }

  Future<void> _enterUnlocked(Uint8List vk, {required bool persist}) async {
    final store = _store!;
    final service = VaultService(
      store: store,
      crypto: RecordCrypto(CryptoService()),
    );
    try {
      await service.unlock(vk);
      if (persist &&
          settings.biometricEnabled &&
          await deviceKeys.isAvailable()) {
        try {
          await deviceKeys.save(_uid!, vk);
        } catch (_) {
          // Biometric storage failed: the passphrase still works.
        }
      }
    } finally {
      wipe(vk);
    }
    final v = VaultController(
      service: service,
      engine: syncFactory(store, service, _remote!),
      clipboard: clipboard,
      settings: settings,
    );
    v.addListener(_forward);
    vault = v;
    error = null;
    _set(SessionPhase.unlocked);
    v.start();
  }

  void _forward() {
    if (!_disposed) notifyListeners();
  }

  // ------------------------------------------------------------ lock / sign out

  void lock() {
    if (phase != SessionPhase.unlocked) return;
    _disposeVault();
    unawaited(clipboard.clear());
    _set(SessionPhase.locked);
  }

  /// Signs out and removes this phone's copy of the data (it stays in the
  /// cloud). Returns false, and sets [error], if unsynced changes would be lost,
  /// unless [force] is true.
  Future<bool> signOut({bool force = false}) async {
    final v = vault;
    if (v != null && !force) {
      await v.syncNow();
      if (v.pending > 0) {
        error =
            'You have ${v.pending} change(s) that have not synced yet. '
            'Connect to the internet, or sign out anyway and lose them.';
        notifyListeners();
        return false;
      }
    }
    final uid = _uid;
    final store = _store;
    await _teardown(closeStore: false);
    unawaited(clipboard.clear());
    if (uid != null) await deviceKeys.delete(uid);
    if (store != null) await destroyStore(store);
    _store = null;
    await auth.signOut();
    return true;
  }

  /// Turns device (biometric) unlock on or off. Turning it on needs the vault
  /// to be unlocked, because the key has to be re-saved on this device.
  Future<void> setBiometricUnlock(bool enabled) async {
    await settings.setBiometricEnabled(enabled);
    final uid = _uid;
    if (uid == null) return;
    if (!enabled) {
      await deviceKeys.delete(uid);
    } else {
      final k = vault?.service.snapshotKey();
      if (k != null) {
        try {
          if (await deviceKeys.isAvailable()) await deviceKeys.save(uid, k);
        } finally {
          wipe(k);
        }
      }
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ auth passthrough

  Future<void> signIn(String email, String password) =>
      _busy(() => auth.signIn(email, password));

  Future<void> register(String email, String password) =>
      _busy(() => auth.register(email, password));

  Future<void> resetPassword(String email) =>
      _busy(() => auth.sendPasswordReset(email));

  void clearError() {
    error = null;
    notifyListeners();
  }

  // ------------------------------------------------------------ helpers

  bool _checkLockout() {
    final s = lockoutSeconds;
    if (s > 0) {
      _fail('Too many attempts. Try again in $s s.');
      return false;
    }
    return true;
  }

  String _attemptsMessage(String base) {
    final s = lockoutSeconds;
    return s > 0 ? '$base Locked for $s s.' : base;
  }

  Future<NewVault> _deriveNewVault(String pass) {
    final k = kdf;
    if (!useIsolate) {
      return VaultKeyService(
        CryptoService(),
        kdf: k,
        minKdf: minKdf,
      ).createVault(pass);
    }
    return Isolate.run(
      () =>
          VaultKeyService(CryptoService(), kdf: k, minKdf: k).createVault(pass),
    );
  }

  /// Returns (vaultKey, null) or (null, reason).
  Future<(Uint8List?, String?)> _unwrapWithPassphrase(
    String pass,
    PassphraseBundle bundle,
  ) {
    final min = minKdf;
    Future<(Uint8List?, String?)> work() async {
      try {
        final vk = await VaultKeyService(
          CryptoService(),
          minKdf: min,
        ).unlockWithPassphrase(pass, bundle);
        return (vk, null);
      } on CryptoException catch (e) {
        return (null, e.message);
      }
    }

    return useIsolate ? Isolate.run(work) : work();
  }

  Future<KeyBundles?> _cachedBundles() async {
    final raw = await _store!.getKv('key_bundles');
    if (raw == null) return null;
    final m = jsonDecodeMap(raw);
    return KeyBundles(
      PassphraseBundle.fromJson(m['passphrase'] as Map<String, dynamic>),
      RecoveryBundle.fromJson(m['recovery'] as Map<String, dynamic>),
    );
  }

  Future<void> _cacheBundles(KeyBundles b) => _store!.setKv(
    'key_bundles',
    jsonEncodeMap({
      'passphrase': b.passphrase.toJson(),
      'recovery': b.recovery.toJson(),
    }),
  );

  Future<void> _busy(Future<void> Function() f) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await f();
    } on AuthFailure catch (e) {
      error = e.message;
    } catch (e, st) {
      // Debug builds only: print the real cause (never contains secrets).
      if (kDebugMode) debugPrint('Session error: $e\n$st');
      error ??= 'Something went wrong. Please try again.';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _fail(String msg) {
    error = msg;
  }

  void clearErrorSilently() => error = null;

  void _set(SessionPhase p) {
    phase = p;
    if (!_disposed) notifyListeners();
  }

  void _disposeVault() {
    final v = vault;
    if (v != null) {
      v.removeListener(_forward);
      v.dispose(); // wipes the in-memory key
    }
    vault = null;
  }

  Future<void> _teardown({bool closeStore = true}) async {
    _disposeVault();
    final p = _pending;
    if (p != null) wipe(p.vaultKey);
    _pending = null;
    recoveryKey = null;
    _bundles = null;
    _remote = null;
    if (closeStore && _store != null) {
      await _store!.close();
      _store = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _disposeVault();
    super.dispose();
  }
}
