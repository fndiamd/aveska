import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/watcher_state.dart';
import '../../widgets/detail_parts.dart';
import '../monitor/monitor_controller.dart';
import '../monitor/resource_item.dart';

class AppCheck {
  const AppCheck(this.name, this.health, this.state, {this.detail});

  final String name;
  final Health health;

  /// "Lolos", "Gagal", "Segera habis".
  final String state;
  final String? detail;
}

/// Everything the app detail screen shows, derived from [MonitorData].
class AppView {
  AppView._({
    required this.app,
    required this.item,
    required this.watch,
    required this.server,
    required this.serverItem,
    required this.collector,
    required this.checks,
    required this.advice,
    required this.sslDays,
    required this.serverReachable,
  });

  static AppView? from(MonitorData data, String id, DateTime now) {
    final app = data.config.app(id);
    final item = data.item(ResourceKind.app, id);
    if (app == null || item == null) return null;
    final watch = data.watcher?.app(id);
    final serverId = app.serverId;
    final server = serverId == null ? null : data.config.server(serverId);
    final serverItem = server == null
        ? null
        : data.item(ResourceKind.server, server.id);
    final collector = collectorApp(
      app,
      serverId == null ? null : data.readings[serverId]?.snapshot,
    );
    final sslDays = watch?.sslExpiresAt?.difference(now).inDays;
    return AppView._(
      app: app,
      item: item,
      watch: watch,
      server: server,
      serverItem: serverItem,
      collector: collector,
      sslDays: sslDays,
      serverReachable:
          serverId != null && data.readings[serverId]?.snapshot != null,
      checks: appChecks(watch: watch, collector: collector, sslDays: sslDays),
      advice: appAdvice(
        app: app,
        watch: watch,
        server: server,
        serverDown: serverItem?.health == Health.down,
        collector: collector,
        sslDays: sslDays,
      ),
    );
  }

  final AppConfig app;
  final ResourceItem item;
  final AppWatch? watch;
  final ServerConfig? server;
  final ResourceItem? serverItem;
  final CollectorEntry? collector;
  final List<AppCheck> checks;
  final List<Advice> advice;
  final int? sslDays;

  /// The linked server answered over SSH, so collector data is available.
  final bool serverReachable;

  bool get down => watch?.status == WatchStatus.down;

  String get address => '${app.url}${app.healthPath}';
}

List<AppCheck> appChecks({
  required AppWatch? watch,
  required CollectorEntry? collector,
  required int? sslDays,
}) {
  final w = watch;
  AppCheck signal(String name, DateTime? seen, DateTime sampledAt) {
    if (seen == null) {
      return AppCheck(name, Health.warn, 'Belum ada tanda');
    }
    final stale = isStale(seen, sampledAt);
    return AppCheck(
      name,
      stale ? Health.down : Health.ok,
      stale ? 'Berhenti' : 'Lolos',
      detail: 'Tanda terakhir ${formatClock(seen)}',
    );
  }

  return [
    if (w == null)
      const AppCheck('HTTP', Health.warn, 'Belum dicek')
    else if (w.status == WatchStatus.down)
      AppCheck(
        'HTTP',
        Health.down,
        'Gagal',
        detail: w.error ?? 'HTTP ${w.httpStatus ?? '–'}',
      )
    else
      AppCheck(
        'HTTP',
        Health.ok,
        'Lolos',
        detail: 'HTTP ${w.httpStatus ?? '–'}, ${w.latencyMs ?? '–'} ms',
      ),
    if (sslDays != null)
      AppCheck(
        'SSL',
        sslDays <= 0
            ? Health.down
            : sslDays < sslWarnDays
            ? Health.warn
            : Health.ok,
        sslDays <= 0
            ? 'Habis'
            : sslDays < sslWarnDays
            ? 'Segera habis'
            : 'Lolos',
        detail: sslDays <= 0 ? null : '$sslDays hari lagi',
      ),
    if (collector != null) ...[
      signal('Queue', collector.app.queueSeenAt, collector.sampledAt),
      signal('Scheduler', collector.app.schedulerSeenAt, collector.sampledAt),
    ],
  ];
}

List<Advice> appAdvice({
  required AppConfig app,
  required AppWatch? watch,
  required ServerConfig? server,
  required bool serverDown,
  required CollectorEntry? collector,
  required int? sslDays,
}) {
  final w = watch;
  if (w == null) {
    return const [
      Advice(
        AdviceTone.info,
        'Belum dicek watcher',
        'Pasang watcher supaya uptime dan SSL dicek dari luar.',
      ),
    ];
  }
  final stopped = stoppedWorker(collector);
  final list = [
    if (w.status == WatchStatus.down && serverDown && server != null)
      Advice(
        AdviceTone.down,
        'Kemungkinan VPS mati',
        'App dan ${server.name} berhenti merespons bersamaan.',
      )
    else if (w.status == WatchStatus.down)
      const Advice(
        AdviceTone.down,
        'App tidak menjawab',
        'Cek nginx, PHP-FPM, dan DNS.',
      ),
    if (stopped != null)
      Advice(
        AdviceTone.warn,
        '$stopped berhenti',
        'Halaman tetap terbuka, tetapi proses latar belakang tertunda.',
      ),
    if (sslDays != null && sslDays < sslWarnDays)
      Advice(
        AdviceTone.info,
        sslDays <= 0 ? 'SSL sudah habis' : 'SSL habis dalam $sslDays hari',
        'Pastikan perpanjangan otomatis berjalan.',
      ),
  ];
  return list.isEmpty
      ? [
          Advice(
            AdviceTone.ok,
            'Bisa diakses',
            'Menjawab dalam ${w.latencyMs ?? '–'} ms, semua pengecekan lolos.',
          ),
        ]
      : list;
}
