import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/snapshot.dart';
import '../../data/models/watcher_misc.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/health_style.dart';
import '../../widgets/heroes.dart';
import '../../widgets/metric_chart.dart';
import '../../widgets/resource_card.dart';
import '../../widgets/status_label.dart';
import '../manage/app_sheet_form.dart';
import '../manage/manage_actions.dart';
import '../monitor/monitor_controller.dart';
import '../monitor/resource_item.dart';
import '../settings/chart_switches.dart';
import '../settings/device_key.dart';
import '../settings/device_settings.dart';
import '../terminal/active_sessions_bar.dart';
import '../terminal/terminal_section.dart';
import 'collector_update_section.dart';
import 'host_key_panel.dart';
import 'packages_section.dart';
import 'server_token_sheet.dart';
import 'server_view.dart';

/// History and when it was read: the chart ends there, not at the current
/// time, so a screen left open does not grow a false gap.
final historyProvider = FutureProvider.autoDispose
    .family<
      ({MetricHistory history, DateTime readAt}),
      (ServerConfig, Metric, HistoryRange)
    >((ref, arg) async {
      final clock = ref.read(clockProvider);
      final history = await ref
          .read(serverRepoProvider)
          .history(arg.$1, arg.$2, arg.$3);
      return (history: history, readAt: clock.now());
    }, retry: (_, _) => null);

/// Loading, error and missing states shared by both detail screens.
class DetailState extends StatelessWidget {
  const DetailState.loading({super.key}) : error = null, missing = false;

  const DetailState.error(Object this.error, {super.key}) : missing = false;

  const DetailState.missing({super.key}) : error = null, missing = true;

  final Object? error;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final child = missing
        ? EmptyState(
            icon: Icons.delete_outline,
            title: 'Data sudah dihapus',
            message: 'Kembali ke daftar untuk melihat yang lain.',
            actionLabel: 'Ke daftar',
            onAction: () => context.go('/monitor'),
          )
        : error != null
        ? Consumer(
            builder: (context, ref, _) => EmptyState(
              icon: error is OfflineFailure
                  ? Icons.cloud_off_outlined
                  : Icons.error_outline,
              title: error is OfflineFailure
                  ? 'Tidak ada koneksi'
                  : 'Data belum bisa dimuat',
              message: error is OfflineFailure
                  ? 'HP ini sedang offline dan belum ada data tersimpan.'
                  : 'Terjadi kesalahan saat membaca data. Coba lagi sebentar.',
              actionLabel: 'Coba lagi',
              onAction: () => ref.invalidate(monitorProvider),
            ),
          )
        : const Center(child: CircularProgressIndicator());
    return Scaffold(
      appBar: AppBar(),
      body: Center(child: SingleChildScrollView(child: child)),
    );
  }
}

/// Dock for a detail screen, under the marker for open terminals.
Widget detailDock(
  WidgetRef ref,
  MonitorData data, {
  required bool unreachable,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    const ActiveSessionsBar(),
    _dataDock(ref, data, unreachable: unreachable),
  ],
);

/// Live, unreachable, or offline.
Widget _dataDock(WidgetRef ref, MonitorData data, {required bool unreachable}) {
  final at = formatClock(data.updatedAt);
  void refresh() => ref.read(monitorProvider.notifier).refresh();
  if (data.offline) {
    return Dock(
      title: 'Offline',
      detail: 'Data pukul $at',
      actionLabel: 'Coba lagi',
      onAction: refresh,
    );
  }
  if (unreachable) {
    return Dock(
      title: 'Belum terhubung',
      detail: 'Dicek $at',
      actionLabel: 'Coba lagi',
      onAction: refresh,
    );
  }
  return Dock(
    title: 'Data langsung',
    detail: 'Diperbarui $at',
    actionLabel: 'Perbarui',
    onAction: refresh,
  );
}

/// `/server/:id`.
class ServerDetailScreen extends ConsumerStatefulWidget {
  const ServerDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<ServerDetailScreen> createState() => _ServerDetailState();
}

class _ServerDetailState extends ConsumerState<ServerDetailScreen> {
  Metric _metric = Metric.cpu;
  HistoryRange _range = HistoryRange.day;

