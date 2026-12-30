import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/terminal/terminal_keyring.dart';
import '../../data/terminal/terminal_models.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/empty_state.dart';
import 'terminal_data.dart';
import 'terminal_key_sheets.dart';

/// `/terminal/keys`.
class TerminalKeysScreen extends ConsumerWidget {
  const TerminalKeysScreen({super.key});

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'Hapus semua key terminal?',
      text:
          'Pakai ini kalau HP tidak bisa membuka key lagi, misalnya setelah '
          'kunci layar diganti. Semua key terminal hilang dan setiap server '
          'perlu key baru. Key monitoring tidak berubah.',
      action: 'Hapus semua',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(terminalKeysProvider).reset();
    } on KeyVaultFailure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.error.message)));
    }
    if (context.mounted) refreshTerminalData(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Key terminal')),
      body: switch (ref.watch(terminalKeyListProvider)) {
        AsyncData(value: []) => Center(
          child: SingleChildScrollView(
            child: EmptyState(
              icon: Icons.key_outlined,
              title: 'Belum ada key terminal',
              message:
                  'Key ini dipakai untuk membuka terminal server, terpisah '
                  'dari key monitoring.',
              actionLabel: 'Tambah key',
              onAction: () => openAddTerminalKey(context),
            ),
          ),
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(AppSpace.s5),
          children: [
            for (final k in value) ...[
              _KeyCard(info: k),
              const SizedBox(height: AppSpace.s4),
            ],
            OutlinedButton.icon(
              onPressed: () => openAddTerminalKey(context),
              icon: const Icon(Icons.add),
              label: const Text('Tambah key'),
            ),
            const SizedBox(height: AppSpace.s2),
            TextButton(
              onPressed: () => _reset(context, ref),
              child: const Text('Key tidak bisa dibuka lagi?'),
            ),
          ],
        ),
        AsyncError() => Center(
          child: SingleChildScrollView(
            child: EmptyState(
              icon: Icons.error_outline,
              title: 'Daftar key belum bisa dimuat',
              message: 'Coba lagi sebentar.',
              actionLabel: 'Coba lagi',
              onAction: () => refreshTerminalData(ref),
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _KeyCard extends ConsumerWidget {
  const _KeyCard({required this.info});

  final SshKeyInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final muted = context.text.bodyMedium?.copyWith(color: c.muted);
    final users = serversUsingKey(ref, info.id).length;
    return Semantics(
      button: true,
      child: Material(
        color: c.sheet,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              showSheet<void>(context, (_) => TerminalKeySheet(info: info)),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s4),
            child: Row(
              children: [
                const Icon(Icons.key_outlined),
                const SizedBox(width: AppSpace.s4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(info.name, style: context.text.titleMedium),
                      Text(
                        '${info.typeLabel}, '
                        '${users == 0 ? 'belum dipakai' : 'dipakai $users server'}',
                        style: muted,
                      ),
                      Text(info.fingerprint, style: muted),
                    ],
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
