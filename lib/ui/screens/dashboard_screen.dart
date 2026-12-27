import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../security/password_generator.dart';
import '../../settings/app_settings.dart';
import '../../state/providers.dart';
import '../../vault/models.dart';
import 'add_entry_dialog.dart';
import 'entry_list.dart';
import 'saved_accounts_screen.dart';
import 'search_screen.dart';

enum EntrySort { name, added, modified, weakOnly }

String sortLabel(EntrySort s) => switch (s) {
  EntrySort.name => 'Name (A–Z)',
  EntrySort.added => 'Recently added',
  EntrySort.modified => 'Recently modified',
  EntrySort.weakOnly => 'Weak passwords only',
};

List<EntrySummary> applySort(List<EntrySummary> l, EntrySort s) {
  final r = [...l];
  switch (s) {
    case EntrySort.name:
      break; // list() is already name-sorted
    case EntrySort.added:
      r.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    case EntrySort.modified:
      r.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    case EntrySort.weakOnly:
      return r.where((e) => e.weak).toList();
  }
  return r;
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});
  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _tab = 0;
  EntrySort _sort = EntrySort.name;
  String _quick = '';

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final settings = ref.watch(settingsProvider);
    final vault = session.vault;
    if (vault == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    final stats = vault.stats();
    if (_quick.isEmpty) _quick = PasswordGenerator().generate(settings.policy);

    var items = vault.list();
    if (_tab == 1)
      items = items.where((e) => settings.isFavorite(e.id)).toList();
    items = applySort(items, _sort);
    final shown = (_tab == 1 || _sort == EntrySort.weakOnly)
        ? items
        : items.take(5).toList();
    final dark = Theme.of(context).brightness == Brightness.dark;

    final needAttention = stats.weakCount + stats.reusedCount;
    final label = stats.healthScore >= 90
        ? 'Excellent'
        : stats.healthScore >= 70
        ? 'Good'
        : 'Needs work';
    final labelColor = stats.healthScore >= 70 ? p.good : p.warn;
    final labelBg = stats.healthScore >= 70 ? p.goodSoft : p.surface;

    return RefreshIndicator(
      onRefresh: () async {
        await vault.syncNow();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          // ---- header: logo, search, theme toggle ----
          Row(
            children: [
              const LogoTile(size: 40),
              const SizedBox(width: 10),
              const Text(
                'Lock',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  button: true,
                  label: 'Search your vault',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).push(
                      PageRouteBuilder<void>(
                        transitionDuration: const Duration(milliseconds: 200),
                        pageBuilder: (_, __, ___) => const SearchScreen(),
                        transitionsBuilder: (_, a, __, child) =>
                            FadeTransition(opacity: a, child: child),
                      ),
                    ),
                    child: Container(
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.search, color: p.muted),
                          const SizedBox(width: 8),
                          Text(
                            'Search your vault…',
                            style: TextStyle(color: p.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Toggle theme',
                icon: Icon(
                  dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                ),
                onPressed: () =>
                    settings.setTheme(dark ? AppTheme.light : AppTheme.dark),
              ),
            ],
          ),
          const SizedBox(height: 26),

          // ---- title ----
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Eyebrow('Private & encrypted'),
                    const SizedBox(height: 10),
                    Text('Your passwords', style: AppFonts.display(40)),
                    const SizedBox(height: 8),
                    Text(
                      'Keep every login safe, organized, and ready when you need it.',
                      style: TextStyle(color: p.muted, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: () => showAddEntry(context),
                child: const Text('Add\npassword', textAlign: TextAlign.center),
              ),
            ],
          ),
          const SizedBox(height: 22),

          // ---- vault health ----
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Row(
                  children: [
                    HealthRing(score: stats.healthScore),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stats.total == 0
                                ? 'Your vault is empty'
                                : needAttention == 0
                                ? 'Your vault is in great shape'
                                : 'Your vault needs attention',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Chip2(label, bg: labelBg, fg: labelColor),
                          const SizedBox(height: 8),
                          Text(
                            stats.total == 0
                                ? 'Add your first account to get started.'
                                : needAttention == 0
                                ? 'All passwords are unique and strong.'
                                : '${stats.weakCount} weak, ${stats.reusedCount} reused. Tap one to update it.',
                            style: TextStyle(
                              color: p.muted,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Chip2(
                      '${stats.total} saved',
                      bg: p.surface,
                      fg: p.text,
                      icon: Icons.lock_outline,
                    ),
                    const SizedBox(width: 8),
                    if (vault.syncEnabled)
                      SyncChip(vault)
                    else
                      Chip2(
                        'Stored on this phone',
                        bg: p.surface,
                        fg: p.good,
                        icon: Icons.phone_android,
                      ),
                    if (vault.conflictsResolved > 0) ...[
                      const SizedBox(width: 8),
                      Chip2(
                        '${vault.conflictsResolved} merged',
                        bg: p.surface,
                        fg: p.warn,
                        icon: Icons.merge_type,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (vault.corruptRecordIds.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppCard(
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: p.danger),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${vault.corruptRecordIds.length} entries could not be decrypted and are hidden.',
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          // ---- quick generate ----
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Quick generate', icon: Icons.bolt_outlined),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        _quick,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Regenerate',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => setState(
                        () => _quick = PasswordGenerator().generate(
                          settings.policy,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy',
                      icon: const Icon(Icons.copy_rounded, size: 20),
                      onPressed: () async {
                        await vault.copyText(_quick);
                        if (context.mounted) showSnack(context, 'Copied.');
                      },
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () =>
                        showAddEntry(context, presetPassword: _quick),
                    child: const Text('Save as new account'),
                  ),
                ),
              ],
            ),
          ),

          // ---- recently modified ----
          if (stats.recentlyModified.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              'Recently modified',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final e in stats.recentlyModified)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        avatar: EntryAvatar(e.name, size: 22),
                        label: Text(e.name),
                        onPressed: () => openEntry(context, e.id),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 22),

          // ---- tabs + filter ----
          Row(
            children: [
              _Tab(
                'All passwords',
                _tab == 0,
                count: stats.total,
                onTap: () => setState(() => _tab = 0),
              ),
              const SizedBox(width: 18),
              _Tab(
                'Favorites',
                _tab == 1,
                onTap: () => setState(() => _tab = 1),
              ),
              const Spacer(),
              PopupMenuButton<EntrySort>(
                onSelected: (v) => setState(() => _sort = v),
                itemBuilder: (_) => [
                  for (final s in EntrySort.values)
                    CheckedPopupMenuItem(
                      value: s,
                      checked: _sort == s,
                      child: Text(sortLabel(s)),
                    ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.grid_view_rounded, size: 16),
                      SizedBox(width: 6),
                      Text(
                        'Filter',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 36),
              child: Center(
                child: Text(
                  _tab == 1
                      ? 'No favorites yet. Use the ⋯ menu on an account.'
                      : stats.total == 0
                      ? 'No accounts yet. Tap + to add one.'
                      : 'Nothing to show.',
                  style: TextStyle(color: p.muted),
                ),
              ),
            )
          else
            EntryList(shown),
          if (items.length > shown.length)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SavedAccountsScreen(),
                  ),
                ),
                child: const Text('View all passwords →'),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final String text;
  final bool on;
  final int? count;
  final VoidCallback onTap;
  const _Tab(this.text, this.on, {this.count, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: on ? Palette.of(context).accentText : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              text,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: on ? p.text : p.muted,
              ),
            ),
            if (count != null) ...[
              const SizedBox(width: 8),
              Chip2(
                '$count',
                bg: p.accentSoft,
                fg: Palette.of(context).accentText,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
