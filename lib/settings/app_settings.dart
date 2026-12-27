import 'package:flutter/foundation.dart';

import '../security/password_generator.dart';

/// Non-secret preferences. Nothing sensitive is ever stored here.
abstract class SettingsStorage {
  int? getInt(String key);
  bool? getBool(String key);
  String? getString(String key);
  List<String>? getStringList(String key);
  Future<void> setInt(String key, int value);
  Future<void> setBool(String key, bool value);
  Future<void> setString(String key, String value);
  Future<void> setStringList(String key, List<String> value);
}

class MemorySettingsStorage implements SettingsStorage {
  final Map<String, Object> _m = {};
  @override
  int? getInt(String key) => _m[key] as int?;
  @override
  bool? getBool(String key) => _m[key] as bool?;
  @override
  String? getString(String key) => _m[key] as String?;
  @override
  List<String>? getStringList(String key) => (_m[key] as List<String>?);
  @override
  Future<void> setInt(String key, int value) async => _m[key] = value;
  @override
  Future<void> setBool(String key, bool value) async => _m[key] = value;
  @override
  Future<void> setString(String key, String value) async => _m[key] = value;
  @override
  Future<void> setStringList(String key, List<String> value) async =>
      _m[key] = value;
}

enum AppTheme { system, light, dark }

class SettingsController extends ChangeNotifier {
  static const autoLockChoices = <int>[0, 60, 300, 900];
  static const clipboardChoices = <int>[10, 30, 60, 0]; // 0 = never
  static const maxFreeAttempts = 5;

  final SettingsStorage _s;
  SettingsController(this._s);

  AppTheme get theme =>
      AppTheme.values.byName(_s.getString('theme') ?? AppTheme.system.name);
  int get autoLockSeconds => _s.getInt('auto_lock') ?? 60;
  int get clipboardClearSeconds => _s.getInt('clipboard_clear') ?? 30;
  bool get onboardingDone => _s.getBool('onboarding_done') ?? false;
  bool get biometricEnabled => _s.getBool('biometric') ?? true;
  int get passwordLength => _s.getInt('pw_length') ?? 20;
  bool get includeSymbols => _s.getBool('pw_symbols') ?? true;
  Set<String> get favorites =>
      (_s.getStringList('favorites') ?? const []).toSet();
  int get failedUnlocks => _s.getInt('failed_unlocks') ?? 0;
  int get lockoutUntilMs => _s.getInt('lockout_until') ?? 0;

  PasswordPolicy get policy =>
      PasswordPolicy(length: passwordLength, symbols: includeSymbols);

  Future<void> setTheme(AppTheme v) =>
      _set(() => _s.setString('theme', v.name));
  Future<void> setAutoLockSeconds(int v) =>
      _set(() => _s.setInt('auto_lock', v));
  Future<void> setClipboardClearSeconds(int v) =>
      _set(() => _s.setInt('clipboard_clear', v));
  Future<void> setOnboardingDone(bool v) =>
      _set(() => _s.setBool('onboarding_done', v));
  Future<void> setBiometricEnabled(bool v) =>
      _set(() => _s.setBool('biometric', v));
  Future<void> setPasswordLength(int v) =>
      _set(() => _s.setInt('pw_length', v));
  Future<void> setIncludeSymbols(bool v) =>
      _set(() => _s.setBool('pw_symbols', v));

  Future<void> toggleFavorite(String id) {
    final f = favorites;
    f.contains(id) ? f.remove(id) : f.add(id);
    return _set(() => _s.setStringList('favorites', f.toList()));
  }

  bool isFavorite(String id) => favorites.contains(id);

  // ---- unlock throttling (client-side speed bump; Argon2id is the real defence) ----

  /// Seconds the user must still wait before another passphrase attempt.
  int lockoutRemainingSeconds(int nowMs) {
    final left = lockoutUntilMs - nowMs;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  Future<void> registerUnlockFailure(int nowMs) async {
    final n = failedUnlocks + 1;
    await _s.setInt('failed_unlocks', n);
    if (n >= maxFreeAttempts) {
      final shift = (n - maxFreeAttempts).clamp(0, 7);
      final delay = (30 * (1 << shift)).clamp(30, 3600);
      await _s.setInt('lockout_until', nowMs + delay * 1000);
    }
    notifyListeners();
  }

  Future<void> resetUnlockFailures() async {
    await _s.setInt('failed_unlocks', 0);
    await _s.setInt('lockout_until', 0);
  }

  Future<void> _set(Future<void> Function() f) async {
    await f();
    notifyListeners();
  }
}
