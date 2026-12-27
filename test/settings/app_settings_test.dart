import 'package:flutter_test/flutter_test.dart';
import 'package:lock/settings/app_settings.dart';

void main() {
  test(
    'onboarding is shown until it is marked done, and the flag persists',
    () async {
      final storage = MemorySettingsStorage();
      final s = SettingsController(storage);
      expect(s.onboardingDone, isFalse);
      await s.setOnboardingDone(true);
      expect(s.onboardingDone, isTrue);
      expect(
        SettingsController(storage).onboardingDone,
        isTrue,
      ); // new controller, same storage
    },
  );

  test('unlock throttling starts after 5 failures and grows', () async {
    final s = SettingsController(MemorySettingsStorage());
    for (var i = 0; i < 4; i++) {
      await s.registerUnlockFailure(1000);
    }
    expect(s.lockoutRemainingSeconds(1000), 0);
    await s.registerUnlockFailure(1000);
    expect(s.lockoutRemainingSeconds(1000), 30);
    await s.registerUnlockFailure(1000);
    expect(s.lockoutRemainingSeconds(1000), 60);
    await s.resetUnlockFailures();
    expect(s.lockoutRemainingSeconds(1000), 0);
  });
}
