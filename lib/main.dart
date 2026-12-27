import 'dart:async';
import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app.dart';
import 'app_check.dart';
import 'auth/auth_service.dart';
import 'firebase_options.dart';
import 'security/clipboard_guard.dart';
import 'security/crypto_service.dart';
import 'security/device_key_store.dart';
import 'security/record_crypto.dart';
import 'settings/app_settings.dart';
import 'settings/shared_prefs_storage.dart';
import 'state/providers.dart';
import 'state/session_controller.dart';
import 'sync/firestore_remote_vault.dart';
import 'sync/sync_engine.dart';
import 'vault/sqlite_store.dart';

/// Windows/Linux/macOS have no built-in SQLite for sqflite, so use the FFI version
/// and keep the database in the user's private app-data folder.
Future<void> _initDesktopDatabase() async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) return;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final dir = await getApplicationSupportDirectory();
  await databaseFactoryFfi.setDatabasesPath(dir.path);
}

String _step = 'starting';

/// Runs one start-up step. A step that hangs or fails is reported by name
/// instead of leaving the user on a black screen.
Future<T> _run<T>(String name, Future<T> Function() f, {int seconds = 25}) {
  _step = name;
  return f().timeout(
    Duration(seconds: seconds),
    onTimeout: () => throw TimeoutException('Timed out'),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _run(
      'Firebase.initializeApp',
          () => Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ),
    );
    await _run('desktop database', _initDesktopDatabase);

    // Our own encrypted SQLite database is the local source of truth, so Firestore's
    // on-device cache is switched off (no second copy, no stale reads).
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: false,
      );
    } catch (_) {
      // Not supported on every platform; the app works without it.
    }

    // App Check is a bonus protection: if it cannot start, carry on without it.
    try {
      await _run('App Check', activateAppCheck, seconds: 10);
    } catch (e) {
      debugPrint('App Check could not start: $e');
    }

    final prefs = await _run('settings storage', SharedPreferences.getInstance);
    final settings = SettingsController(SharedPrefsStorage(prefs));
    _step = 'creating the session';
    final session = SessionController(
      auth: AuthService(),
      deviceKeys: DeviceKeyStore(prefs),
      settings: settings,
      clipboard: ClipboardGuard(),
      openStore: SqliteVaultStore.openForUser,
      remoteFor: (uid) => FirestoreRemoteVault(FirebaseFirestore.instance, uid),
      destroyStore: (s) => (s as SqliteVaultStore).destroy(),
      syncFactory: (store, service, remote) => SyncEngine(
        store: store,
        remote: remote,
        crypto: RecordCrypto(CryptoService()),
        vaultKey: service.snapshotKey,
      ),
    )..start();

    _step = 'showing the app';
    runApp(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => settings),
          sessionProvider.overrideWith((ref) => session),
        ],
        child: const LockApp(),
      ),
    );
  } catch (e, st) {
    // Never leave the user on a black screen: show what went wrong, and where.
    debugPrint('Startup error at "$_step": $e\n$st');
    runApp(_StartupError(step: _step, message: '$e'));
  }
}

class _StartupError extends StatelessWidget {
  final String step;
  final String message;
  const _StartupError({required this.step, required this.message});

  @override
  Widget build(BuildContext context) {
    final notConfigured = message.contains('not set up');
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF19191A),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 40),
                const Icon(
                  Icons.error_outline,
                  color: Color(0xFFCCD6DD),
                  size: 40,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Lock could not start',
                  style: TextStyle(
                    color: Color(0xFFCCD6DD),
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'It stopped while: $step',
                  style: const TextStyle(color: Color(0xFFCCD6DD), height: 1.4),
                ),
                if (notConfigured) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Firebase is not set up in this copy of the app.\n'
                        'On your computer run:\n'
                        'flutterfire configure --platforms=android\n'
                        'then build the app again.',
                    style: TextStyle(color: Color(0xFF93A4AC), height: 1.4),
                  ),
                ],
                const SizedBox(height: 12),
                SelectableText(
                  message,
                  style: const TextStyle(
                    color: Color(0xFF93A4AC),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}