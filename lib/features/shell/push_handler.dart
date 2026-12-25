import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/push_target.dart';
import '../../data/providers.dart';
import '../../data/push/push_service.dart';
import '../../data/watcher/watcher_client.dart';
import '../alerts/alerts_screen.dart';
import '../monitor/monitor_controller.dart';
import '../settings/device_settings.dart';

/// Push on this phone; [NoPushService] unless main.dart started Firebase.
final pushServiceProvider = Provider<PushService>(
  (ref) => const NoPushService(),
);

/// Turns push on: permission, FCM registration, and the id to the watcher.
/// Returns what to tell the user when it cannot be done.
Future<String?> enablePush(WidgetRef ref) async {
  final push = ref.read(pushServiceProvider);
  if (!push.available) {
    return 'Push belum diatur di APK ini. Bangun APK dengan '
        'firebase.local.json, lihat docs/09-panduan-firebase.md.';
  }
  if (await ref.read(watcherLinkProvider.future) == null) {
    return 'Pasang watcher dulu; push dikirim oleh watcher.';
  }
  if (await push.requestPermission() == PushPermission.denied) {
    return 'Izin notifikasi ditolak. Nyalakan di Setelan Android, '
        'Aplikasi, Aveska, Notifikasi.';
  }
  final settings = ref.read(deviceSettingsProvider.notifier);
  settings.update((s) => s.copyWith(push: true));
  await push.register();
  final id = ref.read(deviceSettingsProvider).pushId;
  if (id != null) {
    try {
      await ref.read(watcherRepoProvider).setPushToken(id);
    } on WatcherFailure catch (f) {
      return 'Push menyala, tetapi watcher belum menerima HP ini: ${f.text}';
    }
  }
  return null;
}

/// Turns push off here and at the watcher.
Future<void> disablePush(WidgetRef ref) async {
  ref
      .read(deviceSettingsProvider.notifier)
      .update((s) => s.copyWith(push: false));
  try {
    await ref.read(watcherRepoProvider).setPushToken(null);
  } on WatcherFailure {
    // The watcher drops the id on its own once FCM reports it unregistered.
  }
  final push = ref.read(pushServiceProvider);
  if (push.available) await push.unregister();
}

/// Keeps the push id at the watcher up to date and opens the screen a
/// tapped notification is about. The app lock covers the screen until it
/// is unlocked, so the detail shows only after biometrics.
class PushHandler extends ConsumerStatefulWidget {
  const PushHandler({
    super.key,
    required this.router,
    required this.messenger,
    required this.child,
  });

  final GoRouter router;
  final GlobalKey<ScaffoldMessengerState> messenger;
  final Widget child;

  @override
  ConsumerState<PushHandler> createState() => _PushHandlerState();
}

class _PushHandlerState extends ConsumerState<PushHandler> {
  final _subs = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    final push = ref.read(pushServiceProvider);
    if (!push.available) return;
    _subs.add(push.registrations.listen(_registered));
    _subs.add(push.taps.listen(_open));
    _subs.add(push.foreground.listen(_arrived));
    push.initialTap().then((t) {
      if (t != null && mounted) _open(t);
    });
    // The id can change after a reinstall or data wipe; registering again
    // reports the current one.
    if (ref.read(deviceSettingsProvider).push) push.register().ignore();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _registered(String id) async {
    ref
        .read(deviceSettingsProvider.notifier)
        .update((s) => s.copyWith(pushId: id));
    if (!ref.read(deviceSettingsProvider).push) return;
    try {
      await ref.read(watcherRepoProvider).setPushToken(id);
    } on WatcherFailure {
      // Sent again at the next registration or when push is switched on.
    }
  }

  void _open(PushTarget t) {
    _refresh();
    widget.router.push(t.route);
  }

  void _arrived((String, PushTarget) m) {
    final (title, target) = m;
    _refresh();
    widget.messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(title),
        action: SnackBarAction(label: 'Buka', onPressed: () => _open(target)),
      ),
    );
  }

  void _refresh() {
    ref.invalidate(alertsProvider);
    ref.read(monitorProvider.notifier).refresh(manual: false);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
