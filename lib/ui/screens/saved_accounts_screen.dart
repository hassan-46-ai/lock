import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import 'dashboard_screen.dart';
import 'entry_list.dart';

/// Full list of saved accounts with search and filter.
class SavedAccountsScreen extends ConsumerStatefulWidget {
  const SavedAccountsScreen({super.key});
  @override
  ConsumerState<SavedAccountsScreen> createState() =>
      _SavedAccountsScreenState();
}

class _SavedAccountsScreenState extends ConsumerState<SavedAccountsScreen> {
  final _q = TextEditingController();
  EntrySort _sort = EntrySort.name;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(sessionProvider).vault;
    final p = Palette.of(context);
    final items = vault == null
        ? []
        : applySort(vault.list(query: _q.text), _sort);
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Saved accounts',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          PopupMenuButton<EntrySort>(
            icon: const Icon(Icons.filter_list),
            onSelected: (v) => setState(() => _sort = v),
            itemBuilder: (_) => [
              for (final s in EntrySort.values)
                CheckedPopupMenuItem(
                  value: s,
                  checked: _sort == s,
                  child: Text(sortLabel(s)),
                ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search accounts or usernames',
              prefixIcon: Icon(Icons.search, color: p.muted),
            ),
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'No accounts found.',
                  style: TextStyle(color: p.muted),
                ),
              ),
            )
          else
            EntryList([for (final e in items) e]),
        ],
      ),
    );
  }
}
