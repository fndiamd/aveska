import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../alerts/alerts_screen.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';
import 'biometric_lock.dart';
import 'device_key.dart';
import '../shell/push_handler.dart';
import '../terminal/terminal_data.dart';
import 'device_settings.dart';
import 'watcher_sheet.dart';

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

/// Asks for a time, starting at [hhmm]. Returns "HH:mm", or null when closed.
Future<String?> _pickTime(BuildContext context, String hhmm) async {
  final parts = hhmm.split(':');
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
  if (picked == null) return null;
  return '${picked.hour.toString().padLeft(2, '0')}:'
      '${picked.minute.toString().padLeft(2, '0')}';
}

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
    final link = ref.watch(watcherLinkProvider).value;
    final push = ref.watch(pushServiceProvider);
    final (watchTitle, watchDetail, watchHealth) = watcherSummary(
      link,
      ref.watch(clockProvider).now(),
    );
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
                onTap: () => openWatcher(context, ref),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.s4),
                  child: Row(
                    children: [
                      HealthAvatar(
                        health: watchHealth,
                        icon: Icons.visibility_outlined,
                      ),
                      const SizedBox(width: AppSpace.s4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(watchTitle, style: context.text.titleMedium),
                            Text(
                              watchDetail,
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
              subtitle: Text(
                !push.available
                    ? 'Belum diatur di APK ini'
                    : link == null
                    ? 'Dikirim watcher; pasang watcher dulu'
                    : 'Lewat FCM, izin diminta saat dinyalakan',
              ),
              value: device.push && push.available && link != null,
              onChanged: (v) async {
                final messenger = ScaffoldMessenger.of(context);
                if (!v) return disablePush(ref);
                final error = await enablePush(ref);
                if (error != null) {
                  messenger.showSnackBar(SnackBar(content: Text(error)));
                }
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.send_outlined),
              title: const Text('Telegram'),
              subtitle: Text(
                link == null
                    ? 'Dikirim watcher; pasang watcher dulu'
                    : (config?.telegram ?? true)
                    ? 'Setiap alert juga ke Telegram'
                    : 'Hanya saat push tidak sampai',
              ),
              value: config?.telegram ?? true,
              onChanged: link == null || config == null
                  ? null
                  : (v) async {
                      await ref
                          .read(workspaceRepoProvider)
                          .saveRules(telegram: v);
                      ref.read(monitorProvider.notifier).refresh(manual: false);
                    },
            ),
            if (link != null && config != null) ...[
              SwitchListTile(
                secondary: const Icon(Icons.event_repeat),
                title: const Text('Pengingat harian'),
                subtitle: const Text(
                  'Warning yang belum pulih diingatkan sekali sehari. '
                  'Alert kritis tetap diingatkan tiap 30 menit.',
                ),
                value: config.remind.daily,
                onChanged: (v) =>
                    _saveRemind(ref, config.remind.copyWith(daily: v)),
              ),
              ListTile(
                leading: const Icon(Icons.access_time),
                title: const Text('Jam pengingat'),
                subtitle: Text(_time(config.remind.at)),
                trailing: const Icon(Icons.chevron_right),
                enabled: config.remind.daily,
                onTap: () async {
                  final at = await _pickTime(context, config.remind.at);
                  if (at == null || !context.mounted) return;
                  await _saveRemind(ref, config.remind.copyWith(at: at));
                },
              ),
            ],
            heading('Akses'),
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('SSH key HP ini'),
              subtitle: Text(keySummary(ref.watch(keyStateProvider))),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showSheet<void>(context, (_) => const KeySheet()),
            ),
            ListTile(
              leading: const Icon(Icons.terminal),
              title: const Text('Key terminal'),
              subtitle: Text(
                terminalKeysSummary(ref.watch(terminalKeyListProvider)),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/terminal/keys'),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Kunci biometrik'),
              subtitle: const Text('Diminta saat membuka aplikasi'),
              value: device.biometric,
              onChanged: (v) async {
                if (!v) {
                  notifier.update((s) => s.copyWith(biometric: false));
                  return;
                }
                final messenger = ScaffoldMessenger.of(context);
                final error = await enableBiometricLock(ref);
                if (error != null) {
                  messenger.showSnackBar(SnackBar(content: Text(error)));
                }
              },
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

  Future<void> _saveRemind(WidgetRef ref, Remind remind) async {
    final monitor = ref.read(monitorProvider.notifier);
    await ref.read(workspaceRepoProvider).saveRules(remind: remind);
    monitor.refresh(manual: false);
  }

  void _openLimits(BuildContext context) =>
      showSheet<void>(context, (_) => const _LimitsSheet());

  void _openQuiet(BuildContext context) =>
      showSheet<void>(context, (_) => const _QuietSheet());

  void _openPoll(BuildContext context) =>
      showSheet<void>(context, (_) => const _PollSheet());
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
      final v = await _pickTime(context, start ? q.from : q.to);
      if (v == null) return;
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
