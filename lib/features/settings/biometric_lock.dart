import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../terminal/terminal_sessions.dart';
import 'device_settings.dart';

enum AuthResult {
  ok,

  /// Cancelled, wrong finger, or locked out for a while.
  failed,

  /// The phone has no screen lock or biometrics to check with.
  unavailable,
}

/// Fingerprint, face, or the phone's PIN, pattern, or password.
abstract interface class Authenticator {
  Future<AuthResult> authenticate(String reason);
}

class LocalAuthenticator implements Authenticator {
  const LocalAuthenticator();

  @override
  Future<AuthResult> authenticate(String reason) async {
    final auth = LocalAuthentication();
    try {
      if (!await auth.isDeviceSupported()) return AuthResult.unavailable;
      final ok = await auth.authenticate(
        localizedReason: reason,
        // The screen lock works too, so a wet finger never locks anyone out.
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return ok ? AuthResult.ok : AuthResult.failed;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricHardware => AuthResult.unavailable,
        _ => AuthResult.failed,
      };
    }
  }
}

/// Null on sample data, where the lock is never shown.
final authenticatorProvider = Provider<Authenticator?>((ref) => null);

const _unlockReason = 'Buka Aveska';

/// Covers the app until the user unlocks it, when the biometric lock is on:
/// at launch and after the app was in the background for [grace] or longer.
/// A short trip away, such as sharing a command, does not lock.
class AppLock extends ConsumerStatefulWidget {
  const AppLock({
    super.key,
    required this.child,
    this.grace = const Duration(seconds: 30),
  });

  final Widget child;
  final Duration grace;

  @override
  ConsumerState<AppLock> createState() => _AppLockState();
}

class _AppLockState extends ConsumerState<AppLock> {
  late final AppLifecycleListener _listener;
  late bool _locked = _enabled;
  DateTime? _hiddenAt;

  bool get _enabled =>
      ref.read(authenticatorProvider) != null &&
      ref.read(deviceSettingsProvider).biometric;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onHide: _hide, onShow: _show);
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  void _hide() => _hiddenAt ??= ref.read(clockProvider).now();

  void _show() {
    final at = _hiddenAt;
    _hiddenAt = null;
    if (at == null || !_enabled || _locked) return;
    if (ref.read(clockProvider).now().difference(at) >= widget.grace) {
      setState(() => _locked = true);
      ref.read(terminalSessionsProvider.notifier).lock();
    }
  }

  void _unlocked() => setState(() => _locked = false);

  @override
  Widget build(BuildContext context) {
    // Turning the lock off in settings never leaves the cover up.
    ref.listen(deviceSettingsProvider.select((s) => s.biometric), (_, on) {
      if (!on && _locked) _unlocked();
    });
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        ExcludeSemantics(
          excluding: _locked,
          child: TickerMode(enabled: !_locked, child: widget.child),
        ),
        if (_locked) Positioned.fill(child: LockScreen(onUnlocked: _unlocked)),
      ],
    );
  }
}

/// Full-screen cover that asks for the unlock as soon as it shows.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    final auth = ref.read(authenticatorProvider);
    if (auth == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await auth.authenticate(_unlockReason);
    if (!mounted) return;
    switch (result) {
      case AuthResult.ok:
        widget.onUnlocked();
      case AuthResult.unavailable:
        // The screen lock was removed: nothing can check the user any more,
        // and keeping the cover up would only lock the owner out.
        ref
            .read(deviceSettingsProvider.notifier)
            .update((s) => s.copyWith(biometric: false));
        widget.onUnlocked();
      case AuthResult.failed:
        setState(() {
          _busy = false;
          _error = 'Belum terbuka. Coba lagi.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.s5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: AppSize.touch + AppSpace.s5,
                  height: AppSize.touch + AppSpace.s5,
                  decoration: BoxDecoration(
                    color: c.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.lock_outline,
                    size: AppSpace.s6,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: AppSpace.s5),
                Text(
                  'Aveska terkunci',
                  style: context.text.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpace.s2),
                Text(
                  'Pakai sidik jari, wajah, atau kunci layar HP.',
                  style: context.text.bodyLarge?.copyWith(color: c.muted),
                  textAlign: TextAlign.center,
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpace.s4),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: context.text.bodyLarge?.copyWith(color: c.down),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpace.s5),
                FilledButton.icon(
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Buka'),
                  onPressed: _busy ? null : _unlock,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Turns the lock on after one successful unlock, so nobody enables a lock
/// they cannot open. Returns a message for the user, or null on success.
Future<String?> enableBiometricLock(WidgetRef ref) async {
  final auth = ref.read(authenticatorProvider);
  if (auth != null) {
    final result = await auth.authenticate('Aktifkan kunci Aveska');
    switch (result) {
      case AuthResult.unavailable:
        return 'Aktifkan kunci layar HP dulu, lalu coba lagi.';
      case AuthResult.failed:
        return 'Kunci belum aktif. Coba lagi.';
      case AuthResult.ok:
        break;
    }
  }
  ref
      .read(deviceSettingsProvider.notifier)
      .update((s) => s.copyWith(biometric: true));
  return null;
}
