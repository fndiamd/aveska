import 'package:material_ui/material_ui.dart';

import '../../data/format.dart';
import '../../data/models/health.dart';
import '../../data/models/snapshot.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/status_label.dart';

/// Older lists mean the server no longer looks for updates by itself.
const listsOld = Duration(days: 7);

/// Shown for the user to run; the app never changes the server.
const upgradeCommand = 'sudo apt update && sudo apt upgrade';

/// One line for the number of updates.
String updatesSummary(Packages p) {
  if (p.listsUpdatedAt == null && p.upgradable == 0) {
    return 'Jumlah update belum diketahui';
  }
  if (p.security > 0) {
    return '${formatCount(p.security)} update keamanan, '
        '${formatCount(p.upgradable)} total';
  }
  return p.upgradable > 0
      ? '${formatCount(p.upgradable)} update, tidak ada update keamanan'
      : 'Semua paket sudah terbaru';
}

/// Advice when the package lists are missing or old, else null.
String? listsWarning(Packages p, DateTime now) {
  final at = p.listsUpdatedAt;
  if (at == null) return 'Daftar paket belum pernah diambil';
  return now.difference(at) > listsOld
      ? 'Daftar paket belum diperbarui sejak ${formatDate(at)}'
      : null;
}

/// Pending updates and the reboot sign on the server detail screen.
class PackagesSection extends StatelessWidget {
  const PackagesSection({super.key, required this.snapshot, required this.now});

  final Snapshot? snapshot;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final p = s?.packages;
    if (s == null) return _note(context, 'Tampil saat server terjangkau.');
    if (!s.reportsPackages) {
      return _note(context, 'Perbarui collector untuk melihat update paket.');
    }
    if (p == null) {
      return _note(
        context,
        'Belum ada data. Cek pertama berjalan 2 menit setelah collector '
        'menyala, dan hanya di Ubuntu atau Debian.',
      );
    }
    final warning = listsWarning(p, now);
    return Column(
      children: [
        MergeSemantics(
          child: ListTile(
            leading: const Icon(Icons.system_update_alt),
            title: Text(updatesSummary(p)),
            subtitle: Text('Dicek ${formatAgo(p.checkedAt, now)}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showAppSheet<void>(
              context,
              title: 'Pembaruan sistem',
              builder: (_) => PackagesDetail(packages: p),
            ),
          ),
        ),
        if (p.rebootRequired)
          const ListTile(
            title: Align(
              alignment: AlignmentDirectional.centerStart,
              child: StatusLabel(Health.warn, label: 'Perlu reboot'),
            ),
            subtitle: Text(
              'Update yang sudah terpasang baru berlaku setelah reboot.',
            ),
          ),
        if (warning != null)
          ListTile(
            leading: const Icon(Icons.update_disabled),
            title: Text(warning),
            subtitle: const Text(
              'Cek apt-daily.timer di server: '
              'systemctl status apt-daily.timer',
            ),
          ),
      ],
    );
  }

  Widget _note(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
    child: Text(
      text,
      style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
    ),
  );
}

/// Package names and the command to install them.
class PackagesDetail extends StatelessWidget {
  const PackagesDetail({super.key, required this.packages});

  final Packages packages;

  @override
  Widget build(BuildContext context) {
    final p = packages;
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    Widget heading(String text) => Semantics(
      header: true,
      child: Text(text, style: context.text.titleMedium),
    );
    List<Widget> names(List<String> list, {int? total}) => [
      const SizedBox(height: AppSpace.s2),
      for (final n in list)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.s1),
          child: Text(
            n,
            style: context.text.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        ),
      if (total != null && total > list.length)
        Text('dan ${formatCount(total - list.length)} lainnya', style: muted),
      const SizedBox(height: AppSpace.s5),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Update keamanan'),
        if (p.securityNames.isEmpty) ...[
          const SizedBox(height: AppSpace.s2),
          Text('Tidak ada yang menunggu.', style: muted),
          const SizedBox(height: AppSpace.s5),
        ] else
          ...names(p.securityNames, total: p.security),
        if (p.rebootRequired) ...[
          heading('Meminta reboot'),
          if (p.rebootPackages.isEmpty) ...[
            const SizedBox(height: AppSpace.s2),
            Text('Server tidak menyebut nama paketnya.', style: muted),
            const SizedBox(height: AppSpace.s5),
          ] else
            ...names(p.rebootPackages),
        ],
        heading('Pasang update'),
        const SizedBox(height: AppSpace.s2),
        Text(
          'Jalankan sendiri di server. Aplikasi ini hanya melaporkan.',
          style: muted,
        ),
        const SizedBox(height: AppSpace.s3),
        const CodeBlock(text: upgradeCommand),
      ],
    );
  }
}
