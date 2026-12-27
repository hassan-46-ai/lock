import 'package:flutter_test/flutter_test.dart';
import 'package:lock/auth/auth_gateway.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';
import 'package:lock/security/vault_keys.dart';
import 'package:lock/settings/app_settings.dart';
import 'package:lock/state/session_controller.dart';
import 'package:lock/sync/sync_engine.dart';
import 'package:lock/vault/in_memory_store.dart';
import 'package:lock/vault/vault_store.dart';

import '../helpers/fake_remote.dart';
import '../helpers/fakes.dart';

const fast = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);
const pass = 'my vault passphrase 1';
const user = AuthUser('u1', 'a@b.c');

/// One physical phone: its own local DB, key store and settings. All phones
/// share the same cloud ([FakeRemoteVault]). [restart] simulates closing and
/// reopening the app (database, device keys and settings survive).
class Phone {
  final FakeRemoteVault remote;
  final keys = FakeDeviceKeys();
  final clipboard = FakeClipboard();
  final settings = SettingsController(MemorySettingsStorage());
  final stores = <String, InMemoryVaultStore>{};
  final destroyed = <VaultStore>[];
  final otherClouds = <String, FakeRemoteVault>{};
  FakeAuth auth = FakeAuth();
  int now = 1000000;
  late SessionController session;

  Phone(this.remote) {
    session = _make();
  }

  SessionController _make() => SessionController(
    auth: auth,
    deviceKeys: keys,
    settings: settings,
    clipboard: clipboard,
    openStore: (uid) async =>
        stores.putIfAbsent(uid, () => InMemoryVaultStore()),
    remoteFor: (uid) => uid == 'u1'
        ? remote
        : otherClouds.putIfAbsent(uid, () => FakeRemoteVault()),
    destroyStore: (s) async {
      destroyed.add(s);
      stores.removeWhere((_, v) => identical(v, s));
    },
    syncFactory: (store, service, rem) => SyncEngine(
      store: store,
      remote: rem,
      crypto: RecordCrypto(CryptoService()),
      vaultKey: service.snapshotKey,
    ),
    kdf: fast,
    minKdf: fast,
    useIsolate: false,
    clock: () => now,
  )..start();

  Future<void> signIn([AuthUser u = user]) async {
    auth.emit(u);
    await Future<void>.delayed(Duration.zero);
    await session.settle();
  }

  /// App closed and reopened: new session, same device storage, still signed in.
  Future<void> restart() async {
    session.dispose();
    auth = FakeAuth();
    session = _make();
    await signIn();
  }
}

