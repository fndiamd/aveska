import 'package:go_router/go_router.dart';

import 'features/alerts/alerts_screen.dart';
import 'features/app_detail/app_detail_screen.dart';
import 'features/monitor/monitor_screen.dart';
import 'features/server_detail/server_detail_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/shell/home_shell.dart';
import 'features/terminal/terminal_keys_screen.dart';
import 'features/terminal/terminal_screen.dart';

GoRouter buildRouter({String initialLocation = '/monitor'}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => HomeShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/monitor',
              builder: (context, state) => const MonitorScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/alerts',
              builder: (context, state) => const AlertsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              builder: (context, state) => const SettingsScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/server/:id',
      builder: (context, state) =>
          ServerDetailScreen(id: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/app/:id',
      builder: (context, state) =>
          AppDetailScreen(id: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/terminal',
      builder: (context, state) => const TerminalScreen(),
    ),
    GoRoute(
      path: '/terminal/keys',
      builder: (context, state) => const TerminalKeysScreen(),
    ),
  ],
);
