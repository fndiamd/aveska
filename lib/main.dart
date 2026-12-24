import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'router.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const ProviderScope(child: AveskaApp()));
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
    );
  }
}
