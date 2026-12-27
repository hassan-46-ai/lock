import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/auth_service.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _register = false;
  bool _obscure = true;
  String? _local;

  @override
  void dispose() {
    _email.dispose();
    _pw.clear();
    _pw2.clear();
    _pw.dispose();
    _pw2.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = ref.read(sessionProvider);
    s.clearError();
    setState(() => _local = null);
    if (!_email.text.contains('@')) {
      setState(() => _local = 'Enter a valid email address.');
      return;
    }
    if (_register) {
      if (_pw.text.length < AuthService.minPasswordLength) {
        setState(
          () => _local =
              'Use at least ${AuthService.minPasswordLength} characters for your account password.',
        );
        return;
      }
      if (_pw.text != _pw2.text) {
        setState(() => _local = 'The passwords do not match.');
        return;
      }
      await s.register(_email.text, _pw.text);
    } else {
      await s.signIn(_email.text, _pw.text);
    }
  }

  Future<void> _forgot() async {
    final s = ref.read(sessionProvider);
    if (!_email.text.contains('@')) {
      setState(() => _local = 'Enter your email first.');
      return;
    }
    await s.resetPassword(_email.text);
    if (mounted && s.error == null)
      showSnack(context, 'Password reset email sent.');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final p = Palette.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LogoTile(size: 56),
                  const SizedBox(height: 24),
                  const Eyebrow('Private & encrypted'),
                  const SizedBox(height: 8),
                  Text(
                    _register ? 'Create your account' : 'Welcome back',
                    style: AppFonts.display(38),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _register
                        ? 'This account only signs you in and syncs encrypted data. Your vault passphrase comes next.'
                        : 'Sign in to sync your encrypted vault.',
                    style: TextStyle(color: p.muted),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'Email'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pw,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: 'Account password',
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
                  if (_register) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _pw2,
                      obscureText: _obscure,
                      decoration: const InputDecoration(
                        labelText: 'Confirm password',
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  ErrorBanner(_local ?? s.error),
                  FilledButton(
                    onPressed: s.busy ? null : _submit,
                    child: s.busy
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Palette.of(context).onAccent,
                            ),
                          )
                        : Text(_register ? 'Create account' : 'Sign in'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => setState(() {
                          _register = !_register;
                          _local = null;
                          s.clearError();
                        }),
                        child: Text(
                          _register
                              ? 'I already have an account'
                              : 'Create an account',
                        ),
                      ),
                      if (!_register)
                        TextButton(
                          onPressed: s.busy ? null : _forgot,
                          child: const Text('Forgot password?'),
                        ),
                    ],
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
