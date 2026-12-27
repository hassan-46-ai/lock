import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../state/providers.dart';

class _OnboardingPage {
  final IconData icon;
  final String title;
  final String body;
  final List<(IconData, String)> steps;
  const _OnboardingPage(this.icon, this.title, this.body, this.steps);
}

const _pages = <_OnboardingPage>[
  _OnboardingPage(
    Icons.lock_outline,
    'Welcome to Lock',
    'One safe place for all your logins. Nothing is ever saved as readable text.',
    [
      (Icons.add_circle_outline, 'Save a login in a few taps'),
      (Icons.search, 'Find any account instantly'),
      (Icons.fingerprint, 'Open the app with your fingerprint or face'),
    ],
  ),
  _OnboardingPage(
    Icons.vpn_key_outlined,
    'A strong password for every account',
    'You never have to think of a password again.',
    [
      (Icons.add, 'Tap + and type the app or website name'),
      (
        Icons.auto_awesome_outlined,
        'Lock makes a random password. Tap the key icon for another one, or type your own',
      ),
      (
        Icons.copy_rounded,
        'Tap the copy icon, then paste it where you log in. The clipboard clears itself',
      ),
    ],
  ),
  _OnboardingPage(
    Icons.shield_outlined,
    'Private by design',
    'Every password is locked with its own key on your phone before it is saved or synced.',
    [
      (
        Icons.password,
        'Your vault passphrase protects those keys and never leaves your phone',
      ),
      (
        Icons.key,
        'Your recovery key is the emergency way back in. Write it down once',
      ),
      (Icons.visibility_off_outlined, 'Not even we can read your passwords'),
    ],
  ),
  _OnboardingPage(
    Icons.sync,
    'Always with you',
    'Works without internet and keeps your phones in step.',
    [
      (
        Icons.cloud_off_outlined,
        'Changes are saved offline and sync when you are back online',
      ),
      (
        Icons.history,
        'Edit a password and the old one stays in History, so you can restore it',
      ),
      (
        Icons.timer_outlined,
        'Auto-lock and a self-clearing clipboard protect you every day',
      ),
    ],
  ),
];

/// Shown once on first launch (before sign-in), and again from Settings.
class OnboardingScreen extends ConsumerStatefulWidget {
  final bool fromSettings;
  const OnboardingScreen({super.key, this.fromSettings = false});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (widget.fromSettings) {
      Navigator.pop(context);
    } else {
      await ref.read(settingsProvider).setOnboardingDone(true);
    }
  }

  void _go(int i) => _controller.animateToPage(
    i,
    duration: const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final last = _index == _pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                height: 48,
                child: last
                    ? null
                    : TextButton(onPressed: _finish, child: const Text('Skip')),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => _PageContent(_pages[i]),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _pages.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _index ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _index
                          ? Palette.of(context).accentText
                          : p.border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
              child: Row(
                children: [
                  if (_index > 0) ...[
                    OutlinedButton(
                      onPressed: () => _go(_index - 1),
                      child: const Text('Back'),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: last ? _finish : () => _go(_index + 1),
                      child: Text(
                        last
                            ? (widget.fromSettings ? 'Done' : 'Get started')
                            : 'Next',
                      ),
                    ),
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

class _PageContent extends StatelessWidget {
  final _OnboardingPage page;
  const _PageContent(this.page);

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            children: [
              const SizedBox(height: 8),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.6, end: 1),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutBack,
                builder: (_, v, child) => Opacity(
                  opacity: v.clamp(0.0, 1.0),
                  child: Transform.scale(scale: v, child: child),
                ),
                child: Container(
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(34),
                  ),
                  child: Icon(
                    page.icon,
                    size: 54,
                    color: Palette.of(context).accentText,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                page.title,
                textAlign: TextAlign.center,
                style: AppFonts.display(34),
              ),
              const SizedBox(height: 10),
              Text(
                page.body,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.muted, fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 24),
              for (final (icon, text) in page.steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(icon, color: Palette.of(context).accentText),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            text,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
