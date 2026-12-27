import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/vault_controller.dart';
import 'format.dart';
import 'theme.dart';

class LogoTile extends StatelessWidget {
  final double size;
  const LogoTile({super.key, this.size = 44});
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: p.border2),
      ),
      child: Icon(Icons.lock_outline, color: p.accentText, size: size * 0.5),
    );
  }
}

/// Small spaced-out capitals, e.g. "PRIVATE · ENCRYPTED".
class Eyebrow extends StatelessWidget {
  final String text;
  final IconData icon;
  const Eyebrow(this.text, {super.key, this.icon = Icons.shield_outlined});
  @override
  Widget build(BuildContext context) {
    final c = Palette.of(context).accentText;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: c),
        const SizedBox(width: 8),
        Text(
          text.toUpperCase(),
          style: TextStyle(
            color: c,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.4,
          ),
        ),
      ],
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final Color? color;
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(18),
    this.color,
  });
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final r = BorderRadius.circular(22);
    return Container(
      decoration: BoxDecoration(
        color: color,
        gradient: color != null
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.surface, p.surface2],
              ),
        borderRadius: r,
        border: Border.all(color: p.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: r,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Quiet monochrome avatar: a hairline circle with a serif initial.
class EntryAvatar extends StatelessWidget {
  final String name;
  final double size;
  const EntryAvatar(this.name, {super.key, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.surface2,
        border: Border.all(color: p.border2),
      ),
      child: Text(
        initial,
        style: AppFonts.display(size * 0.5, color: p.accentText),
      ),
    );
  }
}

/// Thin circular score indicator with a serif number.
class HealthRing extends StatelessWidget {
  final int score;
  final double size;
  const HealthRing({super.key, required this.score, this.size = 84});
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: score / 100),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => CustomPaint(
              size: Size.square(size),
              painter: _RingPainter(v, p.border2, p.accent),
            ),
          ),
          Text('$score', style: AppFonts.display(size * 0.38, color: p.text)),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value;
  final Color track;
  final Color color;
  _RingPainter(this.value, this.track, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    const w = 3.0;
    final rect = Rect.fromLTWH(w / 2, w / 2, size.width - w, size.height - w);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = track,
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.track != track || old.color != color;
}

class Chip2 extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final IconData? icon;
  const Chip2(
    this.text, {
    super.key,
    required this.bg,
    required this.fg,
    this.icon,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
        ],
        Text(
          text,
          style: TextStyle(
            color: fg,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

/// Shows synchronisation status; tap to sync now.
class SyncChip extends StatelessWidget {
  final VaultController vault;
  const SyncChip(this.vault, {super.key});
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    late final String text;
    late final IconData icon;
    late final Color fg;
    switch (vault.syncState) {
      case SyncState.syncing:
        text = 'Syncing…';
        icon = Icons.sync;
        fg = p.accentText;
      case SyncState.offline:
        text = vault.pending > 0
            ? 'Offline · ${vault.pending} pending'
            : 'Offline';
        icon = Icons.cloud_off_outlined;
        fg = p.warn;
      case SyncState.error:
        text = 'Sync problem';
        icon = Icons.error_outline;
        fg = p.danger;
      case SyncState.idle:
        text = vault.pending > 0
            ? '${vault.pending} pending'
            : vault.lastSync == null
            ? 'Not synced yet'
            : 'Synced ${timeAgo(vault.lastSync!)}';
        icon = vault.pending > 0
            ? Icons.cloud_upload_outlined
            : Icons.cloud_done_outlined;
        fg = vault.pending > 0 ? p.warn : p.good;
    }
    return GestureDetector(
      onTap: vault.syncNow,
      child: Chip2(text, bg: p.surface, fg: fg, icon: icon),
    );
  }
}

class ErrorBanner extends StatelessWidget {
  final String? message;
  const ErrorBanner(this.message, {super.key});
  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: p.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message!, style: TextStyle(color: p.danger)),
          ),
        ],
      ),
    );
  }
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final p = Palette.of(context);
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: p.danger)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

class PasswordField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final VoidCallback? onGenerate;
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.obscure,
    required this.onToggleObscure,
    this.onGenerate,
  });
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    obscureText: obscure,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: obscure ? 'Show' : 'Hide',
            icon: Icon(
              obscure
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
            onPressed: onToggleObscure,
          ),
          if (onGenerate != null)
            IconButton(
              tooltip: 'Generate a new password',
              icon: const Icon(Icons.vpn_key_outlined),
              onPressed: onGenerate,
            ),
        ],
      ),
    ),
  );
}

/// Text with the words from [query] highlighted (used in search results).
class HighlightText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle? style;
  final int maxLines;
  const HighlightText(
    this.text, {
    super.key,
    this.query = '',
    this.style,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final base = style ?? DefaultTextStyle.of(context).style;
    final tokens = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final lower = text.toLowerCase();
    if (tokens.isEmpty || lower.length != text.length) {
      return Text(
        text,
        style: base,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }
    final mark = List<bool>.filled(text.length, false);
    for (final t in tokens) {
      var i = lower.indexOf(t);
      while (i >= 0) {
        for (var k = i; k < i + t.length && k < mark.length; k++) {
          mark[k] = true;
        }
        i = lower.indexOf(t, i + t.length);
      }
    }
    final hi = base.copyWith(
      color: p.accentText,
      fontWeight: FontWeight.w800,
      backgroundColor: p.accentText.withAlpha(45),
    );
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= text.length; i++) {
      if (i == text.length || mark[i] != mark[start]) {
        spans.add(
          TextSpan(
            text: text.substring(start, i),
            style: mark[start] ? hi : null,
          ),
        );
        start = i;
      }
    }
    return Text.rich(
      TextSpan(style: base, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
