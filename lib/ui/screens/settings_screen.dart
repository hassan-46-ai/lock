import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../settings/app_settings.dart';
import '../../state/providers.dart';
import 'import_screen.dart';
import 'onboarding_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final email = ref.watch(sessionProvider.select((x) => x.email));
    final p = Palette.of(context);

    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Text(
        t.toUpperCase(),
        style: TextStyle(
          color: p.muted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        const Eyebrow('Application', icon: Icons.tune),
        const SizedBox(height: 8),
        Text('Settings', style: AppFonts.display(38)),
        section('Account'),
        AppCard(
          child: Row(
            children: [
              Icon(Icons.person_outline, color: Palette.of(context).accentText),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  email ?? 'Signed in',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        section('Appearance'),
        AppCard(
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<AppTheme>(
              segments: const [
                ButtonSegment(
                  value: AppTheme.system,
                  label: Text('System'),
                  icon: Icon(Icons.brightness_auto),
                ),
                ButtonSegment(
                  value: AppTheme.light,
                  label: Text('Light'),
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment(
                  value: AppTheme.dark,
                  label: Text('Dark'),
                  icon: Icon(Icons.dark_mode_outlined),
                ),
              ],
              selected: {s.theme},
              onSelectionChanged: (v) => s.setTheme(v.first),
            ),
          ),
        ),
        section('Password generator defaults'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Length',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  Text(
                    '${s.passwordLength}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Palette.of(context).accentText,
                    ),
                  ),
                ],
              ),
              Slider(
                value: s.passwordLength.toDouble(),
                min: 8,
                max: 64,
                divisions: 56,
                onChanged: (v) => s.setPasswordLength(v.round()),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include special characters'),
                value: s.includeSymbols,
                onChanged: s.setIncludeSymbols,
              ),
            ],
          ),
        ),
        section('Help'),
        AppCard(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const OnboardingScreen(fromSettings: true),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.help_outline, color: Palette.of(context).accentText),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'How Lock works',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Icon(Icons.chevron_right, color: p.muted),
            ],
          ),
        ),
        section('Import'),
        AppCard(
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const ImportScreen())),
          child: Row(
            children: [
              Icon(
                Icons.upload_file_outlined,
                color: Palette.of(context).accentText,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Import passwords I already have',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Icon(Icons.chevron_right, color: p.muted),
            ],
          ),
        ),
        section('About'),
        AppCard(
          child: Text(
            'Lock encrypts every password on your phone before it is stored or synced. '
            'Version 1.0.0',
            style: TextStyle(color: p.muted, height: 1.4),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
