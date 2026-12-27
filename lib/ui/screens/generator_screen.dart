import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../security/password_generator.dart';
import '../../state/providers.dart';
import 'add_entry_dialog.dart';

class GeneratorScreen extends ConsumerStatefulWidget {
  const GeneratorScreen({super.key});
  @override
  ConsumerState<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends ConsumerState<GeneratorScreen> {
  String _pw = '';
  bool _lower = true, _upper = true, _digits = true, _symbols = true;
  bool _ambiguous = false;
  double? _length;

  PasswordPolicy _policy(int fallbackLength) => PasswordPolicy(
    length: (_length ?? fallbackLength.toDouble()).round(),
    lower: _lower,
    upper: _upper,
    digits: _digits,
    symbols: _symbols,
    excludeAmbiguous: _ambiguous,
  );

  void _regen(PasswordPolicy pol) {
    try {
      setState(() => _pw = PasswordGenerator().generate(pol));
    } catch (_) {
      showSnack(context, 'Enable at least one character type.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final p = Palette.of(context);
    final pol = _policy(settings.passwordLength);
    if (_pw.isEmpty) _pw = PasswordGenerator().generate(pol);
    final bits = pol.pools.isEmpty ? 0 : pol.estimatedEntropyBits.round();

    Widget toggle(String t, bool v, ValueChanged<bool> f) => FilterChip(
      label: Text(t),
      selected: v,
      onSelected: (x) {
        f(x);
        _regen(_policy(settings.passwordLength));
      },
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        const Eyebrow('Password generator', icon: Icons.casino_outlined),
        const SizedBox(height: 8),
        Text('Generate a strong password', style: AppFonts.display(35)),
        const SizedBox(height: 18),
        AppCard(
          child: Column(
            children: [
              SelectableText(
                _pw,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '≈ $bits bits of entropy',
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('Regenerate'),
                    onPressed: () => _regen(pol),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy'),
                    onPressed: () async {
                      await ref.read(sessionProvider).vault?.copyText(_pw);
                      if (context.mounted) showSnack(context, 'Copied.');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'Length',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  Text(
                    '${pol.length}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Palette.of(context).accentText,
                    ),
                  ),
                ],
              ),
              Slider(
                value: pol.length.toDouble(),
                min: PasswordPolicy.minLength.toDouble(),
                max: 64,
                divisions: 64 - PasswordPolicy.minLength,
                onChanged: (v) => setState(() => _length = v),
                onChangeEnd: (_) => _regen(_policy(settings.passwordLength)),
              ),
              Wrap(
                spacing: 8,
                children: [
                  toggle('a–z', _lower, (v) => _lower = v),
                  toggle('A–Z', _upper, (v) => _upper = v),
                  toggle('0–9', _digits, (v) => _digits = v),
                  toggle('!@#', _symbols, (v) => _symbols = v),
                  toggle('No look-alikes', _ambiguous, (v) => _ambiguous = v),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Use for a new account'),
          onPressed: () => showAddEntry(context, presetPassword: _pw),
        ),
      ],
    );
  }
}
