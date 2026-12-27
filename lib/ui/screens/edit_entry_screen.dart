import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../security/password_generator.dart';
import '../../state/providers.dart';

class EditEntryScreen extends ConsumerStatefulWidget {
  final String id;
  const EditEntryScreen({super.key, required this.id});
  @override
  ConsumerState<EditEntryScreen> createState() => _EditEntryScreenState();
}

class _EditEntryScreenState extends ConsumerState<EditEntryScreen> {
  final _name = TextEditingController();
  final _user = TextEditingController();
  final _pw = TextEditingController();
  final _notes = TextEditingController();
  bool _loaded = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final vault = ref.read(sessionProvider).vault;
    if (vault == null) return;
    try {
      final e = await vault.reveal(widget.id);
      _name.text = e.name;
      _user.text = e.username;
      _pw.text = e.password;
      _notes.text = e.notes;
      if (mounted) setState(() => _loaded = true);
    } catch (_) {
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _pw.clear();
    _name.dispose();
    _user.dispose();
    _pw.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final vault = ref.read(sessionProvider).vault;
    if (vault == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Only a change creates a new version (with a new encryption key).
      await vault.update(
        widget.id,
        name: _name.text,
        username: _user.text,
        password: _pw.text,
        notes: _notes.text,
      );
      if (mounted) {
        Navigator.pop(context);
        showSnack(context, 'Changes saved.');
      }
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = e.toString().contains('required')
              ? 'Name and password are required.'
              : 'Could not save. Please try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Edit account')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Website or app',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _user,
                  decoration: const InputDecoration(
                    labelText: 'Username or email',
                  ),
                ),
                const SizedBox(height: 14),
                PasswordField(
                  controller: _pw,
                  label: 'Password',
                  hint: '',
                  obscure: _obscure,
                  onToggleObscure: () => setState(() => _obscure = !_obscure),
                  onGenerate: () => setState(() {
                    _pw.text = PasswordGenerator().generate(
                      ref.read(settingsProvider).policy,
                    );
                    _obscure = false;
                  }),
                ),
                const SizedBox(height: 6),
                Text(
                  'Changing the password keeps the old one in history and encrypts the new one with a new key.',
                  style: TextStyle(color: p.muted, fontSize: 12),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _notes,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
                const SizedBox(height: 16),
                ErrorBanner(_error),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Saving…' : 'Save changes'),
                ),
              ],
            ),
    );
  }
}
