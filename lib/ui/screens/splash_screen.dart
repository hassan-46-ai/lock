import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../state/providers.dart';

/// Animated splash: a silver key slides into a padlock, the lock clicks, and the
/// shackle swings open. Then the name fades in and [onFinished] is called.
///
/// Timeline (0..1 over 2.8 s):
///   0.00-0.12  padlock appears
///   0.10-0.45  key slides in (stays flat, no rotation)
///   0.46-0.56  tiny "click" (and a light haptic tap)
///   0.56-0.82  shackle lifts and swings open, green ring pulses outward
///   0.80-0.92  key fades away
///   0.78-1.00  "Lock" and the tagline fade in
class SplashScreen extends StatefulWidget {
  final VoidCallback? onFinished;
  const SplashScreen({super.key, this.onFinished});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  bool _clicked = false;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_clicked && _c.value >= 0.5) {
        _clicked = true;
        HapticFeedback.lightImpact();
      }
    });
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        Future<void>.delayed(const Duration(milliseconds: 250), () {
          if (mounted) widget.onFinished?.call();
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.of(context).disableAnimations) {
      _c.value = 1; // reduced motion: show the final frame immediately
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      body: Center(
        child: Semantics(
          label: 'Lock is starting',
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = _c.value;
              final text = _seg(t, 0.78, 1.0, Curves.easeOut);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 170,
                    height: 170,
                    child: CustomPaint(painter: _LockPainter(t, p)),
                  ),
                  const SizedBox(height: 16),
                  Opacity(
                    opacity: text,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - text)),
                      child: Column(
                        children: [
                          Text(
                            'Lock',
                            style: AppFonts.display(52, color: p.text),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Private & encrypted',
                            style: TextStyle(color: p.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Progress of [t] between [a] and [b], eased, clamped to 0..1.
double _seg(double t, double a, double b, [Curve curve = Curves.linear]) =>
    curve.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

class _LockPainter extends CustomPainter {
  final double t;
  final Palette p;
  _LockPainter(this.t, this.p);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100);

    final appear = _seg(t, 0.0, 0.12, Curves.easeOutBack);
    final fade = _seg(t, 0.0, 0.10);
    final keyIn = _seg(t, 0.10, 0.45, Curves.easeOutCubic);
    final click = 1 + 0.04 * math.sin(math.pi * _seg(t, 0.46, 0.56));
    final lift = _seg(t, 0.56, 0.72, Curves.easeOutCubic) * 8;
    final swing =
        _seg(t, 0.62, 0.82, Curves.easeOutBack) * (25 * math.pi / 180);
    final ringT = _seg(t, 0.60, 0.92, Curves.easeOut);
    final keyAlpha = 1 - _seg(t, 0.80, 0.92);

    // Fade the whole drawing in with one layer.
    canvas.saveLayer(
      null,
      Paint()..color = Color.fromARGB((255 * fade).round(), 0, 0, 0),
    );
    canvas.translate(50, 60);
    canvas.scale(0.85 + 0.15 * appear);
    canvas.translate(-50, -60);

    // Success ring behind the lock.
    if (ringT > 0 && ringT < 1) {
      canvas.drawCircle(
        const Offset(50, 64),
        28 + 26 * ringT,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = p.good.withAlpha((255 * 0.6 * (1 - ringT)).round()),
      );
    }

    // Lock (body, keyhole and shackle share the "click" pulse).
    canvas.save();
    canvas.translate(50, 68);
    canvas.scale(click);
    canvas.translate(-50, -68);

    // Shackle: lifts, then tilts about its right leg so the left leg leaves the body.
    final shackle = Path()
      ..moveTo(36, 52)
      ..lineTo(36, 38)
      ..arcToPoint(
        const Offset(64, 38),
        radius: const Radius.circular(14),
        clockwise: true,
      )
      ..lineTo(64, 52);
    canvas.save();
    canvas.translate(64, 52 - lift);
    canvas.rotate(swing);
    canvas.translate(-64, -52);
    canvas.drawPath(
      shackle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = p.accent,
    );
    canvas.restore();

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(24, 50, 52, 40),
        const Radius.circular(10),
      ),
      Paint()..color = p.accent,
    );
    final white = Paint()..color = p.onAccent;
    canvas.drawCircle(const Offset(50, 66), 4.5, white);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(48.6, 66, 2.8, 9),
        const Radius.circular(1.4),
      ),
      white,
    );
    canvas.restore();

    // Key: slides in from the left and stays flat (no rotation).
    if (keyAlpha > 0) {
      canvas.save();
      canvas.translate(50 - 64 * (1 - keyIn), 66);
      final key = Paint()
        ..color = Color.lerp(
          p.bg,
          p.accent,
          0.62,
        )!.withAlpha((255 * keyAlpha).round());
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-34, -2, 34, 4),
          const Radius.circular(2),
        ),
        key,
      );
      canvas.drawRect(const Rect.fromLTWH(-9, 2, 3, 6), key);
      canvas.drawRect(const Rect.fromLTWH(-16, 2, 3, 4), key);
      canvas.drawCircle(const Offset(-40, 0), 8, key);
      canvas.drawCircle(
        const Offset(-40, 0),
        3,
        Paint()..color = p.bg.withAlpha((255 * keyAlpha).round()),
      );
      canvas.restore();
    }

    canvas.restore(); // saveLayer
    canvas.restore(); // scale
  }

  @override
  bool shouldRepaint(_LockPainter old) => old.t != t || old.p != p;
}

/// Shown when we cannot tell whether a vault already exists (offline first run).
class UnreachableScreen extends ConsumerWidget {
  const UnreachableScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined, size: 54),
                const SizedBox(height: 16),
                Text(
                  s.error ?? 'Cannot reach the server.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: s.retryBootstrap,
                  child: const Text('Try again'),
                ),
                TextButton(
                  onPressed: () => s.signOut(force: true),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
