import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import 'session_controller.dart';

/// Both are created in main() and injected through ProviderScope overrides.
final settingsProvider = ChangeNotifierProvider<SettingsController>(
  (ref) => throw UnimplementedError('Override in main()'),
);

final sessionProvider = ChangeNotifierProvider<SessionController>(
  (ref) => throw UnimplementedError('Override in main()'),
);
