import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/terminal/terminal_models.dart';
import '../../theme/app_theme.dart';
import '../monitor/monitor_controller.dart';

/// Terminal keys, oldest first.
final terminalKeyListProvider = FutureProvider<List<SshKeyInfo>>(
  (ref) => ref.watch(terminalStoreProvider).keys(),
  retry: (_, _) => null,
);

/// Terminal sign-in by server id.
final terminalAccessesProvider = FutureProvider<Map<String, TerminalAccess>>((
  ref,
) async {
  final all = await ref.watch(terminalStoreProvider).accesses();
  return {for (final a in all) a.serverId: a};
}, retry: (_, _) => null);

/// Reads keys and sign-ins again after a change.
void refreshTerminalData(WidgetRef ref) {
  ref.invalidate(terminalKeyListProvider);
  ref.invalidate(terminalAccessesProvider);
}

/// Names of the servers that sign in with key [keyId].
List<String> serversUsingKey(WidgetRef ref, String keyId) {
  final accesses = ref.watch(terminalAccessesProvider).value ?? const {};
  final servers = ref.watch(monitorProvider).value?.config.servers ?? const [];
  return [
    for (final s in servers)
      if (accesses[s.id]?.keyId == keyId) s.name,
  ];
}

/// Settings row text.
String terminalKeysSummary(AsyncValue<List<SshKeyInfo>> keys) => switch (keys) {
  AsyncData(value: []) => 'Belum ada',
  AsyncData(:final value) => '${value.length} key tersimpan',
  AsyncError() => 'Tidak bisa dibaca',
  _ => 'Memuat…',
};

/// Yes or no before something that is hard to take back.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// An error line that screen readers announce.
class ErrorLine extends StatelessWidget {
  const ErrorLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      style: context.text.bodyLarge?.copyWith(color: context.colors.down),
    ),
  );
}
