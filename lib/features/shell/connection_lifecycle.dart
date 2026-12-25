import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../monitor/monitor_controller.dart';
import '../settings/device_settings.dart';

/// Keeps SSH tied to the app being on screen: polls `snapshot` every
/// [DeviceSettings.pollSeconds] while in the foreground, closes every
/// connection when the app goes to the background, and reads again as soon
/// as it comes back. Does nothing on sample data.
class ConnectionLifecycle extends ConsumerStatefulWidget {
  const ConnectionLifecycle({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ConnectionLifecycle> createState() =>
      _ConnectionLifecycleState();
}

class _ConnectionLifecycleState extends ConsumerState<ConnectionLifecycle> {
  late final AppLifecycleListener _listener;
  Timer? _timer;
  bool _polling = false;

  bool get _live => ref.read(connectionControlProvider) != null;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onShow: _foreground, onHide: _background);
    if (_live) _start();
  }

  @override
  void dispose() {
    _listener.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    final seconds = ref.read(deviceSettingsProvider).pollSeconds;
    _timer = Timer.periodic(Duration(seconds: seconds), (_) => _poll());
  }

  Future<void> _poll() async {
    // A slow server can take up to the SSH timeout; skip a tick rather
    // than pile up reads.
    if (_polling) return;
    _polling = true;
    try {
      await ref.read(monitorProvider.notifier).refresh(manual: false);
    } finally {
      _polling = false;
    }
  }

  void _foreground() {
    if (!_live) return;
    _start();
    _poll();
    // Changes from another phone, or edits made while offline.
    ref.read(monitorProvider.notifier).syncWatcher();
  }

  void _background() {
    _timer?.cancel();
    _timer = null;
    ref.read(connectionControlProvider)?.closeAll();
  }

  @override
  Widget build(BuildContext context) {
    // A new poll interval from settings takes effect right away.
    ref.listen(deviceSettingsProvider.select((s) => s.pollSeconds), (_, _) {
      if (_timer != null) _start();
    });
    return widget.child;
  }
}