  /// The chart point being inspected. A notifier, so a drag rebuilds only the
  /// number above the chart.
  final _inspected = ValueNotifier<ChartPoint?>(null);

  @override
  void dispose() {
    _inspected.dispose();
    super.dispose();
  }

  void _show({Metric? metric, HistoryRange? range}) {
    _inspected.value = null;
    setState(() {
      _metric = metric ?? _metric;
      _range = range ?? _range;
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(monitorProvider);
    final data = async.value;
    if (data == null) {
      return async.hasError
          ? DetailState.error(async.error!)
          : const DetailState.loading();
    }
    final now = ref.watch(clockProvider).now();
    final v = ServerView.from(data, widget.id, now);
    if (v == null) return const DetailState.missing();

    final s = v.server;
    final snap = v.snapshot;
    final c = context.colors;
    final lastSeen = v.watch?.lastHeartbeatAt;

    return DetailFrame(
      health: v.item.health,
      hero: RackHero(metrics: v.item.metrics),
      onMenu: () => openServerMenu(context, ref, s),
      onRefresh: () => ref.read(monitorProvider.notifier).refresh(),
      dock: detailDock(ref, data, unreachable: !v.reachable),
      children: [
        DetailTitle(title: s.name, subtitle: '${modeLabel(s.mode)}, ${s.host}'),
        const SizedBox(height: AppSpace.s5),
        Trio(
          items: [
            TrioItem(v.item.health.label, 'status', health: v.item.health),
            TrioItem('${snap?.host.uptime?.inDays ?? '–'}', 'hari menyala'),
            TrioItem(formatDecimal(snap?.resources.load?.first), 'load'),
          ],
        ),
        DetailSection(
          title: v.down ? 'Yang terjadi' : 'Ringkasan',
          child: AdviceList(items: v.advice),
        ),
        if (v.failure == ServerFailureKind.hostKeyChanged)
          DetailSection(
            title: 'Identitas server',
            child: HostKeyPanel(server: s, change: v.hostKeyChange),
          ),
        if (v.failure == ServerFailureKind.auth)
          DetailSection(title: 'Daftarkan key HP ini', child: _keyAdd()),
        if (v.reachable && snap != null)
          CollectorUpdateSection(server: s, installed: snap.collector),
        DetailSection(
          title: 'Terminal',
          child: TerminalSection(server: s),
        ),
        DetailSection(title: 'Pemakaian', child: _usage(v, data, now)),
        DetailSection(
          title: 'Service',
          child: snap == null
              ? _muted('Daftar service tampil saat server terjangkau.')
              : snap.services.isEmpty
              ? _muted('Tidak ada service yang dipantau.')
              : Column(
                  children: [
                    for (final svc in snap.services)
                      MergeSemantics(
                        child: ListTile(
                          title: Text(svc.name),
                          trailing: switch (svc.active) {
                            true => const StatusLabel(
                              Health.ok,
                              label: 'Aktif',
                            ),
                            false => const StatusLabel(
                              Health.down,
                              label: 'Berhenti',
                            ),
                            null => const StatusLabel(
                              Health.warn,
                              label: 'Tidak terbaca',
                            ),
                          },
                        ),
                      ),
                  ],
                ),
        ),
        DetailSection(
          title: 'Pembaruan sistem',
          child: PackagesSection(snapshot: snap, now: now),
        ),
        if (snap?.traffic case final t?)
          DetailSection(title: 'Trafik 1 jam', child: _traffic(t)),
        DetailSection(
          title: 'App di server ini',
          child: v.apps.isEmpty
              ? ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('Hubungkan app'),
                  subtitle: const Text('Belum ada app di server ini'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openAppForm(
                    context,
                    workspaceId: s.workspaceId,
                    serverId: s.id,
                  ),
                )
              : Column(
                  children: [
                    for (final (i, a) in v.apps.indexed) ...[
                      if (i > 0) const SizedBox(height: AppSpace.s4),
                      ResourceCard(
                        item: a,
                        onTap: () => context.push('/app/${a.id}'),
                      ),
                    ],
                  ],
                ),
        ),
        DetailSection(
          title: 'Akses SSH',
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.login),
                title: const Text('Login terakhir'),
                subtitle: Text(_lastLogin(v, now)),
              ),
              MergeSemantics(
                child: ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Login gagal'),
                  subtitle: const Text('24 jam terakhir'),
                  trailing: Text(formatCount(snap?.security?.failedLogins24h)),
                ),
              ),
              if (snap?.security?.topFailedIp case final ip?)
                ListTile(
                  leading: const Icon(Icons.gpp_maybe_outlined),
                  title: const Text('IP gagal terbanyak'),
                  subtitle: Text(ip),
                ),
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: Text('${s.user}@${s.host}'),
                subtitle: Text('Port ${s.port}'),
              ),
            ],
          ),
        ),
        DetailSection(title: 'Watcher', child: _watcher(v, now)),
        if (v.stale)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s4),
            child: Text(
              'Angka di atas adalah data terakhir lewat SSH, '
              '${formatWhen(snap!.sampledAt, now)}.',
              style: context.text.bodyMedium?.copyWith(color: c.muted),
            ),
          )
        else if (!v.reachable && lastSeen != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s4),
            child: Text(
              'Angka di atas adalah kondisi terakhir dari watcher, '
              '${formatWhen(lastSeen, now)}.',
              style: context.text.bodyMedium?.copyWith(color: c.muted),
            ),
          ),
      ],
    );
  }

  /// The phone's key is not in the server's authorized keys, as on a new
  /// phone after the config came back from the watcher.
  Widget _keyAdd() {
    final key = ref.watch(deviceKeyProvider).value;
    if (key == null) return _muted('Buat atau impor SSH key di Setelan dulu.');
    final cmd = keyAddCommand(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _muted('Jalankan di server ini, lalu tarik untuk memperbarui.'),
        CodeBlock(
          text: cmd,
          onShare: () => SharePlus.instance.share(ShareParams(text: cmd)),
        ),
      ],
    );
  }

  Widget _watcher(ServerView v, DateTime now) {
    final link = ref.watch(watcherLinkProvider).value;
    final last = v.watch?.lastHeartbeatAt;
    if (link == null) {
      return ListTile(
        leading: const Icon(Icons.visibility_outlined),
        title: const Text('Belum ada watcher'),
        subtitle: const Text(
          'Pasang watcher supaya alert tetap masuk saat VPS ini mati.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.go('/settings'),
      );
    }
    return ListTile(
      leading: const Icon(Icons.sensors),
      title: const Text('Hubungkan ke watcher'),
      subtitle: Text(
        last == null
            ? 'Watcher belum menerima kabar dari VPS ini.'
            : 'Kabar terakhir ${formatWhen(last, now)}. Ketuk untuk token baru.',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          showSheet<void>(context, (_) => ServerTokenSheet(server: v.server)),
    );
  }

  Widget _traffic(Traffic t) {
    final s5 = t.status['5xx'] ?? 0;
    final s4 = t.status['4xx'] ?? 0;
    Widget count(String label, String sub, int n, {Health? health}) =>
        MergeSemantics(
          child: ListTile(
            title: Text(label),
            subtitle: Text(sub),
            trailing: health == null
                ? Text(formatCount(n))
                : StatusLabel(health, label: formatCount(n)),
          ),
        );
    Widget top(String title, List<({String key, int count})> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpace.s3),
        Text(
          title,
          style: context.text.labelMedium?.copyWith(
            color: context.colors.muted,
          ),
        ),
        if (rows.isEmpty) _muted('Belum ada request sejak collector menyala.'),
        for (final r in rows)
          MergeSemantics(
            child: ListTile(
              dense: true,
              title: Text(
                r.key,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
              trailing: Text(formatCount(r.count)),
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        count('Request', 'Semua status', t.requests1h),
        count(
          'Error server (5xx)',
          'Gagal di sisi server',
          s5,
          health: s5 > 0 ? Health.warn : Health.ok,
        ),
        count('Tidak ditemukan dan ditolak (4xx)', 'Dari sisi klien', s4),
        top('IP teratas', t.topIps),
        top('Path teratas', t.topPaths),
      ],
    );
  }

  Widget _muted(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
    child: Text(
      text,
      style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
    ),
  );

  String _lastLogin(ServerView v, DateTime now) {
    final l = v.snapshot?.security?.lastLogin;
    if (l == null) return 'Belum ada data';
    return '${l.user} dari ${l.ip}, ${formatWhen(l.at, now)}';
  }

  Widget _usage(ServerView v, MonitorData data, DateTime now) {
    final c = context.colors;
    final lastSeen = v.watch?.lastHeartbeatAt;
    final history = v.reachable
        ? ref.watch(historyProvider((v.server, _metric, _range)))
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips<Metric>(
          options: [for (final m in Metric.values) (m, m.label)],
          selected: _metric,
          onSelect: (m) => _show(metric: m),
        ),
        const SizedBox(height: AppSpace.s3),
        _reading(
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: AppSpace.s2,
            children: [
              Text(v.reading(_metric), style: context.text.headlineMedium),
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.s1),
                child: Text(
                  v.reachable
                      ? 'sekarang'
                      : v.stale
                      ? 'data terakhir ${formatClock(v.snapshot!.sampledAt)}'
                      : lastSeen == null
                      ? 'belum ada data'
                      : 'kondisi terakhir ${formatClock(lastSeen)}',
                  style: context.text.bodyMedium?.copyWith(color: c.muted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        switch (history) {
          null => _chartNote('Grafik tersedia saat server terjangkau.'),
          AsyncData(:final value) when value.history.points.isEmpty =>
            _chartNote('Belum ada data di rentang ini.'),
          AsyncData(:final value) => _chart(v, value.history, value.readAt),
          AsyncError() => _chartNote('Grafik belum bisa dimuat.'),
          _ => const SizedBox(
            height: MetricChart.height,
            child: Center(child: CircularProgressIndicator()),
          ),
        },
        const SizedBox(height: AppSpace.s3),
        ChoiceChips<HistoryRange>(
          options: [for (final r in HistoryRange.values) (r, r.label)],
          selected: _range,
          onSelect: (r) => _show(range: r),
        ),
        if (history != null)
          ChartSwitches(peak: true, autoScale: _metric != Metric.net),
      ],
    );
  }

  String _formatValue(double v) =>
      _metric == Metric.net ? formatRate(v) : formatPercentFine(v);

  String _formatTime(DateTime t) =>
      _range == HistoryRange.week ? formatDay(t) : formatClock(t);

  /// The number above the chart: [current], or the inspected point in the
  /// same space so the chart below does not move.
  Widget _reading(Widget current) => ValueListenableBuilder(
    valueListenable: _inspected,
    builder: (context, p, _) => Stack(
      children: [
        Visibility.maintain(
          visible: p == null,
          child: MergeSemantics(child: current),
        ),
        if (p?.value case final value?)
          Positioned.fill(
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.bottomStart,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _formatValue(value),
                      style: context.text.headlineMedium,
                    ),
                    const SizedBox(width: AppSpace.s2),
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.s1),
                      child: Text(
                        _formatTime(p!.t),
                        style: context.text.bodyMedium?.copyWith(
                          color: context.colors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _chart(ServerView v, MetricHistory h, DateTime readAt) {
    final device = ref.watch(deviceSettingsProvider);
    final points = [for (final p in h.points) ChartPoint(p.t, p.avg, p.max)];
    return MetricChart(
      key: ValueKey((_metric, _range)),
      points: points,
      window: ChartWindow.of(
        points,
        range: _range.length,
        step: h.step,
        now: readAt,
      ),
      step: h.step,
      valueLabel: _metric.label,
      formatValue: _formatValue,
      formatTime: _formatTime,
      percent: _metric != Metric.net,
      autoScale: device.chartAutoScale,
      showPeak: device.chartPeak,
      startLabel: '${_range.label} lalu',
      endLabel: 'sekarang',
      semanticLabel:
          'Grafik ${_metric.label} ${_range.label}, nilai terakhir '
          '${v.reading(_metric)}',
      onSelect: (p) => _inspected.value = p,
    );
  }

  Widget _chartNote(String text) => SizedBox(
    height: MetricChart.height,
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
      ),
    ),
  );
}
