import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'data/push/push_service.dart';
import 'data/real_wiring.dart';
import 'features/settings/biometric_lock.dart';
import 'features/shell/connection_lifecycle.dart';
import 'features/shell/push_handler.dart';
import 'features/terminal/terminal_lifecycle.dart';
import 'router.dart';
import 'theme/app_theme.dart';

/// `flutter run --dart-define=AVESKA_SAMPLE=true` runs on sample data.
const _sample = bool.fromEnvironment('AVESKA_SAMPLE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final overrides = _sample
      ? const <Override>[]
      : [
          ...await realOverrides(),
          pushServiceProvider.overrideWithValue(
            await FirebasePushService.start(firebaseOptions()),
          ),
        ];
  runApp(ProviderScope(overrides: overrides, child: const AveskaApp()));
}

class AveskaApp extends StatefulWidget {
  const AveskaApp({super.key, this.initialLocation = '/monitor'});

  final String initialLocation;

  @override
  State<AveskaApp> createState() => _AveskaAppState();
}

class _AveskaAppState extends State<AveskaApp> {
  late final GoRouter _router = buildRouter(
    initialLocation: widget.initialLocation,
  );
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Aveska',
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      routerConfig: _router,
      scaffoldMessengerKey: _messenger,
      builder: (context, child) => AppLock(
        child: PushHandler(
          router: _router,
          messenger: _messenger,
          child: ConnectionLifecycle(
            child: TerminalLifecycle(child: child ?? const SizedBox.shrink()),
          ),
        ),
      ),
    );
  }
}
