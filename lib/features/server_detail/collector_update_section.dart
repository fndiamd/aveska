import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/collector_update.dart';
import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../data/terminal/terminal_keyring.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../terminal/terminal_data.dart';
import '../terminal/terminal_section.dart';
import '../terminal/terminal_sessions.dart';

/// The newest released collector. Read again each time a detail screen
/// opens; the source itself asks GitHub at most once a day.
final latestCollectorProvider = FutureProvider.autoDispose<CollectorRelease?>(
  (ref) => ref.read(releaseSourceProvider).latest(),
);

/// Says that a newer collector exists. Shows nothing otherwise.
class CollectorUpdateSection extends ConsumerWidget {
  const CollectorUpdateSection({
    super.key,
    required this.server,
    required this.installed,
  });

  final ServerConfig server;

  /// The version the server reported.
  final String installed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final release = collectorUpdate(
      installed,
      ref.watch(latestCollectorProvider).value,
    );
    if (release == null) return const SizedBox.shrink();
    return DetailSection(
      title: 'Collector',
      child: ListTile(
        leading: const Icon(Icons.upgrade),
        title: Text('Collector $release tersedia'),
        subtitle: Text('Terpasang $installed'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showSheet<void>(
          context,
          (_) => CollectorUpdateSheet(
            server: server,
            installed: installed,
            release: release,
          ),
        ),
      ),
    );
  }
}

/// What will run, before the terminal opens. The app only types the command;
/// the user starts it with Enter.
class CollectorUpdateSheet extends ConsumerStatefulWidget {
  const CollectorUpdateSheet({
    super.key,
    required this.server,
    required this.installed,
    required this.release,
  });

  final ServerConfig server;
  final String installed;
  final CollectorRelease release;

  @override
  ConsumerState<CollectorUpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<CollectorUpdateSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    final router = GoRouter.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      // Always a new tab: an open one may be running something else.
      final opened = await ref
          .read(terminalSessionsProvider.notifier)
          .open(
            serverId: widget.server.id,
            serverName: widget.server.name,
            prefill: collectorUpdateCommand(widget.release),
          );
      if (opened) {
        if (mounted) navigator.pop();
        router.push('/terminal');
        return;
      }
      error = tabLimitMessage;
    } on KeyVaultFailure catch (f) {
      error = f.error.message;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final muted = context.text.bodyMedium?.copyWith(color: c.muted);
    final access = ref.watch(terminalAccessesProvider).value?[widget.server.id];
    final ready = access?.keyId != null;
    return AppSheet(
      title: 'Perbarui collector',
      footer: ready
          ? SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _open,
                icon: const Icon(Icons.terminal),
                label: const Text('Buka di terminal'),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.server.name, style: context.text.titleMedium),
          const SizedBox(height: AppSpace.s1),
          Text(
            '${widget.installed} menjadi ${widget.release}',
            style: context.text.bodyLarge,
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            ready
                ? 'Perintah ini diketikkan di terminal sebagai '
                      '${access!.username}, tetapi belum dijalankan. Periksa, '
                      'tekan Enter, lalu isi password sudo.'
                : 'Jalankan perintah ini di server. Supaya bisa langsung dari '
                      'HP, atur dulu akses terminal di detail VPS.',
            style: muted,
          ),
          const SizedBox(height: AppSpace.s2),
          Text(
            'Key, pengaturan, dan riwayat tetap ada. Collector tidak bisa '
            'dikembalikan ke versi lama.',
            style: muted,
          ),
          if (_error case final e?) ...[
            const SizedBox(height: AppSpace.s3),
            Semantics(
              liveRegion: true,
              child: Text(
                e,
                style: context.text.bodyMedium?.copyWith(color: c.down),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.s4),
          CodeBlock(text: collectorUpdateCommand(widget.release)),
        ],
      ),
    );
  }
}
