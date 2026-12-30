import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import 'terminal_sessions.dart';

/// Marks open terminals on the monitoring screens and leads back to them.
/// Takes no space without any.
class ActiveSessionsBar extends ConsumerWidget {
  const ActiveSessionsBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      terminalSessionsProvider.select((s) => s.tabs.length),
    );
    if (count == 0) return const SizedBox.shrink();
    final c = context.colors;
    return Semantics(
      button: true,
      child: Material(
        color: c.surface,
        child: InkWell(
          onTap: () => context.push('/terminal'),
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSize.touch),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s5,
              vertical: AppSpace.s2,
            ),
            child: Row(
              children: [
                const Icon(Icons.terminal),
                const SizedBox(width: AppSpace.s3),
                Expanded(
                  child: Text(
                    '$count sesi terminal terbuka',
                    style: context.text.titleMedium,
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
