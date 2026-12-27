# Lock: end-to-end encrypted password manager (Flutter, Android)

**Start with SETUP_GUIDE.md.** It walks through everything: installing tools, copying these files,
creating the Firebase project, running, testing and publishing.

* ARCHITECTURE.md explains how the code and encryption are organised.
* Passwords are encrypted on the phone. Firebase stores only ciphertext and cannot read it.
* Features: per-password encryption keys, password history and restore, edit, import from CSV,
  biometric unlock, auto-lock, clipboard clearing, offline use, sync with conflict merging.

Quick commands (after setup):

    flutter pub get
    flutter test --exclude-tags sqlite
    flutter run
    flutter build appbundle --release
