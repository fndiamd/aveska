import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../data/watcher/watcher_client.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';

/// The command that points a collector at the watcher. The token goes in
/// through stdin so it does not land in the shell history.
String watcherAddCommand(String url, String token) =>
    "echo '$token' | sudo aveska watcher add $url --token-stdin";

/// Makes a new VPS token and shows it once. The token is never stored on
/// the phone; asking again replaces it.
class ServerTokenSheet extends ConsumerStatefulWidget {
  const ServerTokenSheet({super.key, required this.server});

  final ServerConfig server;

  @override
  ConsumerState<ServerTokenSheet> createState() => _ServerTokenSheetState();
}

class _ServerTokenSheetState extends ConsumerState<ServerTokenSheet> {
  String? _command;
  String? _error;
  bool _busy = false;

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = await ref.read(watcherLinkProvider.future);
      final t = await ref
          .read(watcherRepoProvider)
          .serverToken(widget.server.id);
      if (!mounted || link == null) return;
      setState(() => _command = watcherAddCommand(link.url, t.token));
    } on WatcherFailure catch (f) {
      if (mounted) {
        setState(
          () => _error = f.kind == WatcherFailureKind.notFound
              ? 'Watcher belum mengenal VPS ini. Tunggu konfigurasi '
                    'tersinkron, lalu coba lagi.'
              : f.text,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    final cmd = _command;
    return AppSheet(
      title: 'Hubungkan ke watcher',
      footer: cmd != null
          ? SheetFooter(
              actionLabel: 'Selesai',
              onAction: () => Navigator.of(context).pop(),
            )
          : SheetFooter(
              actionLabel: _busy ? 'Membuat…' : 'Buat token',
              onAction: _busy ? null : _make,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetQuestion(
            title: cmd == null
                ? 'Kirim kabar ${widget.server.name} ke watcher'
                : 'Jalankan di ${widget.server.name}',
            text: cmd == null
                ? 'Watcher memberi token khusus untuk VPS ini. Token lama, '
                      'kalau ada, langsung tidak berlaku.'
                : 'Token hanya ditampilkan sekali. Collector mulai mengirim '
                      'heartbeat dalam 1 menit.',
          ),
          if (cmd != null) ...[
            CodeBlock(
              text: cmd,
              onShare: () => SharePlus.instance.share(ShareParams(text: cmd)),
            ),
            const SizedBox(height: AppSpace.s3),
            Text(
              'Awali dengan spasi kalau shell menyimpan riwayat perintah. '
              'Cek dengan sudo aveska doctor.',
              style: muted,
            ),
          ],
          if (_error != null)
            Text(
              _error!,
              style: context.text.bodyMedium?.copyWith(
                color: context.colors.down,
              ),
            ),
        ],
      ),
    );
  }
}
