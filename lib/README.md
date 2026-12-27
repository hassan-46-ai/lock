# Vault: Stage 1 (security core, Flutter)

## Set up (on your machine)
    flutter create --org com.yourname --platforms android vault
    cd vault
    # copy lib/security, test/security and this pubspec's dependencies in, then:
    flutter pub add cryptography
    flutter pub get

## Run the tests
    flutter test test/security

## Key hierarchy
    DEK (random 256-bit, one per record VERSION) --AES-256-GCM--> payload (name, username, password, notes)
    Vault Key (VK, random 256-bit)               --AES-256-GCM--> each DEK        (AAD binds id + version)
    Passphrase --Argon2id--> KEK                 --AES-256-GCM--> VK              (uploaded bundle)
    Recovery key (random 256-bit, shown once)    --AES-256-GCM--> VK              (uploaded bundle)
    Device (Stage 3): Android Keystore key (biometric-gated) wraps VK locally.
