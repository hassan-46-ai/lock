import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/choice_tile.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../settings/app_settings.dart';
import '../../state/providers.dart';

class SecurityScreen extends ConsumerStatefulWidget {
  const SecurityScreen({super.key});
  @override
  ConsumerState<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends ConsumerState<SecurityScreen> {
  int? _historyLimit;

  @override
  void initState() {
    super.initState();
    _loadLimit();
  }

  Future<void> _loadLimit() async {
    final v = ref.read(sessionProvider).vault;
    if (v == null) return;
    final n = await v.historyLimit();
    if (mounted) setState(() => _historyLimit = n);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final settings = ref.watch(settingsProvider);
    final vault = session.vault;
    if (vault == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    final stats = vault.stats();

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
        const Eyebrow('Security settings'),
        const SizedBox(height: 8),
        Text('Security', style: AppFonts.display(38)),

        section('Vault health'),
        AppCard(
          child: Row(
            children: [
              HealthRing(score: stats.healthScore, size: 72),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  '${stats.total} accounts · ${stats.weakCount} weak · ${stats.reusedCount} reused',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),

        if (vault.syncEnabled) ...[
          section('Synchronisation'),
          AppCard(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.cloud_sync_outlined,
                    color: Palette.of(context).accentText,
                  ),
                  title: const Text(
                    'Sync status',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    vault.syncMessage ??
                        (vault.lastSync == null
                            ? 'Not synced yet'
                            : 'Last synced ${timeAgo(vault.lastSync!)}'),
                  ),
                  trailing: TextButton(
                    onPressed: vault.syncNow,
                    child: const Text('Sync now'),
                  ),
                ),
                if (vault.conflictsResolved > 0)
                  ListTile(
                    leading: Icon(Icons.merge_type, color: p.warn),
                    title: Text(
                      '${vault.conflictsResolved} conflict(s) merged',
                    ),
                    subtitle: const Text(
                      'Changes made on two devices were both kept in the history.',
                    ),
                  ),
              ],
            ),
          ),
        ],

        section('Unlock'),
        AppCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(
                  Icons.fingerprint,
                  color: Palette.of(context).accentText,
                ),
                title: const Text(
                  'Biometric unlock',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Unlock with your fingerprint or face. The key stays on this phone.',
                ),
                value: settings.biometricEnabled,
                onChanged: (v) => session.setBiometricUnlock(v),
              ),
              ChoiceTile<int>(
                icon: Icons.timer_outlined,
                title: 'Auto-lock',
                value: settings.autoLockSeconds,
                options: SettingsController.autoLockChoices,
                label: autoLockLabel,
                onChanged: settings.setAutoLockSeconds,
              ),
              ChoiceTile<int>(
                icon: Icons.content_paste_off_outlined,
                title: 'Clear clipboard',
                value: settings.clipboardClearSeconds,
                options: SettingsController.clipboardChoices,
                label: clipboardLabel,
                onChanged: settings.setClipboardClearSeconds,
              ),
            ],
          ),
        ),

        section('History'),
        AppCard(
          padding: const EdgeInsets.all(8),
          child: ChoiceTile<int>(
            icon: Icons.history,
            title: 'Old versions to keep per password',
            value: _historyLimit ?? 10,
            options: const [0, 3, 5, 10, 25, 50],
            label: (n) => n == 0 ? 'None' : '$n versions',
            onChanged: (n) async {
              await vault.setHistoryLimit(n);
              if (mounted) setState(() => _historyLimit = n);
            },
          ),
        ),

        section('Encryption'),
        AppCard(
          child: Text(
            'Every password version is encrypted on this phone with its own random 256-bit key '
            '(AES-256-GCM). Those keys are wrapped by one vault key that only you can unwrap with your '
            'passphrase, your recovery key, or your biometrics on this phone. Firebase stores only ciphertext and cannot decrypt anything.',
            style: TextStyle(color: p.muted, height: 1.45),
          ),
        ),

        section('Session'),
        FilledButton.icon(
          onPressed: session.lock,
          icon: const Icon(Icons.lock_outline),
          label: const Text('Lock now'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: p.danger),
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Sign out?',
              message: "Unsynced changes are uploaded first. Then this phone's copy of your vault is removed.",
              confirmLabel: 'Sign out',
              destructive: true,
            );
            if (!ok) return;
            final done = await session.signOut();
            if (!done && context.mounted) {
              final force = await confirmDialog(
                context,
                title: 'Unsynced changes',
                message: session.error ?? 'Some changes have not synced.',
                confirmLabel: 'Sign out anyway',
                destructive: true,
              );
              if (force) await session.signOut(force: true);
            }
          },
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
