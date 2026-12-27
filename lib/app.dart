import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'settings/app_settings.dart';
import 'state/providers.dart';
import 'state/session_controller.dart';
import 'ui/screens/auth_screen.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/recovery_key_screen.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/screens/unlock_screen.dart';
import 'ui/screens/vault_setup_screen.dart';

final navigatorKey = GlobalKey<NavigatorState>();

class LockApp extends ConsumerWidget {
  const LockApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(settingsProvider.select((s) => s.theme));
    return MaterialApp(
      title: 'Lock',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (theme) {
        AppTheme.light => ThemeMode.light,
        AppTheme.dark => ThemeMode.dark,
        AppTheme.system => ThemeMode.system,
      },
      builder: (context, child) =>
          AutoLockScope(child: child ?? const SizedBox()),
      home: const RootGate(),
    );
  }
}

/// Chooses the top-level screen from the session phase. The animated splash plays
/// once per app start and always for its full length, even if loading is faster.
class RootGate extends ConsumerStatefulWidget {
  const RootGate({super.key});
  @override
  ConsumerState<RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<RootGate> {
  bool _splashDone = false;

  @override
  Widget build(BuildContext context) {
    final phase = ref.watch(sessionProvider.select((s) => s.phase));
    final onboarded = ref.watch(
      settingsProvider.select((s) => s.onboardingDone),
    );

    final Widget page;
    if (!_splashDone || phase == SessionPhase.booting) {
      page = SplashScreen(
        key: const ValueKey('splash'),
        onFinished: () {
          if (mounted) setState(() => _splashDone = true);
        },
      );
    } else {
      page = switch (phase) {
        SessionPhase.booting => const SizedBox.shrink(),
        SessionPhase.signedOut =>
          onboarded
              ? const AuthScreen(key: ValueKey('auth'))
              : const OnboardingScreen(key: ValueKey('onboarding')),
        SessionPhase.unreachable => const UnreachableScreen(
          key: ValueKey('unreachable'),
        ),
        SessionPhase.needsVaultSetup => const VaultSetupScreen(
          key: ValueKey('setup'),
        ),
        SessionPhase.showRecoveryKey => const RecoveryKeyScreen(
          key: ValueKey('recovery'),
        ),
        SessionPhase.locked => const UnlockScreen(key: ValueKey('unlock')),
        SessionPhase.unlocked => const HomeShell(key: ValueKey('home')),
      };
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      child: page,
    );
  }
}

/// Locks the vault after inactivity or when the app is left, closes any open
/// screens when locking, and re-syncs when the app returns or the network is back.
class AutoLockScope extends ConsumerStatefulWidget {
  final Widget child;
  const AutoLockScope({super.key, required this.child});
  @override
  ConsumerState<AutoLockScope> createState() => _AutoLockScopeState();
}

class _AutoLockScopeState extends ConsumerState<AutoLockScope>
    with WidgetsBindingObserver {
  Timer? _idle;
  DateTime? _pausedAt;
  StreamSubscription<List<ConnectivityResult>>? _net;

  SessionController get _session => ref.read(sessionProvider);
  int get _timeout => ref.read(settingsProvider).autoLockSeconds;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _net = Connectivity().onConnectivityChanged.listen((r) {
      if (!r.contains(ConnectivityResult.none)) _session.vault?.onOnline();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle?.cancel();
    _net?.cancel();
    super.dispose();
  }

  void _touch() {
    _idle?.cancel();
    if (_session.phase != SessionPhase.unlocked) return;
    final t = _timeout == 0 ? 120 : _timeout;
    _idle = Timer(Duration(seconds: t), _session.lock);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
      if (_timeout == 0) _session.lock();
    } else if (state == AppLifecycleState.resumed) {
      final p = _pausedAt;
      _pausedAt = null;
      if (_session.phase != SessionPhase.unlocked) return;
      if (p != null &&
          _timeout > 0 &&
          DateTime.now().difference(p).inSeconds >= _timeout) {
        _session.lock();
      } else {
        _session.vault?.requestSync(); // check for remote changes on every open
        _touch();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SessionPhase>(sessionProvider.select((s) => s.phase), (
      prev,
      next,
    ) {
      if (next == SessionPhase.unlocked) {
        _touch();
      } else {
        _idle?.cancel();
        // Close details/edit/history screens so nothing sensitive stays visible.
        navigatorKey.currentState?.popUntil((r) => r.isFirst);
      }
    });
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _touch(),
      child: widget.child,
    );
  }
}
