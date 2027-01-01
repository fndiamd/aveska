import '../../data/format.dart';
import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/snapshot.dart';
import '../../data/models/watcher_state.dart';
import '../../data/repos/repos.dart';

/// Turns raw readings into what a card shows. Pure functions, no widgets.

enum ResourceKind { server, app }

class MetricValue {
  const MetricValue({
    required this.label,
    required this.text,
    required this.fraction,
    this.health = Health.ok,
  });

  final String label;
  final String text;

  /// Bar fill, 0–1.
  final double fraction;

  /// Bar colour. [Health.ok] is the normal bar.
  final Health health;
}

/// Small label on a VPS card. It does not change the card's status.
enum SystemNote {
  security('Update keamanan'),
  reboot('Perlu reboot');

  const SystemNote(this.label);

  final String label;
}

class ResourceItem {
  const ResourceItem({
    required this.kind,
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.subtitle,
    required this.health,
    required this.metrics,
    this.notes = const [],
  });

  final ResourceKind kind;
  final String id;
  final String workspaceId;
  final String name;

  /// The reason when [health] is a problem, otherwise a neutral detail.
  final String subtitle;
  final Health health;
  final List<MetricValue> metrics;
  final List<SystemNote> notes;
}

/// Result of reading one server over SSH.
typedef ServerReading = ({Snapshot? snapshot, ServerFailureKind? failure});

const cpuLimit = 90.0;
const _critical = 95.0;
const sslWarnDays = 14;

/// Queue or scheduler counts as stopped after this long without a sign.
const signalStale = Duration(minutes: 5);

/// An app as the collector saw it, with the moment of that sample.
typedef CollectorEntry = ({CollectorApp app, DateTime sampledAt});

/// The collector's entry for [app], from its server's snapshot.
CollectorEntry? collectorApp(AppConfig app, Snapshot? snapshot) {
  final name = app.collectorApp;
  if (name == null || snapshot == null) return null;
  for (final c in snapshot.apps) {
    if (c.name == name) return (app: c, sampledAt: snapshot.sampledAt);
  }
  return null;
}

/// Staleness is judged at the sample time, not the phone's clock, so old
/// data does not make every worker look stopped.
bool isStale(DateTime? seen, DateTime sampledAt) =>
    seen != null && sampledAt.difference(seen) > signalStale;

/// "Queue" or "Scheduler" when the collector saw no recent sign, else null.
String? stoppedWorker(CollectorEntry? entry) {
  if (entry == null) return null;
  if (isStale(entry.app.queueSeenAt, entry.sampledAt)) return 'Queue';
  if (isStale(entry.app.schedulerSeenAt, entry.sampledAt)) return 'Scheduler';
  return null;
}

Health metricHealth(double? v, double limit) {
  if (v == null) return Health.ok;
  if (v >= _critical) return Health.down;
  if (v >= limit) return Health.warn;
  return Health.ok;
}

MetricValue _percent(String label, double? v, double limit) => MetricValue(
  label: label,
  text: formatPercent(v),
  fraction: ((v ?? 0) / 100).clamp(0, 1),
  health: metricHealth(v, limit),
);

String modeLabel(ConnectionMode m) => switch (m) {
  ConnectionMode.ssh => 'SSH key',
  ConnectionMode.tailscale => 'Tailscale',
};

ResourceItem serverItem({
  required ServerConfig server,
  required ServerReading reading,
  required ServerWatch? watch,
  required Limits limits,
  DateTime? now,
}) {
  final snap = reading.snapshot;
  if (snap != null && reading.failure == null) {
    final r = snap.resources;
    final stopped = [
      for (final s in snap.services)
        if (s.stopped) s.name,
    ];
    final ram = r.ram, disk = r.disk;
    final reason = disk != null && disk >= limits.disk
        ? 'Disk ${formatPercent(disk)}'
        : ram != null && ram >= limits.ram
        ? 'RAM ${formatPercent(ram)}'
        : stopped.isNotEmpty
        ? '${stopped.first} mati'
        : null;
    return ResourceItem(
      kind: ResourceKind.server,
      id: server.id,
      workspaceId: server.workspaceId,
      name: server.name,
      subtitle: reason ?? modeLabel(server.mode),
      health: reason == null ? Health.ok : Health.warn,
      metrics: [
        _percent('CPU', r.cpu, cpuLimit),
        _percent('RAM', ram, limits.ram),
        _percent('Disk', disk, limits.disk),
      ],
      notes: [
        if ((snap.packages?.security ?? 0) > 0) SystemNote.security,
        if (snap.packages?.rebootRequired ?? false) SystemNote.reboot,
      ],
    );
  }

  // Unreachable: the last SSH data if this session has any, else the
  // watcher's last heartbeat.
  final r = snap?.resources;
  final last = watch?.last;
  final metrics = [
    _percent('CPU', r?.cpu ?? last?.cpu, cpuLimit),
    _percent('RAM', r?.ram ?? last?.ram, limits.ram),
    _percent('Disk', r?.disk ?? last?.disk, limits.disk),
  ];
  final seen = watch?.lastHeartbeatAt;
  final kind = reading.failure ?? ServerFailureKind.timeout;
  final age = snap == null || now == null
      ? ''
      : ', data ${formatAgo(snap.sampledAt, now)}';
  final (health, subtitle) = watch?.status == WatchStatus.down && seen != null
      ? (Health.down, 'Kontak terakhir ${formatClock(seen)}')
      : (
          switch (kind) {
            ServerFailureKind.timeout ||
            ServerFailureKind.hostKeyChanged => Health.down,
            _ => Health.warn,
          },
          '${failureLabel(kind)}$age',
        );
  return ResourceItem(
    kind: ResourceKind.server,
    id: server.id,
    workspaceId: server.workspaceId,
    name: server.name,
    subtitle: subtitle,
    health: health,
    metrics: metrics,
  );
}

