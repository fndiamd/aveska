import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../alerts/alerts_screen.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';
import 'device_key.dart';
import 'device_settings.dart';

const _limitMin = 50.0;
const _limitMax = 95.0;
const _limitStep = 5.0;
const pollChoices = [
  (10, 'Paling cepat, untuk memantau masalah'),
  (30, 'Seimbang'),
  (60, 'Paling hemat baterai'),
];

/// "22:00" → "22.00".
String _time(String hhmm) => hhmm.replaceAll(':', '.');

String quietSummary(QuietHours q) => q.enabled
    ? '${_time(q.from)}–${_time(q.to)}, ${q.workspaceIds.length} workspace'
    : 'Mati';

/// `/settings`.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceSettingsProvider);
    final notifier = ref.read(deviceSettingsProvider.notifier);
    final config = ref.watch(monitorProvider).value?.config;
    final c = context.colors;

    Widget heading(String t) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s5, bottom: AppSpace.s1),
      child: Semantics(
        header: true,
        child: Text(t, style: context.text.titleMedium),
      ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s5,
            AppSpace.s6,
            AppSpace.s5,
            AppSpace.s6,
          ),
          children: [
            Semantics(
              header: true,
              child: Text('Setelan', style: context.text.titleLarge),
            ),
            const SizedBox(height: AppSpace.s4),
            Material(
              color: c.sheet,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                side: BorderSide(color: c.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openWatcher(context),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.s4),
                  child: Row(
                    children: [
                      HealthAvatar(
                        health: device.hasWatcher ? Health.ok : Health.warn,
                        icon: Icons.visibility_outlined,
                      ),
                      const SizedBox(width: AppSpace.s4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              device.hasWatcher
                                  ? 'Watcher terpasang'
                                  : 'Pasang watcher',
                              style: context.text.titleMedium,
                            ),
                            Text(
                              device.hasWatcher
                                  ? 'Alert tetap masuk saat VPS mati atau '
                                        'aplikasi ditutup.'
                                  : 'Tanpa watcher, alert hanya muncul saat '
                                        'aplikasi dibuka.',
                              style: context.text.bodyMedium?.copyWith(
                                color: c.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            heading('Alert'),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Batas resource'),
              subtitle: Text(
                config == null
                    ? 'Memuat…'
                    : 'Disk ${config.limits.disk.round()}%, '
                          'RAM ${config.limits.ram.round()}%',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: config == null ? null : () => _openLimits(context),
            ),
            ListTile(
              leading: const Icon(Icons.bedtime_outlined),
              title: const Text('Jam tenang'),
              subtitle: Text(
                config == null ? 'Memuat…' : quietSummary(config.quiet),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: config == null ? null : () => _openQuiet(context),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.notifications_none),
              title: const Text('Notifikasi HP'),
              subtitle: const Text('Lewat FCM, izin diminta saat dinyalakan'),
              value: device.push,
              onChanged: (v) => notifier.update((s) => s.copyWith(push: v)),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.send_outlined),
              title: const Text('Telegram'),
              subtitle: const Text('Saluran cadangan dari watcher'),
              value: device.telegram,
              onChanged: (v) => notifier.update((s) => s.copyWith(telegram: v)),
            ),
            heading('Akses'),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('SSH key HP ini'),
              subtitle: Text(
                ref.watch(keyStoreProvider) != null &&
                        ref.watch(deviceKeyProvider).value == null
                    ? 'Belum ada, impor dari PC'
                    : device.keyOrigin == KeyOrigin.imported
                    ? 'Diimpor dari PC'
                    : 'Dibuat di HP ini',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openKey(context, ref),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Kunci biometrik'),
              subtitle: const Text('Diminta saat membuka aplikasi'),
              value: device.biometric,
              onChanged: (v) =>
                  notifier.update((s) => s.copyWith(biometric: v)),
            ),
            heading('Data'),
            ListTile(
              leading: const Icon(Icons.schedule),
              title: const Text('Pembaruan otomatis'),
              subtitle: Text('Tiap ${device.pollSeconds} detik'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openPoll(context),
            ),
          ],
        ),
      ),
    );
  }

  void _openWatcher(BuildContext context) =>
      showSheet<void>(context, (_) => const _WatcherSheet());

  void _openLimits(BuildContext context) =>
      showSheet<void>(context, (_) => const _LimitsSheet());

  void _openQuiet(BuildContext context) =>
      showSheet<void>(context, (_) => const _QuietSheet());

  void _openKey(BuildContext context, WidgetRef ref) => showSheet<void>(
    context,
    (_) => ref.read(keyStoreProvider) == null
        ? const _KeySheet()
        : const StoredKeySheet(),
  );

  void _openPoll(BuildContext context) =>
      showSheet<void>(context, (_) => const _PollSheet());
}

