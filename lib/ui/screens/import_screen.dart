import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../vault/csv_import.dart';

/// Bring existing passwords in by pasting a CSV export (Chrome, Edge, Firefox,
/// Bitwarden, 1Password, ...). Duplicates are skipped.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});
  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  final _text = TextEditingController();
  ImportParse? _parsed;
  String? _error;
  String? _done;
  bool _busy = false;

  @override
  void dispose() {
    _text.clear(); // the pasted CSV contains plain-text passwords
    _text.dispose();
    super.dispose();
  }

  void _preview() {
    setState(() {
      _done = null;
      try {
        _parsed = parseImport(_text.text);
        _error = _parsed!.rows.isEmpty
            ? 'No passwords were found in that text.'
            : null;
      } on FormatException catch (e) {
        _parsed = null;
        _error = e.message;
      }
    });
  }

  Future<void> _import() async {
    final vault = ref.read(sessionProvider).vault;
    final rows = _parsed?.rows;
    if (vault == null || rows == null || rows.isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await vault.importPasswords(rows);
      _text.clear();
      setState(() {
        _parsed = null;
        _done =
            'Imported ${r.imported} password${r.imported == 1 ? '' : 's'}'
            '${r.duplicates > 0 ? ' (${r.duplicates} already existed and were skipped)' : ''}. '
            'Now delete the CSV file you exported, because it holds your passwords in plain text.';
      });
    } catch (_) {
      setState(
        () => _error = 'Import failed. Nothing was lost; please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Import passwords')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            color: p.accentSoft,
            child: Text(
              '1. In Chrome, Edge, Firefox or your old password manager, export your passwords as a CSV file.\n'
              '2. Open the file in any text editor, copy everything, and paste it below.\n'
              '3. Check the preview, then import. Every password is encrypted individually as it is saved.',
              style: TextStyle(color: p.text, height: 1.45),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            minLines: 8,
            maxLines: 12,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {
              _parsed = null;
              _error = null;
            }),
            decoration: const InputDecoration(
              hintText: 'name,url,username,password\nGitHub,https://github.com,alex,…',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          ErrorBanner(_error),
          if (_done != null)
            AppCard(
              color: p.goodSoft,
              child: Text(_done!, style: TextStyle(color: p.text, height: 1.4)),
            ),
          if (_parsed != null && _parsed!.rows.isNotEmpty) ...[
            AppCard(
              child: Text(
                'Found ${_parsed!.rows.length} password${_parsed!.rows.length == 1 ? '' : 's'}'
                '${_parsed!.skipped > 0 ? ' (${_parsed!.skipped} rows skipped: missing name or password)' : ''}.\n'
                'First: ${_parsed!.rows.take(3).map((r) => r.name).join(', ')}…',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _import,
              child: Text(
                _busy ? 'Importing…' : 'Import ${_parsed!.rows.length}',
              ),
            ),
          ] else
            FilledButton(
              onPressed: _text.text.trim().isEmpty ? null : _preview,
              child: const Text('Preview'),
            ),
        ],
      ),
    );
  }
}
