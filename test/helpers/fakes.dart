import 'dart:async';
import 'dart:typed_data';

import 'package:lock/auth/auth_gateway.dart';

import 'package:lock/security/clipboard_port.dart';
import 'package:lock/vault/csv_import.dart';
import 'package:lock/security/device_keys.dart';

class FakeAuth implements AuthGateway {
  final _c = StreamController<AuthUser?>.broadcast();
  final List<String> calls = [];
  @override
  Stream<AuthUser?> get userChanges => _c.stream;
  void emit(AuthUser? u) => _c.add(u);
  @override
  Future<void> signIn(String email, String password) async =>
      calls.add('signIn');
  @override
  Future<void> register(String email, String password) async =>
      calls.add('register');
  @override
  Future<void> sendPasswordReset(String email) async => calls.add('reset');
  @override
  Future<void> signOut() async {
    calls.add('signOut');
    emit(null);
  }
}

class FakeDeviceKeys implements DeviceKeys {
  bool available = true;
  bool failRead = false;
  final Map<String, Uint8List> keys = {};
  @override
  Future<bool> isAvailable() async => available;
  @override
  bool has(String uid) => keys.containsKey(uid);
  @override
  Future<void> save(String uid, Uint8List vaultKey) async =>
      keys[uid] = Uint8List.fromList(vaultKey);
  @override
  Future<Uint8List?> read(String uid) async =>
      failRead || !keys.containsKey(uid)
      ? null
      : Uint8List.fromList(keys[uid]!);
  @override
  Future<void> delete(String uid) async => keys.remove(uid);
}

class FakeClipboard implements ClipboardPort {
  String? last;
  int? clearAfter;
  int clears = 0;
  @override
  Future<void> copy(String text, {required int clearAfterSeconds}) async {
    last = text;
    clearAfter = clearAfterSeconds;
  }

  @override
  Future<void> clear() async {
    last = null;
    clears++;
  }
}

class ImportRowFactory {
  static ImportRow row(String name) =>
      ImportRow(name: name, username: 'u', password: 'Str0ng!Pass#$name');
}
