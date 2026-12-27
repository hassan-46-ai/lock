import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'app_check.dart';
import 'auth/auth_service.dart';
import 'firebase_options.dart';
import 'security/clipboard_guard.dart';
import 'security/device_key_store.dart';
import 'settings/app_settings.dart';
import 'settings/shared_prefs_storage.dart';
import 'state/providers.dart';
import 'state/session_controller.dart';
import 'sync/firestore_remote_vault.dart';
import 'sync/sync_engine.dart';
import 'security/crypto_service.dart';
import 'security/record_crypto.dart';
import 'vault/sqlite_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Our own encrypted SQLite database is the local source of truth, so Firestore's
  // on-device cache is switched off (no second copy, no stale reads).
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: false,
  );

  await activateAppCheck();

  final prefs = await SharedPreferences.getInstance();
  final settings = SettingsController(SharedPrefsStorage(prefs));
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

  runApp(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => settings),
        sessionProvider.overrideWith((ref) => session),
      ],
      child: const LockApp(),
    ),
  );
}
