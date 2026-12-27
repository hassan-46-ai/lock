import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import 'edit_entry_screen.dart';
import 'history_screen.dart';

class EntryDetailsScreen extends ConsumerStatefulWidget {
  final String id;
  const EntryDetailsScreen({super.key, required this.id});
  @override
  ConsumerState<EntryDetailsScreen> createState() => _EntryDetailsScreenState();
}

class _EntryDetailsScreenState extends ConsumerState<EntryDetailsScreen> {
  String? _password; // plaintext exists only while revealed
  String _notes = '';
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  @override
  void dispose() {
    _password = null; // drop the reference
    super.dispose();
  }

  Future<void> _loadNotes() async {
    final vault = ref.read(sessionProvider).vault;
    if (vault == null) return;
    try {
      final e = await vault.reveal(widget.id); // password is not kept
      if (mounted)
        setState(() {
          _notes = e.notes;
          _loaded = true;
        });
    } catch (_) {
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _toggle() async {
    if (_password != null) {
      setState(() => _password = null);
      return;
    }
    final e = await ref.read(sessionProvider).vault?.reveal(widget.id);
    if (e != null && mounted) setState(() => _password = e.password);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final vault = session.vault;
    final p = Palette.of(context);
    final matches =
        vault?.list().where((e) => e.id == widget.id).toList() ?? [];
    if (vault == null || matches.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final e = matches.first;
    final seconds = ref.watch(settingsProvider).clipboardClearSeconds;

    Widget row(String label, Widget child, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 4),
                child,
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Account details'),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EditEntryScreen(id: e.id),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              EntryAvatar(e.name, size: 60),
              const SizedBox(width: 16),
              Expanded(child: Text(e.name, style: AppFonts.display(30))),
            ],
          ),
          const SizedBox(height: 20),
          AppCard(
            child: Column(
              children: [
                row(
                  'Username',
                  SelectableText(e.username.isEmpty ? '—' : e.username),
                  trailing: e.username.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 20),
                          onPressed: () async {
                            await vault.copyText(e.username);
                            if (context.mounted)
                              showSnack(context, 'Username copied.');
                          },
                        ),
                ),
                Divider(color: p.border),
                row(
                  'Password',
                  Text(
                    _password ?? '••••••••••••',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: _password == null ? 'Reveal' : 'Hide',
                        icon: Icon(
                          _password == null
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: _toggle,
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        icon: const Icon(Icons.copy_rounded, size: 20),
                        onPressed: () async {
                          await vault.copyPassword(e.id);
                          if (context.mounted) {
                            showSnack(
                              context,
                              seconds == 0
                                  ? 'Password copied.'
                                  : 'Password copied. Clears in $seconds s.',
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
                if (e.weak) ...[
                  Divider(color: p.border),
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: p.warn,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'This password is weak. Edit the account to generate a stronger one.',
                        ),
                      ),
                    ],
                  ),
                ],
                if (_loaded && _notes.isNotEmpty) ...[
                  Divider(color: p.border),
                  row('Notes', SelectableText(_notes)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              children: [
                row('Created', Text(formatDateTime(e.createdAt))),
                row('Last modified', Text(formatDateTime(e.updatedAt))),
                row('Version', Text('${e.version}')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            icon: const Icon(Icons.history),
            label: const Text('Password history'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => HistoryScreen(id: e.id)),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: p.danger),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete account'),
            onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: 'Delete ${e.name}?',
                message: 'The password and its history will be permanently deleted on all your devices.',
                confirmLabel: 'Delete',
                destructive: true,
              );
              if (ok) {
                await vault.delete(e.id);
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
    );
  }
}
