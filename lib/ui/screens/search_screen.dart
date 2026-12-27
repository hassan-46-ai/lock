import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';
import 'add_entry_dialog.dart';
import 'entry_list.dart';

/// Full-screen search. Results appear directly under the search box and stay
/// visible ABOVE the keyboard, updating on every letter you type.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});
  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(sessionProvider).vault;
    if (vault == null) return const Scaffold(body: SizedBox.shrink());
    final p = Palette.of(context);
    final q = _q.text.trim();
    final results = vault.list(query: q);
    final shown = q.isEmpty
        ? ([...results]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)))
              .take(8)
              .toList()
        : results;

    return Scaffold(
      // The body shrinks when the keyboard opens, so results stay visible above it.
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _q,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search accounts or usernames',
                        prefixIcon: Icon(Icons.search, color: p.muted),
                        suffixIcon: q.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(_q.clear),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  q.isEmpty
                      ? (shown.isEmpty ? '' : 'RECENTLY UPDATED')
                      : '${results.length} ${results.length == 1 ? 'RESULT' : 'RESULTS'}',
                  style: TextStyle(
                    color: p.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
            Expanded(
              child: q.isNotEmpty && results.isEmpty
                  ? _NoResults(
                      query: q,
                      onAdd: () => showAddEntry(context, presetName: q),
                    )
                  : ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      children: [
                        for (final e in shown)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: EntryTile(e, query: q),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoResults extends StatelessWidget {
  final String query;
  final VoidCallback onAdd;
  const _NoResults({required this.query, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off, size: 48, color: p.muted),
            const SizedBox(height: 12),
            Text(
              'No match for “$query”',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Check the spelling, or type fewer letters.',
              style: TextStyle(color: p.muted),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add it as a new account'),
            ),
          ],
        ),
      ),
    );
  }
}
