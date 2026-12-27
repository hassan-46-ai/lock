import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

/// Turns on Firebase App Check, which makes Firebase reject requests that do not
/// come from your genuine app. Kept in its own file because this one API has changed
/// between firebase_app_check versions (see SETUP_GUIDE.md, "If the build fails").
Future<void> activateAppCheck() {
  return FirebaseAppCheck.instance.activate(
    // Release builds: Google Play Integrity. Debug builds: a debug token that you
    // register once in the Firebase console.
    androidProvider: kReleaseMode
        ? AndroidProvider.playIntegrity
        : AndroidProvider.debug,
    // Newer versions of firebase_app_check use this instead of the line above:
    // providerAndroid: kReleaseMode
    //     ? const AndroidPlayIntegrityProvider()
    //     : const AndroidDebugProvider(),
  );
}
