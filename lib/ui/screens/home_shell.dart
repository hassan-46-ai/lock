import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import 'add_entry_dialog.dart';
import 'dashboard_screen.dart';
import 'generator_screen.dart';
import 'security_screen.dart';
import 'settings_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});
  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _index,
          children: const [
            DashboardScreen(),
            GeneratorScreen(),
            SecurityScreen(),
            SettingsScreen(),
          ],
        ),
      ),
      bottomNavigationBar: _BottomBar(
        index: _index,
        onSelect: (i) => setState(() => _index = i),
        onAdd: () => showAddEntry(context),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;
  const _BottomBar({
    required this.index,
    required this.onSelect,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _item(context, Icons.vpn_key_outlined, 'Passwords', 0),
              _item(context, Icons.casino_outlined, 'Generator', 1),
              Transform.translate(
                offset: const Offset(0, -12),
                child: Material(
                  color: Palette.of(context).accent,
                  borderRadius: BorderRadius.circular(29),
                  elevation: 6,
                  shadowColor: Colors.black54,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(29),
                    onTap: onAdd,
                    child: SizedBox(
                      width: 58,
                      height: 58,
                      child: Icon(
                        Icons.add,
                        color: Palette.of(context).onAccent,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),
              _item(context, Icons.shield_outlined, 'Security', 2),
              _item(context, Icons.settings_outlined, 'Settings', 3),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, IconData icon, String label, int i) {
    final p = Palette.of(context);
    final on = index == i;
    final c = on ? Palette.of(context).accentText : p.muted;
    return InkWell(
      onTap: () => onSelect(i),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: c,
                fontSize: 11,
                fontWeight: on ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