/// Card subtitle for a failure.
String failureLabel(ServerFailureKind k) => switch (k) {
  ServerFailureKind.timeout => 'Tidak menjawab',
  ServerFailureKind.auth => 'Key belum terdaftar',
  ServerFailureKind.hostKeyChanged => 'Identitas server berubah',
  ServerFailureKind.noCollector => 'Collector belum terpasang',
  ServerFailureKind.noKey => 'HP belum punya key',
  ServerFailureKind.collectorError => 'Collector belum siap',
};

/// Short name of a failure, for titles and card subtitles.
String failureTitle(ServerFailureKind k) => switch (k) {
  ServerFailureKind.timeout => 'Server tidak menjawab',
  ServerFailureKind.auth => 'Key belum terdaftar',
  ServerFailureKind.hostKeyChanged => 'Identitas server berubah',
  ServerFailureKind.noCollector => 'Collector belum terpasang',
  ServerFailureKind.noKey => 'HP belum punya key',
  ServerFailureKind.collectorError => 'Collector belum siap',
};

ResourceItem appItem({
  required AppConfig app,
  required AppWatch? watch,
  required DateTime now,
  CollectorEntry? collector,
}) {
  final w = watch;
  final host = hostOf(app.url);
  if (w == null) {
    return ResourceItem(
      kind: ResourceKind.app,
      id: app.id,
      workspaceId: app.workspaceId,
      name: app.name,
      subtitle: '$host, belum dicek watcher',
      health: Health.ok,
      metrics: const [
        MetricValue(label: 'Respons', text: '–', fraction: 0),
        MetricValue(label: 'Uptime', text: '–', fraction: 0),
        MetricValue(label: 'SSL', text: '–', fraction: 0),
      ],
    );
  }

  final down = w.status == WatchStatus.down;
  final sslDays = w.sslExpiresAt?.difference(now).inDays;
  final sslWarn = sslDays != null && sslDays < sslWarnDays;
  final stopped = stoppedWorker(collector);
  final (health, subtitle) = down
      ? (Health.down, 'Tidak bisa diakses')
      : stopped != null
      ? (Health.warn, '$stopped berhenti')
      : sslWarn
      ? (
          Health.warn,
          sslDays <= 0 ? 'SSL sudah habis' : 'SSL $sslDays hari lagi',
        )
      : w.status == WatchStatus.warning
      ? (Health.warn, 'Perlu dicek')
      : (Health.ok, host);

  final ms = w.latencyMs;
  return ResourceItem(
    kind: ResourceKind.app,
    id: app.id,
    workspaceId: app.workspaceId,
    name: app.name,
    subtitle: subtitle,
    health: health,
    metrics: [
      MetricValue(
        label: 'Respons',
        text: down || ms == null ? '–' : '$ms ms',
        fraction: down || ms == null ? 0 : (ms / 1000).clamp(0, 1),
      ),
      MetricValue(
        label: 'Uptime',
        text: formatPercentFine(w.uptime24h),
        fraction: ((w.uptime24h ?? 0) / 100).clamp(0, 1),
        health: down ? Health.down : Health.ok,
      ),
      MetricValue(
        label: 'SSL',
        text: sslDays == null
            ? '–'
            : sslDays <= 0
            ? 'Habis'
            : '$sslDays hari',
        fraction: ((sslDays ?? 0) / 90).clamp(0, 1),
        health: sslDays == null
            ? Health.ok
            : sslDays <= 0
            ? Health.down
            : sslWarn
            ? Health.warn
            : Health.ok,
      ),
    ],
  );
}

/// Problems first; within the same health the given order is kept.
List<ResourceItem> sortByHealth(Iterable<ResourceItem> items) {
  final list = items.toList();
  final pos = {for (var i = 0; i < list.length; i++) list[i]: i};
  list.sort((a, b) {
    final h = a.health.rank.compareTo(b.health.rank);
    return h != 0 ? h : pos[a]!.compareTo(pos[b]!);
  });
  return list;
}