class _WatcherSheet extends ConsumerStatefulWidget {
  const _WatcherSheet();

  @override
  ConsumerState<_WatcherSheet> createState() => _WatcherSheetState();
}

class _WatcherSheetState extends ConsumerState<_WatcherSheet> {
  final _form = GlobalKey<FormState>();
  late final _url = TextEditingController(
    text: ref.read(deviceSettingsProvider).watcherUrl,
  );

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Watcher',
      footer: SheetFooter(
        actionLabel: 'Simpan',
        onAction: () {
          if (!_form.currentState!.validate()) return;
          final v = _url.text.trim();
          ref
              .read(deviceSettingsProvider.notifier)
              .update((s) => s.copyWith(watcherUrl: v));
          Navigator.of(context).pop();
        },
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Alamat watcher kamu',
              text:
                  'Watcher berjalan di VPS lain dan mengirim alert saat server '
                  'mati. Tiap orang memakai miliknya sendiri. Kosongkan untuk '
                  'memakai aplikasi tanpa watcher.',
            ),
            LabeledField(
              label: 'Alamat',
              hint: 'https://watcher.example.com',
              controller: _url,
              keyboardType: TextInputType.url,
              validator: (v) => (v ?? '').trim().isEmpty
                  ? null
                  : validHttpUrl(
                      v,
                      'Alamat harus diawali http:// atau https://.',
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LimitsSheet extends ConsumerWidget {
  const _LimitsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final limits = ref.watch(monitorProvider).value?.config.limits;
    Future<void> save(Limits l) async {
      await ref.read(workspaceRepoProvider).saveRules(limits: l);
      ref.invalidate(monitorProvider);
    }

    return AppSheet(
      title: 'Batas resource',
      footer: SheetFooter(
        actionLabel: 'Selesai',
        onAction: () => Navigator.of(context).pop(),
      ),
      child: limits == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                LimitStepper(
                  label: 'Disk',
                  value: limits.disk,
                  onChanged: (v) => save(limits.copyWith(disk: v)),
                ),
                LimitStepper(
                  label: 'RAM',
                  value: limits.ram,
                  onChanged: (v) => save(limits.copyWith(ram: v)),
                ),
              ],
            ),
    );
  }
}