void main() {
  late FakeRemoteVault remote;
  setUp(() => remote = FakeRemoteVault());

  Future<Phone> firstPhoneWithVault() async {
    final p = Phone(remote);
    await p.signIn();
    await p.session.createVault(pass);
    await p.session.confirmRecoveryKeySaved();
    return p;
  }

  test('no user: signed out', () async {
    final p = Phone(remote);
    p.auth.emit(null);
    await Future<void>.delayed(Duration.zero);
    await p.session.settle();
    expect(p.session.phase, SessionPhase.signedOut);
  });

  test('first run: setup, recovery key shown once, bundles uploaded only after confirmation', () async {
    final p = Phone(remote);
    await p.signIn();
    expect(p.session.phase, SessionPhase.needsVaultSetup);

    await p.session.createVault('short');
    expect(p.session.error, isNotNull);
    expect(p.session.phase, SessionPhase.needsVaultSetup);

    await p.session.createVault(pass);
    expect(p.session.phase, SessionPhase.showRecoveryKey);
    expect(p.session.recoveryKey!.replaceAll('-', '').length, 52);
    expect(remote.bundles, isNull); // nothing uploaded yet

    await p.session.confirmRecoveryKeySaved();
    expect(p.session.phase, SessionPhase.unlocked);
    expect(p.session.recoveryKey, isNull);
    expect(remote.bundles, isNotNull);
    expect(p.keys.has('u1'), isTrue);
  });

  test('app killed on the recovery-key screen leaves nothing behind', () async {
    final p = Phone(remote);
    await p.signIn();
    await p.session.createVault(pass);
    await p.restart();
    expect(p.session.phase, SessionPhase.needsVaultSetup);
    expect(remote.bundles, isNull);
  });

  test('entries sync to the cloud and a NEW phone restores them with the passphrase', () async {
    final p1 = await firstPhoneWithVault();
    await p1.session.vault!.create(
      name: 'GitHub',
      username: 'al',
      password: 'pw-1',
    );
    await p1.session.vault!.syncNow();
    expect(remote.docs.length, 1);

    final p2 = Phone(remote);
    await p2.signIn();
    expect(p2.session.phase, SessionPhase.locked);
    expect(p2.session.biometricUnlockAvailable, isFalse);
    await p2.session.unlockWithPassphrase(pass);
    expect(p2.session.phase, SessionPhase.unlocked);
    await p2.session.vault!.syncNow();
    final e = p2.session.vault!.list().single;
    expect(e.name, 'GitHub');
    expect((await p2.session.vault!.reveal(e.id)).password, 'pw-1');
  });

  test('editing on one phone shows up on the other', () async {
    final p1 = await firstPhoneWithVault();
    final id = await p1.session.vault!.create(name: 'GitHub', password: 'old');
    await p1.session.vault!.syncNow();
    final p2 = Phone(remote);
    await p2.signIn();
    await p2.session.unlockWithPassphrase(pass);
    await p2.session.vault!.syncNow();

    await p2.session.vault!.update(id, password: 'edited-on-phone-2');
    await p2.session.vault!.syncNow();
    await p1.session.vault!.syncNow();
    expect((await p1.session.vault!.reveal(id)).password, 'edited-on-phone-2');
    expect((await p1.session.vault!.history(id)).length, 2);
  });

  test('a NEW phone can also restore with the recovery key', () async {
    final p1 = Phone(remote);
    await p1.signIn();
    await p1.session.createVault(pass);
    final rk = p1.session.recoveryKey!;
    await p1.session.confirmRecoveryKeySaved();
    await p1.session.vault!.create(name: 'Bank', password: 'pw-2');
    await p1.session.vault!.syncNow();

    final p2 = Phone(remote);
    await p2.signIn();
    await p2.session.unlockWithRecoveryKey('wrong-key');
    expect(p2.session.phase, SessionPhase.locked);
    await p2.session.unlockWithRecoveryKey(rk);
    expect(p2.session.phase, SessionPhase.unlocked);
    await p2.session.vault!.syncNow();
    expect(p2.session.vault!.list().single.name, 'Bank');
  });

  test('data and unlock survive an app restart', () async {
    final p = await firstPhoneWithVault();
    await p.session.vault!.create(name: 'A', password: 'pw');
    await p.restart();
    expect(p.session.phase, SessionPhase.locked);
    await p.session.unlockWithPassphrase(pass);
    expect(p.session.vault!.list().single.name, 'A');
  });

  test('lock wipes the vault; biometric unlock restores it', () async {
    final p = await firstPhoneWithVault();
    await p.session.vault!.create(name: 'A', password: 'pw');
    p.session.lock();
    expect(p.session.phase, SessionPhase.locked);
    expect(p.session.vault, isNull);
    expect(p.clipboard.clears, 1);
    expect(p.session.biometricUnlockAvailable, isTrue);
    expect(await p.session.unlockWithBiometrics(), isTrue);
    expect(p.session.vault!.list().single.name, 'A');
  });

  test(
    'cancelled or invalidated biometric prompt keeps the vault locked',
    () async {
      final p = await firstPhoneWithVault();
      p.session.lock();
      p.keys.failRead = true;
      expect(await p.session.unlockWithBiometrics(), isFalse);
      expect(p.session.phase, SessionPhase.locked);
      expect(p.session.error, isNotNull);
      await p.session.unlockWithPassphrase(pass);
      expect(p.session.phase, SessionPhase.unlocked);
    },
  );

  test('without biometrics the key is never stored on the device', () async {
    final p = Phone(remote);
    p.keys.available = false;
    await p.signIn();
    await p.session.createVault(pass);
    await p.session.confirmRecoveryKeySaved();
    expect(p.keys.has('u1'), isFalse);
    p.session.lock();
    expect(await p.session.unlockWithBiometrics(), isFalse);
    await p.session.unlockWithPassphrase(pass);
    expect(p.session.phase, SessionPhase.unlocked);
  });

  test('biometric unlock can be turned off and on again', () async {
    final p = await firstPhoneWithVault();
    await p.session.setBiometricUnlock(false);
    expect(p.keys.has('u1'), isFalse);
    await p.session.setBiometricUnlock(true);
    expect(p.keys.has('u1'), isTrue);
  });

  test(
    'wrong passphrase: attempts are throttled, then allowed after the delay',
    () async {
      await firstPhoneWithVault();
      final p = Phone(remote);
      await p.signIn();
      for (var i = 0; i < 5; i++) {
        await p.session.unlockWithPassphrase('wrong wrong wrong');
        expect(p.session.phase, SessionPhase.locked);
      }
      expect(p.session.error, contains('Locked for'));
      await p.session.unlockWithPassphrase(pass); // correct, but throttled
      expect(p.session.phase, SessionPhase.locked);
      expect(p.session.error, contains('Too many attempts'));

      p.now += 31 * 1000;
      await p.session.unlockWithPassphrase(pass);
      expect(p.session.phase, SessionPhase.unlocked);
      expect(p.settings.failedUnlocks, 0);
    },
  );

  test('sign out refuses to lose unsynced changes unless forced; then wipes the phone', () async {
    final p = await firstPhoneWithVault();
    await p.session.vault!.syncNow();
    remote.online = false;
    await p.session.vault!.create(name: 'Unsynced', password: 'pw');
    expect(await p.session.signOut(), isFalse);
    expect(p.session.error, contains('not synced'));
    expect(p.session.phase, SessionPhase.unlocked);

    expect(await p.session.signOut(force: true), isTrue);
    await Future<void>.delayed(Duration.zero);
    await p.session.settle();
    expect(p.session.phase, SessionPhase.signedOut);
    expect(p.keys.has('u1'), isFalse);
    expect(p.destroyed.length, 1);
    expect(p.session.vault, isNull);
  });

  test('clean sign out syncs first and succeeds', () async {
    final p = await firstPhoneWithVault();
    await p.session.vault!.create(name: 'A', password: 'pw');
    expect(await p.session.signOut(), isTrue);
    expect(remote.docs.length, 1);
  });

  test(
    'offline first run without cached keys: unreachable, then retry works',
    () async {
      remote.online = false;
      final p = Phone(remote);
      await p.signIn();
      expect(p.session.phase, SessionPhase.unreachable);
      remote.online = true;
      await p.session.retryBootstrap();
      expect(p.session.phase, SessionPhase.needsVaultSetup);
    },
  );

  test(
    'after the first online launch the passphrase works fully offline',
    () async {
      final p = await firstPhoneWithVault();
      p.keys.keys.clear(); // a device without a biometric key
      p.session.lock();
      remote.online = false;
      await p.session.unlockWithPassphrase(pass);
      expect(p.session.phase, SessionPhase.unlocked);
      await p.session.vault!.create(name: 'OfflineEntry', password: 'pw');
      await p.session.vault!.syncNow();
      expect(p.session.vault!.syncState.name, 'offline');
      expect(p.session.vault!.pending, 1);
      remote.online = true;
      await p.session.vault!.syncNow();
      expect(p.session.vault!.pending, 0);
      expect(remote.docs.length, 1);
    },
  );

  test('copyPassword uses the configured clipboard timeout', () async {
    final p = await firstPhoneWithVault();
    await p.settings.setClipboardClearSeconds(10);
    final id = await p.session.vault!.create(name: 'A', password: 'copy-me');
    await p.session.vault!.copyPassword(id);
    expect(p.clipboard.last, 'copy-me');
    expect(p.clipboard.clearAfter, 10);
  });

  test('imported passwords sync like any other', () async {
    final p = await firstPhoneWithVault();
    final v = p.session.vault!;
    final r = await v.importPasswords([
      for (final n in ['One', 'Two', 'Three']) ImportRowFactory.row(n),
    ]);
    expect(r.imported, 3);
    await v.syncNow();
    expect(remote.docs.length, 3);
  });

  test('different accounts on one phone never share data', () async {
    final p = await firstPhoneWithVault();
    await p.session.vault!.create(name: 'Mine', password: 'pw');
    await p.session.signOut(force: true);
    await Future<void>.delayed(Duration.zero);
    await p.session.settle();
    await p.signIn(const AuthUser('u2', 'other@b.c'));
    expect(p.session.phase, SessionPhase.needsVaultSetup);
    expect(p.stores.containsKey('u2'), isTrue);
  });
}
