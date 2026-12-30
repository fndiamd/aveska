import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../data/terminal/terminal_keyring.dart';
import '../../data/terminal/terminal_models.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import 'terminal_access_sheet.dart';
import 'terminal_data.dart';
import 'terminal_sessions.dart';

const tabLimitMessage =
    'Maksimal $maxTerminalTabs tab. Tutup satu untuk membuka yang lain.';

/// "Terminal" on the server detail: set up the sign-in, or open it.
class TerminalSection extends ConsumerStatefulWidget {
  const TerminalSection({super.key, required this.server});

  final ServerConfig server;

  @override
  ConsumerState<TerminalSection> createState() => _TerminalSectionState();
}

class _TerminalSectionState extends ConsumerState<TerminalSection> {
  bool _busy = false;

  void _edit() => showSheet<void>(
    context,
    (_) => TerminalAccessSheet(server: widget.server),
  );

  /// Goes to this server's open tab, or opens one.
  Future<void> _open() async {
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final sessions = ref.read(terminalSessionsProvider.notifier);
    final own = ref
        .read(terminalSessionsProvider)
        .tabs
        .where((t) => t.serverId == widget.server.id)
        .firstOrNull;
    if (own != null) {
      sessions.activate(own.id);
      router.push('/terminal');
      return;
    }
    setState(() => _busy = true);
    try {
      final opened = await sessions.open(
        serverId: widget.server.id,
        serverName: widget.server.name,
      );
      if (opened) {
        router.push('/terminal');
      } else {
        messenger.showSnackBar(const SnackBar(content: Text(tabLimitMessage)));
      }
    } on KeyVaultFailure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.error.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _menu(TerminalAccess access) => showAppSheet<void>(
    context,
    title: 'Akses terminal',
    builder: (sheet) {
      final c = sheet.colors;
      return Column(
        children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Ubah akses terminal'),
            subtitle: const Text('Host, user, key, dan identitas server'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(sheet).pop();
              _edit();
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_outline, color: c.down),
            title: Text(
              'Hapus akses terminal',
              style: TextStyle(color: c.down),
            ),
            subtitle: const Text('Pemantauan server tetap berjalan'),
            onTap: () {
              Navigator.of(sheet).pop();
              _remove(access);
            },
          ),
        ],
      );
    },
  );

  Future<void> _remove(TerminalAccess access) async {
    final ok = await confirmDialog(
      context,
      title: 'Hapus akses terminal?',
      text:
          'Key tetap tersimpan di HP. Public key di ~/.ssh/authorized_keys '
          'milik ${access.username} harus dihapus sendiri di server.',
      action: 'Hapus',
    );
    if (!ok || !mounted) return;
    await ref.read(terminalStoreProvider).deleteAccess(widget.server.id);
    if (mounted) refreshTerminalData(ref);
  }

  @override
  Widget build(BuildContext context) {
    final accesses = ref.watch(terminalAccessesProvider);
    if (accesses.hasError) {
      return ListTile(
        leading: const Icon(Icons.error_outline),
        title: const Text('Akses terminal tidak bisa dibaca'),
        subtitle: const Text('Ketuk untuk mencoba lagi'),
        onTap: () => refreshTerminalData(ref),
      );
    }
    if (!accesses.hasValue) {
      return const ListTile(
        leading: Icon(Icons.terminal),
        title: Text('Memuat…'),
      );
    }
    final access = accesses.value![widget.server.id];
    if (access == null) {
      return ListTile(
        leading: const Icon(Icons.terminal),
        title: const Text('Atur akses terminal'),
        subtitle: const Text('User dan key terpisah dari monitoring'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _edit,
      );
    }
    final key = ref
        .watch(terminalKeyListProvider)
        .value
        ?.where((k) => k.id == access.keyId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: const Icon(Icons.terminal),
          title: Text('${access.username}@${access.host}'),
          subtitle: Text(
            'Port ${access.port}, '
            '${key == null ? 'key belum dipilih' : 'key ${key.name}'}',
          ),
          trailing: IconButton(
            tooltip: 'Menu akses terminal',
            icon: const Icon(Icons.more_horiz),
            onPressed: () => _menu(access),
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        OutlinedButton.icon(
          onPressed: _busy ? null : _open,
          icon: const Icon(Icons.terminal),
          label: const Text('Buka terminal'),
        ),
      ],
    );
  }
}
