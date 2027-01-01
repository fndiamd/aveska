import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/watcher_misc.dart';
import '../../data/providers.dart';
import '../../data/watcher/watcher_client.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/heroes.dart';
import '../../widgets/metric_chart.dart';
import '../../widgets/resource_card.dart';
import '../../widgets/status_label.dart';
import '../manage/manage_actions.dart';
import '../monitor/monitor_controller.dart';
import '../server_detail/server_detail_screen.dart';
import '../settings/chart_switches.dart';
import '../settings/device_settings.dart';
import 'app_view.dart';

final errorsProvider = FutureProvider.autoDispose
    .family<ErrorReport, (ServerConfig, String)>(
      (ref, arg) => ref.read(serverRepoProvider).errors(arg.$1, arg.$2),
      retry: (_, _) => null,
    );

final uptimeHistoryProvider = FutureProvider.autoDispose
    .family<({AppHistory? history, DateTime readAt}), (String, UptimeRange)>((
      ref,
      arg,
    ) async {
      final clock = ref.read(clockProvider);
      final history = await ref.read(appRepoProvider).history(arg.$1, arg.$2);
      return (history: history, readAt: clock.now());
    }, retry: (_, _) => null);

/// `/app/:id`.
class AppDetailScreen extends ConsumerWidget {
  const AppDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(monitorProvider);
    final data = async.value;
    if (data == null) {
      return async.hasError
          ? DetailState.error(async.error!)
          : const DetailState.loading();
    }
    final now = ref.watch(clockProvider).now();
    final v = AppView.from(data, id, now);
    if (v == null) return const DetailState.missing();

    final w = v.watch;
    final health = v.item.health;
    final statusWord = switch (health) {
      Health.ok => 'Online',
      Health.warn => 'Dicek',
      Health.down => 'Mati',
    };

