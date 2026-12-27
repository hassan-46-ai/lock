import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../security/password_generator.dart';
import '../../state/providers.dart';

Future<void> showAddEntry(
  BuildContext context, {
  String? presetPassword,
  String? presetName,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      AddEntryDialog(presetPassword: presetPassword, presetName: presetName),
);

/// "Add a password": name, username, and an automatically generated password
/// that can be regenerated or edited before saving.
class AddEntryDialog extends ConsumerStatefulWidget {
  final String? presetPassword;
  final String? presetName;
  const AddEntryDialog({super.key, this.presetPassword, this.presetName});
  @override
  ConsumerState<AddEntryDialog> createState() => _AddEntryDialogState();
}

class _AddEntryDialogState extends ConsumerState<AddEntryDialog> {
  final _name = TextEditingController();
  final _user = TextEditingController();
  final _pw = TextEditingController();
  bool _obscure = false; // the generated password is previewed by default
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.text = widget.presetName ?? '';
    _pw.text = widget.presetPassword ?? _generate();
  }

  String _generate() =>
      PasswordGenerator().generate(ref.read(settingsProvider).policy);

  @override
  void dispose() {
    _pw.clear();
    _name.dispose();
    _user.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final vault = ref.read(sessionProvider).vault;
    if (vault == null) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter a website or app name.');
      return;
    }
    if (_pw.text.isEmpty) {
      setState(() => _error = 'Password cannot be empty.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await vault.create(
        name: _name.text,
        username: _user.text,
        password: _pw.text,
      );
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, 'Saved securely.');
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'Could not save. Please try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Dialog(
      backgroundColor: p.surface,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Eyebrow('Encrypted entry', icon: Icons.lock_outline),
                      SizedBox(height: 10),
                      Text('Add a password', style: AppFonts.display(32)),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Website or app',
                hintText: 'e.g. Dropbox',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _user,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Username or email',
                hintText: 'name@email.com',
              ),
            ),
            const SizedBox(height: 14),
            PasswordField(
              controller: _pw,
              label: 'Password',
              hint: 'Enter a strong password',
              obscure: _obscure,
              onToggleObscure: () => setState(() => _obscure = !_obscure),
              onGenerate: () => setState(() => _pw.text = _generate()),
            ),
            const SizedBox(height: 6),
            Text(
              'A strong password was generated for you. Tap the key to regenerate, or type your own.',
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(_error),
            ],
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.lock_outline, size: 18),
                  label: Text(_busy ? 'Saving…' : 'Save securely'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