/// Percent threshold with minus and plus buttons, 50–95 in steps of 5.
class LimitStepper extends StatelessWidget {
  const LimitStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = IconButton.styleFrom(
      side: BorderSide(color: c.muted),
      minimumSize: const Size.square(AppSize.touch),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: context.text.bodyLarge),
                Text(
                  'Beri tahu saat ${value.round()}% atau lebih',
                  style: context.text.bodyMedium?.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: value <= _limitMin
                ? null
                : () => onChanged(value - _limitStep),
            tooltip: 'Kurangi $label',
            style: style,
            icon: const Icon(Icons.remove),
          ),
          SizedBox(
            width: AppSize.touch + AppSpace.s2,
            child: Text(
              '${value.round()}%',
              textAlign: TextAlign.center,
              style: context.text.titleMedium,
            ),
          ),
          IconButton(
            onPressed: value >= _limitMax
                ? null
                : () => onChanged(value + _limitStep),
            tooltip: 'Tambah $label',
            style: style,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}

class _QuietSheet extends ConsumerWidget {
  const _QuietSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(monitorProvider).value?.config;
    if (config == null) {
      return const AppSheet(
        title: 'Jam tenang',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final q = config.quiet;
    Future<void> save(QuietHours next) async {
      await ref.read(workspaceRepoProvider).saveRules(quiet: next);
      ref.invalidate(monitorProvider);
    }

    Future<void> pick(bool start) async {
      final parts = (start ? q.from : q.to).split(':');
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
          hour: int.parse(parts[0]),
          minute: int.parse(parts[1]),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      );
      if (picked == null) return;
      final v =
          '${picked.hour.toString().padLeft(2, '0')}:'
          '${picked.minute.toString().padLeft(2, '0')}';
      await save(start ? q.copyWith(from: v) : q.copyWith(to: v));
    }

    return AppSheet(
      title: 'Jam tenang',
      footer: SheetFooter(
        actionLabel: 'Selesai',
        onAction: () => Navigator.of(context).pop(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Bisukan alert di jam tertentu',
            text: 'VPS atau app yang mati tetap dikirim.',
          ),
          SwitchListTile(
            secondary: const Icon(Icons.bedtime_outlined),
            title: const Text('Aktifkan jam tenang'),
            subtitle: Text(
              q.enabled
                  ? quietSummary(q)
                  : 'Mati, semua alert dikirim kapan saja',
            ),
            value: q.enabled,
            onChanged: (v) => save(q.copyWith(enabled: v)),
          ),
          if (q.enabled) ...[
            const SizedBox(height: AppSpace.s3),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => pick(true),
                    child: Text('Mulai ${_time(q.from)}'),
                  ),
                ),
                const SizedBox(width: AppSpace.s3),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => pick(false),
                    child: Text('Selesai ${_time(q.to)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s4),
            Text('Berlaku untuk', style: context.text.titleMedium),
            for (final w in config.workspaces)
              SwitchListTile(
                title: Text(w.name),
                subtitle: Text(
                  q.workspaceIds.contains(w.id)
                      ? 'Hanya yang kritis'
                      : 'Selalu kirim',
                ),
                value: q.workspaceIds.contains(w.id),
                onChanged: (on) => save(
                  q.copyWith(
                    workspaceIds: on
                        ? [...q.workspaceIds, w.id]
                        : [...q.workspaceIds.where((id) => id != w.id)],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _KeySheet extends ConsumerWidget {
  const _KeySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(deviceSettingsProvider);
    final key = device.publicKey;
    return AppSheet(
      title: 'SSH key',
      footer: SheetFooter(
        actionLabel: 'Ganti key',
        onAction: () {
          Navigator.of(context).pop();
          showSheet<void>(context, (_) => const _NewKeySheet());
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Public key HP ini',
            text: 'Aman dibagikan. Tempel di server yang mau dipantau.',
          ),
          CodeBlock(
            text: key,
            onShare: () => SharePlus.instance.share(ShareParams(text: key)),
          ),
          const SizedBox(height: AppSpace.s4),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Private key tersimpan di HP'),
            subtitle: Text(
              device.keyOrigin == KeyOrigin.imported
                  ? 'Diimpor dari PC'
                  : 'Dibuat di aplikasi ini',
            ),
          ),
          if (device.pendingKey)
            const NoticeBanner(
              icon: Icons.sync,
              text:
                  'Key baru belum terdaftar di semua VPS. Key lama tetap '
                  'dipakai sampai key baru lolos tes di setiap VPS.',
            ),
        ],
      ),
    );
  }
}

class _NewKeySheet extends ConsumerWidget {
  const _NewKeySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(monitorProvider).value?.config.servers.length;
    void create(KeyOrigin origin) {
      ref.read(deviceSettingsProvider.notifier).newKey(origin);
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Key baru siap, daftarkan di setiap VPS')),
      );
    }

    return AppSheet(
      title: 'Ganti SSH key',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetQuestion(
            title: 'Dari mana key barunya?',
            text:
                'Key lama tetap dipakai sampai key baru terdaftar dan lolos '
                'tes di ${servers ?? 'semua'} VPS.',
          ),
          ChoiceTile(
            title: 'Buat di HP ini',
            description:
                'Disarankan. Private key tidak pernah berpindah perangkat.',
            icon: Icons.add,
            onTap: () => create(KeyOrigin.app),
          ),
          const SizedBox(height: AppSpace.s3),
          ChoiceTile(
            title: 'Impor dari PC',
            description: 'Untuk key khusus HP yang sudah kamu buat',
            icon: Icons.key_outlined,
            onTap: () {
              Navigator.of(context).pop();
              showSheet<void>(context, (_) => const _ImportKeySheet());
            },
          ),
        ],
      ),
    );
  }
}

class _ImportKeySheet extends ConsumerWidget {
  const _ImportKeySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppSheet(
      title: 'Impor dari PC',
      footer: SheetFooter(
        actionLabel: 'Pilih file',
        onAction: () {
          ref.read(deviceSettingsProvider.notifier).newKey(KeyOrigin.imported);
          final messenger = ScaffoldMessenger.of(context);
          Navigator.of(context).pop();
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Key diimpor, daftarkan di setiap VPS'),
            ),
          );
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Buat key khusus HP ini',
            text: 'Jalankan di PC, jangan pakai key utama laptop.',
          ),
          const CodeBlock(
            text: 'ssh-keygen -t ed25519 -f aveska-hp -C hp-saya',
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            'Pindahkan file aveska-hp lewat kabel, bukan chat atau email. '
            'Key dengan passphrase juga diterima. Hapus salinannya di PC '
            'setelah berhasil.',
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _PollSheet extends ConsumerWidget {
  const _PollSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(deviceSettingsProvider).pollSeconds;
    return AppSheet(
      title: 'Pembaruan otomatis',
      footer: SheetFooter(
        actionLabel: 'Selesai',
        onAction: () => Navigator.of(context).pop(),
      ),
      child: Column(
        children: [
          for (final (i, (sec, text)) in pollChoices.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpace.s3),
            ChoiceTile(
              title: 'Tiap $sec detik',
              description: text,
              icon: Icons.schedule,
              selected: current == sec,
              onTap: () => ref
                  .read(deviceSettingsProvider.notifier)
                  .update((s) => s.copyWith(pollSeconds: sec)),
            ),
          ],
        ],
      ),
    );
  }
}
