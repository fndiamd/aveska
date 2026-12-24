import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/snapshot.dart';
import '../../data/models/watcher_state.dart';
import '../../data/repos/repos.dart';
import '../../widgets/detail_parts.dart';
import '../monitor/monitor_controller.dart';
import '../monitor/resource_item.dart';

/// Everything the server detail screen shows, derived from [MonitorData].
class ServerView {
  ServerView._({
    required this.server,
    required this.item,
    required this.snapshot,
    required this.failure,
    required this.watch,
    required this.apps,
    required this.advice,
  });

  /// Null when the server no longer exists in the config.
  static ServerView? from(MonitorData data, String id, DateTime now) {
    final server = data.config.server(id);
    final item = data.item(ResourceKind.server, id);
    if (server == null || item == null) return null;
    final reading = data.readings[id];
    final watch = data.watcher?.server(id);
    return ServerView._(
      server: server,
      item: item,
      snapshot: reading?.snapshot,
      failure: reading?.failure,
      watch: watch,
      apps: sortByHealth(
        data.items.where(
          (i) =>
              i.kind == ResourceKind.app &&
              data.config.app(i.id)?.serverId == id,
        ),
      ),
      advice: serverAdvice(
        snapshot: reading?.snapshot,
        failure: reading?.failure,
        watch: watch,
        limits: data.config.limits,
      ),
    );
  }

  final ServerConfig server;
  final ResourceItem item;
  final Snapshot? snapshot;
  final ServerFailureKind? failure;
  final ServerWatch? watch;
  final List<ResourceItem> apps;
  final List<Advice> advice;

  bool get reachable => snapshot != null;

  bool get down => item.health == Health.down;

  /// Value for the big number above the chart.
  String reading(Metric m) {
    final r = snapshot?.resources;
    final last = watch?.last;
    return switch (m) {
      Metric.cpu => formatPercent(r?.cpu ?? last?.cpu),
      Metric.ram => formatPercent(r?.ram ?? last?.ram),
      Metric.disk => formatPercent(r?.disk ?? last?.disk),
      Metric.net =>
        r == null ? '–' : formatRate(((r.netRx ?? 0) + (r.netTx ?? 0)) * 1.0),
    };
  }
}

List<Advice> serverAdvice({
  required Snapshot? snapshot,
  required ServerFailureKind? failure,
  required ServerWatch? watch,
  required Limits limits,
}) {
  final s = snapshot;
  if (s == null) {
    final seen = watch?.lastHeartbeatAt;
    if (watch?.status == WatchStatus.down && seen != null) {
      return [
        Advice(
          AdviceTone.down,
          'Server tidak merespons',
          'Kontak terakhir ${formatClock(seen)}. Coba masuk lewat konsol '
              'provider VPS.',
        ),
      ];
    }
    final kind = failure ?? ServerFailureKind.timeout;
    return [
      Advice(
        kind == ServerFailureKind.auth || kind == ServerFailureKind.noCollector
            ? AdviceTone.warn
            : AdviceTone.down,
        switch (kind) {
          ServerFailureKind.timeout => 'Server tidak menjawab',
          ServerFailureKind.auth => 'Key belum terdaftar',
          ServerFailureKind.hostKeyChanged => 'Identitas server berubah',
          ServerFailureKind.noCollector => 'Collector belum terpasang',
        },
        kind.message,
      ),
    ];
  }

  final r = s.resources;
  final failed = s.security?.failedLogins24h ?? 0;
  final list = [
    if (r.ram != null && r.ram! >= limits.ram)
      Advice(
        AdviceTone.warn,
        'RAM ${formatPercent(r.ram)} terpakai',
        'Cek proses terbesar atau jumlah worker PHP.',
      ),
    if (r.disk != null && r.disk! >= limits.disk)
      Advice(
        AdviceTone.warn,
        'Disk ${formatPercent(r.disk)} terpakai',
        'Cek log lama, backup, dan file sementara.',
      ),
    for (final svc in s.services)
      if (!svc.active)
        Advice(
          AdviceTone.warn,
          '${svc.name} berhenti',
          'Periksa log service sebelum menyalakannya lagi.',
        ),
    if (failed > 50)
      Advice(
        AdviceTone.info,
        '$failed login SSH gagal dalam 24 jam',
        'Wajar untuk SSH publik. Pastikan login password dimatikan.',
      ),
  ];
  return list.isEmpty
      ? const [
          Advice(
            AdviceTone.ok,
            'Semua normal',
            'Resource longgar dan semua service aktif.',
          ),
        ]
      : list;
}
