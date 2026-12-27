import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';
import '../../vault/models.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  final String id;
  const HistoryScreen({super.key, required this.id});
  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  List<HistoryItem>? _items;
  int? _revealedVersion;
  String? _revealedPassword;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _revealedPassword = null;
    super.dispose();
  }

  Future<void> _load() async {
    final vault = ref.read(sessionProvider).vault;
    if (vault == null) return;
    final h = await vault.history(widget.id);
    if (mounted) setState(() => _items = h);
  }

  Future<void> _toggle(int version) async {
    if (_revealedVersion == version) {
      setState(() {
        _revealedVersion = null;
        _revealedPassword = null;
      });
      return;
    }
    final e = await ref
        .read(sessionProvider)
        .vault
        ?.revealVersion(widget.id, version);
    if (e != null && mounted)
      setState(() {
        _revealedVersion = version;
        _revealedPassword = e.password;
      });
  }

  Future<void> _restore(int version) async {
    final ok = await confirmDialog(
      context,
      title: 'Restore version $version?',
      message: 'It becomes the current password as a NEW version. Nothing in the history is deleted.',
      confirmLabel: 'Restore',
    );
    if (!ok) return;
    await ref.read(sessionProvider).vault?.restore(widget.id, version);
    _revealedVersion = null;
    _revealedPassword = null;
    await _load();
    if (mounted) showSnack(context, 'Restored as the current password.');
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final items = _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Password history')),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Each version is encrypted with its own key. Older versions are removed '
                  'when the history limit (Security settings) is exceeded.',
                  style: TextStyle(color: p.muted),
                ),
                const SizedBox(height: 14),
                for (final h in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Version ${h.version}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (h.isCurrent)
                                Chip2('Current', bg: p.goodSoft, fg: p.good),
                              const Spacer(),
                              Text(
                                formatDateTime(h.createdAt),
                                style: TextStyle(color: p.muted, fontSize: 12),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _revealedVersion == h.version
                                      ? _revealedPassword ?? ''
                                      : '••••••••••••',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  _revealedVersion == h.version
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                                onPressed: () => _toggle(h.version),
                              ),
                              if (!h.isCurrent)
                                TextButton(
                                  onPressed: () => _restore(h.version),
                                  child: const Text('Restore'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
