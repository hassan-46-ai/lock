import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';

class SharedPrefsStorage implements SettingsStorage {
  final SharedPreferences _p;
  SharedPrefsStorage(this._p);
  @override
  int? getInt(String key) => _p.getInt(key);
  @override
  bool? getBool(String key) => _p.getBool(key);
  @override
  String? getString(String key) => _p.getString(key);
  @override
  List<String>? getStringList(String key) => _p.getStringList(key);
  @override
  Future<void> setInt(String key, int value) => _p.setInt(key, value);
  @override
  Future<void> setBool(String key, bool value) => _p.setBool(key, value);
  @override
  Future<void> setString(String key, String value) => _p.setString(key, value);
  @override
  Future<void> setStringList(String key, List<String> value) =>
      _p.setStringList(key, value);
}
