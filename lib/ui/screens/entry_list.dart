import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../vault/models.dart';
import 'edit_entry_screen.dart';
import 'entry_details_screen.dart';

void openEntry(BuildContext context, String id) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => EntryDetailsScreen(id: id)));

/// One account card: avatar, name, username, copy button and a menu.
class EntryTile extends ConsumerWidget {
  final EntrySummary entry;
  final String query;
  const EntryTile(this.entry, {super.key, this.query = ''});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final settings = ref.watch(settingsProvider);
    final fav = settings.isFavorite(entry.id);

    Future<void> copy() async {
      final vault = ref.read(sessionProvider).vault;
      if (vault == null) return;
      await vault.copyPassword(entry.id);
      final s = settings.clipboardClearSeconds;
      if (context.mounted) {
        showSnack(
          context,
          s == 0 ? 'Password copied.' : 'Password copied. Clears in $s s.',
        );
      }
    }

    Future<void> onMenu(String v) async {
      switch (v) {
        case 'open':
          openEntry(context, entry.id);
        case 'edit':
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => EditEntryScreen(id: entry.id),
            ),
          );
        case 'fav':
          await settings.toggleFavorite(entry.id);
        case 'delete':
          final ok = await confirmDialog(
            context,
            title: 'Delete ${entry.name}?',
            message: 'The password and its history will be permanently deleted on all your devices.',
            confirmLabel: 'Delete',
            destructive: true,
          );
          if (ok) await ref.read(sessionProvider).vault?.delete(entry.id);
      }
    }

    return AppCard(
      onTap: () => openEntry(context, entry.id),
      onLongPress: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => EditEntryScreen(id: entry.id)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Row(
        children: [
          EntryAvatar(entry.name),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: HighlightText(
                        entry.name,
                        query: query,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    if (fav)
                      Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: Palette.of(context).accentText,
                        ),
                      ),
                    if (entry.weak)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: p.warn,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                HighlightText(
                  entry.username.isEmpty ? 'No username' : entry.username,
                  query: query,
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy password',
            icon: Icon(Icons.copy_rounded, color: p.muted, size: 20),
            onPressed: copy,
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_horiz, color: p.muted),
            onSelected: onMenu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'open', child: Text('View')),
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(
                value: 'fav',
                child: Text(fav ? 'Remove from favorites' : 'Add to favorites'),
              ),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }
}

class EntryList extends StatelessWidget {
  final List<EntrySummary> entries;
  const EntryList(this.entries, {super.key});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final e in entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: EntryTile(e),
        ),
    ],
  );
}
