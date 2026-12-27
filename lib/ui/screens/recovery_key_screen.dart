import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

/// Shows the recovery key exactly once. It is not stored anywhere.
class RecoveryKeyScreen extends ConsumerStatefulWidget {
  const RecoveryKeyScreen({super.key});
  @override
  ConsumerState<RecoveryKeyScreen> createState() => _RecoveryKeyScreenState();
}

class _RecoveryKeyScreenState extends ConsumerState<RecoveryKeyScreen> {
  bool _saved = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final p = Palette.of(context);
    final key = s.recoveryKey ?? '';
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Eyebrow('Recovery key', icon: Icons.vpn_key_outlined),
                  const SizedBox(height: 8),
                  Text('Save your recovery key', style: AppFonts.display(35)),
                  const SizedBox(height: 10),
                  Text(
                    'This is the only way back into your vault if you forget your passphrase '
                    'or move to a new phone. It is shown once. Write it down or store it in a safe place, '
                    'not in a screenshot or note on this phone.',
                    style: TextStyle(color: p.muted),
                  ),
                  const SizedBox(height: 18),
                  AppCard(
                    child: SelectableText(
                      key,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy (clears automatically)'),
                      onPressed: () async {
                        await s.clipboard.copy(key, clearAfterSeconds: 30);
                        if (context.mounted)
                          showSnack(
                            context,
                            'Copied. The clipboard clears in 30 s.',
                          );
                      },
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _saved,
                    onChanged: (v) => setState(() => _saved = v ?? false),
                    title: const Text('I have saved my recovery key'),
                  ),
                  const SizedBox(height: 8),
                  ErrorBanner(s.error),
                  FilledButton(
                    onPressed: _saved && !s.busy
                        ? s.confirmRecoveryKeySaved
                        : null,
                    child: Text(s.busy ? 'Saving…' : 'Create my vault'),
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