    return DetailFrame(
      health: health,
      hero: BrowserHero(
        value: v.down
            ? 'Timeout'
            : w?.latencyMs == null
            ? '–'
            : '${w!.latencyMs} ms',
        caption: v.down ? 'tidak menjawab' : 'waktu respons',
        down: v.down,
      ),
      onMenu: () => openAppMenu(context, ref, v.app),
      onRefresh: () => ref.read(monitorProvider.notifier).refresh(),
      dock: detailDock(ref, data, unreachable: v.down),
      children: [
        DetailTitle(title: v.app.name, subtitle: v.address),
        const SizedBox(height: AppSpace.s5),
        Trio(
          items: [
            TrioItem(statusWord, 'status', health: health),
            TrioItem(formatPercentFine(w?.uptime24h), 'uptime 24 jam'),
            TrioItem(
              v.sslDays == null
                  ? '–'
                  : v.sslDays! <= 0
                  ? 'Habis'
                  : '${v.sslDays} hari',
              'sisa SSL',
            ),
          ],
        ),
        DetailSection(
          title: 'Ringkasan',
          child: AdviceList(items: v.advice),
        ),
        DetailSection(
          title: 'Riwayat uptime',
          child: UptimeHistory(appId: id),
        ),
        DetailSection(
          title: 'Pengecekan',
          child: Column(
            children: [
              for (final ch in v.checks)
                MergeSemantics(
                  child: ListTile(
                    title: Text(ch.name),
                    subtitle: ch.detail == null ? null : Text(ch.detail!),
                    trailing: StatusLabel(ch.health, label: ch.state),
                  ),
                ),
              if (w?.checkedAt != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'Dicek watcher ${formatWhen(w!.checkedAt!, now)}',
                    style: context.text.bodyMedium?.copyWith(
                      color: context.colors.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        DetailSection(title: 'Error 24 jam', child: _errors(context, ref, v)),
        DetailSection(
          title: 'Berjalan di',
          child: v.serverItem == null
              ? const ListTile(
                  leading: Icon(Icons.language),
                  title: Text('Tanpa VPS'),
                  subtitle: Text('Hanya dicek dari luar'),
                )
              : ResourceCard(
                  item: v.serverItem!,
                  onTap: () => context.push('/server/${v.server!.id}'),
                ),
        ),
      ],
    );
  }

  Widget _errors(BuildContext context, WidgetRef ref, AppView v) {
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    final server = v.server;
    final name = v.app.collectorApp;
    if (server == null || name == null) {
      return Text(
        'Hubungkan app ini ke collector di VPS-nya untuk melihat error.',
        style: muted,
      );
    }
    if (!v.serverReachable) {
      return Text('Error tampil saat server terjangkau.', style: muted);
    }
    return switch (ref.watch(errorsProvider((server, name)))) {
      AsyncData(:final value) when value.groups.isEmpty => const ListTile(
        leading: Icon(Icons.check_rounded),
        title: Text('Tidak ada error'),
      ),
      AsyncData(:final value) => Column(
        children: [
          for (final g in value.groups)
            MergeSemantics(
              child: ListTile(
                title: Text(g.type),
                subtitle: Text(
                  [
                    g.location,
                    'terakhir ${formatClock(g.lastAt)}',
                  ].whereType<String>().join(', '),
                ),
                trailing: Text('${g.count}×'),
              ),
            ),
        ],
      ),
      AsyncError() => Text('Error belum bisa dimuat.', style: muted),
      _ => const Padding(
        padding: EdgeInsets.all(AppSpace.s4),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

/// Uptime and response time from the watcher, per range.
class UptimeHistory extends ConsumerStatefulWidget {
  const UptimeHistory({super.key, required this.appId});

  final String appId;

  @override
  ConsumerState<UptimeHistory> createState() => _UptimeHistoryState();
}

class _UptimeHistoryState extends ConsumerState<UptimeHistory> {
  UptimeRange _range = UptimeRange.day;
  bool _latency = false;

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    Widget note(String text) => SizedBox(
      height: MetricChart.height,
      child: Center(
        child: Text(text, textAlign: TextAlign.center, style: muted),
      ),
    );
    final history = ref.watch(uptimeHistoryProvider((widget.appId, _range)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceChips<bool>(
          options: const [(false, 'Uptime'), (true, 'Waktu respons')],
          selected: _latency,
          onSelect: (v) => setState(() => _latency = v),
        ),
        const SizedBox(height: AppSpace.s3),
        switch (history) {
          AsyncData(value: (history: null, readAt: _)) => note(
            'Pasang watcher supaya uptime tercatat dari luar.',
          ),
          AsyncData(value: (:final history?, readAt: _))
              when history.points.isEmpty =>
            note('Belum ada pengecekan di rentang ini.'),
          AsyncData(value: (:final history?, :final readAt)) => _chart(
            history,
            readAt,
          ),
          AsyncError(:final error) => note(
            error is WatcherFailure ? error.text : 'Riwayat belum bisa dimuat.',
          ),
          _ => const SizedBox(
            height: MetricChart.height,
            child: Center(child: CircularProgressIndicator()),
          ),
        },
        const SizedBox(height: AppSpace.s3),
        ChoiceChips<UptimeRange>(
          options: [for (final r in UptimeRange.values) (r, r.label)],
          selected: _range,
          onSelect: (r) => setState(() => _range = r),
        ),
        if (!_latency && history.value?.history != null)
          const ChartSwitches(autoScale: true),
      ],
    );
  }

  Widget _chart(AppHistory h, DateTime readAt) {
    final points = [
      for (final p in h.points)
        ChartPoint(p.t, _latency ? p.latencyMs?.toDouble() : p.uptime),
    ];
    final values = [for (final p in points) ?p.value];
    String format(double v) =>
        _latency ? '${v.round()} ms' : formatPercentFine(v);
    final summary = values.isEmpty
        ? 'belum ada nilai'
        : 'rata-rata '
              '${format(values.reduce((a, b) => a + b) / values.length)}';
    return MetricChart(
      key: ValueKey((_latency, _range)),
      points: points,
      window: ChartWindow.of(
        points,
        range: _range.length,
        step: h.step,
        now: readAt,
      ),
      step: h.step,
      valueLabel: _latency ? 'respons' : 'uptime',
      formatValue: format,
      formatTime: _range == UptimeRange.day ? formatClock : formatDay,
      percent: !_latency,
      autoScale: ref.watch(
        deviceSettingsProvider.select((s) => s.chartAutoScale),
      ),
      startLabel: '${_range.label} lalu',
      endLabel: 'sekarang',
      semanticLabel:
          'Grafik ${_latency ? 'waktu respons' : 'uptime'} ${_range.label}, '
          '$summary',
    );
  }
}
