# Lock architecture

## Principles
1. Plaintext exists only in memory, only while unlocked, only as long as a screen needs it.
2. Every password version has its own random 256-bit key.
3. Layers only depend downwards. The UI never touches keys or SQL.
4. Anything external (sign-in, cloud) sits behind an interface (AuthGateway, RemoteVault), so it can be swapped or removed.

## Layers (top depends on bottom)

    ui/screens, core/widgets        Flutter widgets only. Reads state, calls controllers.
    state/                          SessionController (setup, lock, unlock, erase)
                                    VaultController   (CRUD, copy, optional sync status)
                                    providers.dart    (Riverpod wiring)
    vault/                          VaultService: CRUD, history, restore, search index, health score
                                    VaultStore (interface): SqliteVaultStore, InMemoryVaultStore
    security/                       CryptoService (AES-256-GCM), RecordCrypto (envelope encryption),
                                    VaultKeyService (passphrase + recovery key wrapping, Argon2id),
                                    PasswordGenerator, PasswordHealth,
                                    DeviceKeys (Keystore storage + biometric prompt), ClipboardPort
    settings/                       non-secret preferences, unlock throttling
    auth/                           AuthGateway (interface), AuthService (Firebase Authentication)
    sync/                           RemoteVault (interface), FirestoreRemoteVault, SyncEngine, conflict merge

## Key hierarchy

    password version --encrypted by--> DEK (random 256-bit, one per version)
    DEK              --wrapped by----> Vault Key (VK, random 256-bit)    AAD = record id + version
    VK is stored 3 ways in total:
      1. wrapped by Argon2id(passphrase)           in the local database
      2. wrapped by the recovery key (shown once)   in the local database
      3. stored in Android Keystore-backed secure storage on this phone only, released
         only after the system biometric prompt (local_auth)

## Screens and flows

    start -> (first launch only) Onboarding tour -> Sign in / Create account -> [no vault] Setup -> Recovery key (shown once) -> Dashboard
          -> [vault]    Unlock (biometric | passphrase | recovery key) -> Dashboard
    Dashboard -> Account details -> Edit | History (view, restore)
    Dashboard / + -> Add a password (generated, regenerable, editable)
    Tabs: Passwords | Generator | Security | Settings

## Data model (SQLite, ciphertext only)

    records(id, current_version, created_at, updated_at, deleted, ...)
    record_versions(record_id, version, payload, dek, created_at)   payload/dek = AES-GCM blobs
    outbox(record_id, op, version, queued_at)                       used only when sync is wired
    meta(key, value)                                                wrapped key bundles, settings

## Cloud (Firebase)
Sign-in: Firebase Authentication (email/password). Storage: Cloud Firestore, ciphertext only, under users/{uid}.
Firestore rules (firestore.rules) restrict each user to their own path and allow only the encrypted fields.
App Check (Play Integrity) makes Firebase accept requests only from the genuine app.
Sync: pull then push, optimistic version check in a server transaction, tombstones for deletes,
conflicts merged so both versions are kept in history. To run without cloud, pass no engine to VaultController.

## Planned next
Encrypted export/import backup file, passphrase change, true background auto-fill service.
