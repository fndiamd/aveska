import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../data/ssh/host_keys.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../manage/forms.dart';
import '../manage/server_sheet.dart';
import '../monitor/monitor_controller.dart';

/// Shown while a server's host key differs from the pinned one. Every
/// query stays blocked; the user reviews both fingerprints in a separate
/// sheet and has to confirm they checked the new one on the server.
class HostKeyPanel extends StatelessWidget {
  const HostKeyPanel({super.key, required this.server, required this.change});

  final ServerConfig server;

  /// Null when only the failure is known, without the keys.
  final HostKeyChange? change;

  @override
  Widget build(BuildContext context) {
    final ch = change;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ch != null && ch.pinned == null)
          const NoticeBanner(
            icon: Icons.gpp_maybe_outlined,
            text:
                'HP ini belum mengenal identitas server ini, misalnya karena '
                'konfigurasi dipulihkan dari watcher. Cocokkan sidik jari '
                'dengan ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub di '
                'server sebelum menyetujuinya.',
          )
        else
          const NoticeBanner(
            icon: Icons.gpp_bad_outlined,
            text:
                'Semua query ke server ini dihentikan. Bisa jadi server '
                'dipasang ulang, atau ada pihak lain di tengah koneksi.',
          ),
        if (ch != null) ...[
          const SizedBox(height: AppSpace.s4),
          HostKeyCompare(change: ch),
          const SizedBox(height: AppSpace.s4),
          OutlinedButton(
            onPressed: () => showSheet<void>(
              context,
              (_) => HostKeyReviewSheet(server: server, change: ch),
            ),
            child: const Text('Tinjau identitas baru'),
          ),
        ],
      ],
    );
  }
}

/// The pinned and the presented host key, one above the other.
class HostKeyCompare extends StatelessWidget {
  const HostKeyCompare({super.key, required this.change});

  final HostKeyChange change;

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    final old = change.pinned;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Tersimpan di HP', style: muted),
        const SizedBox(height: AppSpace.s2),
        CodeBlock(
          text: old == null
              ? 'Belum ada sidik jari tersimpan'
              : '${old.type}\n${old.fingerprint}',
        ),
        const SizedBox(height: AppSpace.s4),
        Text('Ditunjukkan server sekarang', style: muted),
        const SizedBox(height: AppSpace.s2),
        CodeBlock(
          text: '${change.presented.type}\n${change.presented.fingerprint}',
        ),
      ],
    );
  }
}

class HostKeyReviewSheet extends ConsumerStatefulWidget {
  const HostKeyReviewSheet({
    super.key,
    required this.server,
    required this.change,
  });

  final ServerConfig server;
  final HostKeyChange change;

  @override
  ConsumerState<HostKeyReviewSheet> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<HostKeyReviewSheet> {
  bool _checked = false;

  Future<void> _trust() async {
    await ref
        .read(serverRepoProvider)
        .trustHost(widget.server, widget.change.presented);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      const SnackBar(content: Text('Identitas baru disimpan')),
    );
    await ref.read(monitorProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final presented = widget.change.presented;
    return AppSheet(
      title: 'Identitas server',
      footer: SheetFooter(
        actionLabel: 'Percayai identitas baru',
        dark: false,
        onAction: _checked ? _trust : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetQuestion(
            title: 'Cocokkan di server ${widget.server.name}',
            text:
                'Masuk ke server lewat jalur lain, misalnya konsol provider '
                'VPS, lalu jalankan perintah ini.',
          ),
          CodeBlock(text: 'ssh-keygen -lf ${hostKeyFile(presented.type)}'),
          const SizedBox(height: AppSpace.s4),
          HostKeyCompare(change: widget.change),
          const SizedBox(height: AppSpace.s4),
          CheckboxListTile(
            value: _checked,
            onChanged: (v) => setState(() => _checked = v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Sidik jari di server sama dengan yang ditunjukkan sekarang',
            ),
          ),
        ],
      ),
    );
  }
}
