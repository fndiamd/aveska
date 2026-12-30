import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import 'terminal_sessions.dart';

/// Locks the terminal after the app was in the background for [grace], and
/// checks on return which connections survived.
class TerminalLifecycle extends ConsumerStatefulWidget {
  const TerminalLifecycle({
    super.key,
    required this.child,
    this.grace = const Duration(seconds: 60),
  });

  final Widget child;
  final Duration grace;

  @override
  ConsumerState<TerminalLifecycle> createState() => _TerminalLifecycleState();
}

class _TerminalLifecycleState extends ConsumerState<TerminalLifecycle> {
  late final AppLifecycleListener _listener;
  DateTime? _hiddenAt;
  Timer? _timer;

  TerminalSessions get _sessions => ref.read(terminalSessionsProvider.notifier);

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onHide: _hide, onShow: _show);
  }

  @override
  void dispose() {
    _listener.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _hide() {
    if (ref.read(terminalSessionsProvider).tabs.isEmpty) return;
    _hiddenAt = ref.read(clockProvider).now();
    _timer?.cancel();
    // The system may pause timers in the background, so [_show] checks the
    // time as well.
    _timer = Timer(widget.grace, () => _sessions.lock());
  }

  void _show() {
    _timer?.cancel();
    final at = _hiddenAt;
    _hiddenAt = null;
    if (at == null) return;
    if (ref.read(clockProvider).now().difference(at) >= widget.grace) {
      _sessions.lock();
    }
    _sessions.checkConnections();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
