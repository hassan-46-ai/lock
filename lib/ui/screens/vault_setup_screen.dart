import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../security/vault_keys.dart';
import '../../state/providers.dart';

/// First-run step: choose the vault passphrase that protects the encryption key.
class VaultSetupScreen extends ConsumerStatefulWidget {
  const VaultSetupScreen({super.key});
  @override
  ConsumerState<VaultSetupScreen> createState() => _VaultSetupScreenState();
}

class _VaultSetupScreenState extends ConsumerState<VaultSetupScreen> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  bool _obscure = true;
  String? _local;

  @override
  void dispose() {
    _a.clear();
    _b.clear();
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  String get _strength {
    final n = _a.text.length;
    if (n == 0) return '';
    if (n < VaultKeyService.minPassphraseLength) return 'Too short';
    if (n < 12) return 'Weak: use more characters or several words';
    if (n < 16) return 'OK';
    return 'Strong';
  }

  Future<void> _go() async {
    if (_a.text != _b.text) {
      setState(() => _local = 'The passphrases do not match.');
      return;
    }
    setState(() => _local = null);
    await ref.read(sessionProvider).createVault(_a.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton(
            onPressed: () => s.signOut(force: true),
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Eyebrow('Vault encryption', icon: Icons.lock_outline),
                  const SizedBox(height: 8),
                  Text(
                    'Create your vault passphrase',
                    style: AppFonts.display(35),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'It protects the key that encrypts every password in this app. '
                    'It never leaves this phone.',
                    style: TextStyle(color: p.muted),
                  ),
                  const SizedBox(height: 18),
                  AppCard(
                    color: p.accentSoft,
                    child: Text(
                      'If you forget this passphrase AND lose your recovery key, '
                      'nobody (including us and Firebase) can recover your passwords.',
                      style: TextStyle(
                        color: p.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _a,
                    obscureText: _obscure,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Vault passphrase',
                      helperText: _strength,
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
                  const SizedBox(height: 12),
                  TextField(
                    controller: _b,
                    obscureText: _obscure,
                    decoration: const InputDecoration(
                      labelText: 'Confirm passphrase',
                    ),
                  ),
                  const SizedBox(height: 16),
                  ErrorBanner(_local ?? s.error),
                  FilledButton(
                    onPressed: s.busy ? null : _go,
                    child: Text(s.busy ? 'Deriving keys…' : 'Continue'),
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
