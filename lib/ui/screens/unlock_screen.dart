import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

class UnlockScreen extends ConsumerStatefulWidget {
  const UnlockScreen({super.key});
  @override
  ConsumerState<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends ConsumerState<UnlockScreen> {
  final _input = TextEditingController();
  bool _recovery = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = ref.read(sessionProvider);
      if (s.biometricUnlockAvailable &&
          ref.read(settingsProvider).biometricEnabled) {
        s.unlockWithBiometrics();
      }
    });
  }

  @override
  void dispose() {
    _input.clear();
    _input.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = ref.read(sessionProvider);
    final text = _input.text;
    _recovery
        ? await s.unlockWithRecoveryKey(text)
        : await s.unlockWithPassphrase(text);
    if (mounted) _input.clear(); // never leave a secret sitting in the field
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final p = Palette.of(context);
    final bio =
        s.biometricUnlockAvailable &&
        ref.watch(settingsProvider).biometricEnabled;
    final wait = s.lockoutSeconds;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  const LogoTile(size: 72),
                  const SizedBox(height: 18),
                  Text('Vault locked', style: AppFonts.display(32)),
                  const SizedBox(height: 6),
                  Text(
                    'Your passwords are encrypted on this phone.',
                    style: TextStyle(color: p.muted),
                  ),
                  const SizedBox(height: 28),
                  if (bio) ...[
                    FilledButton.icon(
                      onPressed: s.busy ? null : s.unlockWithBiometrics,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Unlock with biometrics'),
                    ),
                    const SizedBox(height: 18),
                    Text('or', style: TextStyle(color: p.muted)),
                    const SizedBox(height: 18),
                  ],
                  TextField(
                    controller: _input,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: _recovery
                          ? 'Recovery key'
                          : 'Vault passphrase',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  ErrorBanner(s.error),
                  if (wait > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Try again in $wait s',
                        style: TextStyle(color: p.warn),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: s.busy ? null : _submit,
                      child: Text(s.busy ? 'Unlocking…' : 'Unlock'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => setState(() {
                      _recovery = !_recovery;
                      _input.clear();
                      s.clearError();
                    }),
                    child: Text(
                      _recovery ? 'Use my passphrase' : 'Use my recovery key',
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final ok = await confirmDialog(
                        context,
                        title: 'Sign out?',
                        message: 'This removes the vault from this phone. Your synced data stays in the cloud.',
                        confirmLabel: 'Sign out',
                        destructive: true,
                      );
                      if (ok) await s.signOut(force: true);
                    },
                    child: Text('Sign out', style: TextStyle(color: p.muted)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
