import 'package:flutter/material.dart';

import 'theme.dart';

/// A settings row that opens a bottom sheet with radio options.
class ChoiceTile<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final T value;
  final List<T> options;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  const ChoiceTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return ListTile(
      leading: Icon(icon, color: Palette.of(context).accentText),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(label(value), style: TextStyle(color: p.muted)),
      trailing: Icon(Icons.chevron_right, color: p.muted),
      onTap: () async {
        final v = await showModalBottomSheet<T>(
          context: context,
          backgroundColor: p.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 6),
                for (final o in options)
                  ListTile(
                    title: Text(label(o)),
                    trailing: o == value
                        ? Icon(
                            Icons.check,
                            color: Palette.of(context).accentText,
                          )
                        : null,
                    onTap: () => Navigator.pop(ctx, o),
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
        if (v != null && v != value) onChanged(v);
      },
    );
  }
}
