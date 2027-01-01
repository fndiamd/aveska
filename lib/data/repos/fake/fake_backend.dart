import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/config.dart';
import '../../models/json.dart';
import '../../models/snapshot.dart';
import '../../models/watcher_misc.dart';
import '../../models/watcher_state.dart';
import '../../ssh/host_keys.dart';
import '../../watcher/watcher_client.dart';
import '../../watcher/watcher_link.dart';
import '../config_edits.dart';
import '../repos.dart';

/// Behaviour of the fake backend, used to show every screen state.
enum FakeScenario {
  /// Sample data from assets/fake.
  normal,

  /// No servers or apps yet.
  empty,

  /// Every request fails as if the phone were offline.
  offline,
}

/// Sample data in memory, read once from assets/fake/. The files have the
/// same shapes as contracts/: config.json, state.json, alerts.json,
/// `snapshots/{server id}.json` and `errors/{app}.json`. A sample server
/// without a snapshot file behaves as unreachable (timeout). Changes made
/// in the app live until it is closed.
class FakeBackend {
  FakeBackend({
    AssetBundle? bundle,
    this.scenario = FakeScenario.normal,
    this.latency = const Duration(milliseconds: 400),
    bool paired = true,
  }) : _bundle = bundle ?? rootBundle {
    if (!paired) watcherLink = null;
  }

  /// The moment the sample data was recorded (`now` in state.json).
  static final recordedAt = DateTime.fromMillisecondsSinceEpoch(
    1798109400 * 1000,
    isUtc: true,
  );

  static const _dir = 'assets/fake';

  /// Shown when a new server is "tested". Not a real key.
  static const sampleFingerprint = 'SHA256:CONTOH-SIDIK-JARI-SERVER';

  /// Host keys the user approved, by server id.
  final trusted = <String, HostKey>{};

  /// The sample watcher; null after "unpairing".
  WatcherLink? watcherLink = const WatcherLink(
    url: 'https://watcher.example.com',
    deviceId: 'd1',
    deviceName: 'HP contoh',
    revision: 7,
  );

  /// Push token sent to the sample watcher.
  String? pushToken;

  /// Test notifications asked for.
  int testNotifications = 0;

  final AssetBundle _bundle;
  FakeScenario scenario;
  Duration latency;

  MonitorConfig? _config;
  WatcherState? _state;
  List<Alert>? _alerts;
  final _snapshots = <String, Snapshot?>{};
  final _errors = <String, ErrorReport?>{};
  int _nextId = 1;

  Future<Json?> _file(String path) async {
    try {
      return jsonDecode(await _bundle.loadString('$_dir/$path')) as Json;
    } on FlutterError {
      return null;
    }
  }

  /// Simulated round trip: latency, then the offline check.
  Future<void> _trip() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (scenario == FakeScenario.offline) throw const OfflineFailure();
  }

  Future<MonitorConfig> _loadConfig() async {
    if (_config == null) {
      final c = MonitorConfig.fromJson((await _file('config.json'))!);
      _config = scenario == FakeScenario.empty
          ? c.copyWith(servers: const [], apps: const [])
          : c;
    }
    return _config!;
  }

  String newId(String prefix) => '$prefix-new${_nextId++}';

  Future<MonitorConfig> config() async {
    await _trip();
    return _loadConfig();
  }

  Future<void> updateConfig(
    MonitorConfig Function(MonitorConfig) change,
  ) async {
    await _trip();
    final c = await _loadConfig();
    _config = change(c).copyWith(revision: c.revision + 1);
  }

  Future<Snapshot> snapshot(String serverId) async {
    await _trip();
    return _snapshot(serverId);
  }

  Future<Snapshot> _snapshot(String serverId) async {
    if (!_snapshots.containsKey(serverId)) {
      if (serverId.contains('-new')) {
        // A server added in the app answers with a fresh, quiet snapshot.
        final name = (await _loadConfig()).server(serverId)?.name ?? serverId;
        _snapshots[serverId] = _newSnapshot(name);
      } else {
        final json = await _file('snapshots/$serverId.json');
        _snapshots[serverId] = json == null ? null : Snapshot.fromJson(json);
      }
    }
    final s = _snapshots[serverId];
    if (s == null) throw const ServerFailure(ServerFailureKind.timeout);
    return s;
  }

  /// Servers where the new key of a key change is "not registered yet".
  final Set<String> newKeyMissing = {};

  /// Every sample server, down ones too, accepts the new key unless listed
  /// in [newKeyMissing].
  Future<void> checkNewKey(ServerConfig server) async {
    await _trip();
    if (newKeyMissing.contains(server.id)) {
      throw const ServerFailure(ServerFailureKind.auth);
    }
  }

  Future<HostKey> fingerprint(ServerConfig server) async {
    await _trip();
    if (!server.id.contains('-new')) await _snapshot(server.id);
    return const HostKey(type: 'ssh-ed25519', fingerprint: sampleFingerprint);
  }

  Snapshot _newSnapshot(String name) => Snapshot(
    collector: '0.1.0',
    sampledAt: recordedAt,
    host: HostInfo(
      name: name,
      os: 'Ubuntu 24.04',
      arch: 'amd64',
      uptime: const Duration(days: 1),
    ),
    resources: const Resources(
      cpu: 18,
      iowait: 0.4,
      steal: 0,
      ram: 42,
      ramTotal: 2147483648,
      ramUsed: 901943132,
      swap: 0,
      disk: 35,
      diskTotal: 42949672960,
      diskUsed: 15032385536,
      inode: 8,
      netRx: 120000,
      netTx: 40000,
      load: [0.2, 0.18, 0.15],
    ),
    services: const [ServiceStatus(name: 'nginx', active: true)],
    security: const SecurityInfo(
      failedLogins24h: 0,
      topFailedIp: null,
      lastLogin: null,
    ),
    apps: const [],
  );

  Future<MetricHistory> history(
    String serverId,
    Metric metric,
    HistoryRange range,
  ) async {
    await _trip();
    final s = await _snapshot(serverId);
    final r = s.resources;
    final net = ((r.netRx ?? 0) + (r.netTx ?? 0)).toDouble();
    final end = switch (metric) {
      Metric.cpu => r.cpu,
      Metric.ram => r.ram,
      Metric.disk => r.disk,
      Metric.net => net,
    };
    final (count, step) = switch (range) {
      HistoryRange.hour => (12, const Duration(minutes: 5)),
      HistoryRange.day => (48, const Duration(minutes: 30)),
      HistoryRange.week => (84, const Duration(hours: 2)),
    };
    return MetricHistory(
      metric: metric.name,
      range: range.arg,
      unit: metric == Metric.net ? 'bytes_per_sec' : 'percent',
      step: step,
      points: _walk(
        seed: '$serverId${metric.name}${range.arg}'.hashCode,
        end: end ?? 0,
        count: count,
        step: step,
        steady: metric == Metric.disk,
        top: metric == Metric.net ? double.infinity : 100,
        last: s.sampledAt,
      ),
    );
  }

  /// A deterministic random walk ending at [end], so charts look plausible.
  static List<HistoryPoint> _walk({
    required int seed,
    required double end,
    required int count,
    required Duration step,
    required bool steady,
    required double top,
    required DateTime last,
  }) {
    final rnd = Random(seed);
    final spread = steady ? end * 0.01 : max(end * 0.15, 1.0);
    final values = <double>[end];
    var v = end;
    for (var i = 1; i < count; i++) {
      v +=
          (rnd.nextDouble() - (steady ? 0.6 : 0.5)) * spread * 2 +
          (steady ? 0 : (end * 0.85 - v) * 0.08);
      values.insert(0, v.clamp(0, top));
    }
    return [
      for (var i = 0; i < count; i++)
        HistoryPoint(
          t: last.subtract(step * (count - 1 - i)),
          avg: values[i],
          max: min(values[i] * 1.2, top),
        ),
    ];
  }

  Future<ErrorReport> errors(String app) async {
    await _trip();
    if (!_errors.containsKey(app)) {
      final json = await _file('errors/$app.json');
      _errors[app] = json == null ? null : ErrorReport.fromJson(json);
    }
    return _errors[app] ??
        ErrorReport(
          app: app,
          since: recordedAt.subtract(const Duration(days: 1)),
          groups: const [],
        );
  }

  Future<WatcherState> state() async {
    await _trip();
    return _state ??= WatcherState.fromJson((await _file('state.json'))!);
  }

  Future<AppHistory> appHistory(String appId, UptimeRange range) async {
    await _trip();
    final (count, step) = switch (range) {
      UptimeRange.day => (24, const Duration(hours: 1)),
      UptimeRange.week => (28, const Duration(hours: 6)),
      UptimeRange.month => (30, const Duration(days: 1)),
    };
    final rnd = Random('$appId${range.arg}'.hashCode);
    final end = recordedAt.subtract(
      Duration(
        seconds: recordedAt.millisecondsSinceEpoch ~/ 1000 % step.inSeconds,
      ),
    );
    return AppHistory(
      appId: appId,
      range: range.arg,
      step: step,
      points: [
        for (var i = 0; i < count; i++)
          AppHistoryPoint(
            t: end.subtract(step * (count - 1 - i)),
            uptime: rnd.nextInt(10) == 0 ? 90 + rnd.nextDouble() * 9 : 100,
            latencyMs: 150 + rnd.nextInt(80),
          ),
      ],
    );
  }

  Future<List<Alert>> alerts() async {
    await _trip();
    final config = await _loadConfig();
    final all = _alerts ??= AlertPage.fromJson((await _file('alerts.json'))!)
        .alerts;
    // Alerts for servers or apps removed from the app are hidden.
    return [
      for (final a in all)
        if (a.target.type == 'server'
            ? config.server(a.target.id) != null
            : config.app(a.target.id) != null)
          a,
    ];
  }

  Future<void> mute(String id, DateTime? until) async {
    await alerts();
    _alerts = [for (final a in _alerts!) a.id == id ? a.withMute(until) : a];
  }
}

class FakeWorkspaceRepo implements WorkspaceRepo {
  const FakeWorkspaceRepo(this.backend);

  final FakeBackend backend;

  @override
  String newId(String prefix) => backend.newId(prefix);

  @override
  Future<MonitorConfig> load() => backend.config();

  @override
  Future<void> saveWorkspace(Workspace workspace) =>
      backend.updateConfig((c) => c.withWorkspace(workspace));

  @override
  Future<void> deleteWorkspace(String id) =>
      backend.updateConfig((c) => c.withoutWorkspace(id));

  @override
  Future<void> saveServer(ServerConfig server) =>
      backend.updateConfig((c) => c.withServer(server));

  @override
  Future<void> deleteServer(String id) =>
      backend.updateConfig((c) => c.withoutServer(id));

  @override
  Future<void> saveApp(AppConfig app) =>
      backend.updateConfig((c) => c.withApp(app));

  @override
  Future<void> deleteApp(String id) =>
      backend.updateConfig((c) => c.withoutApp(id));

  @override
  Future<void> saveRules({
    Limits? limits,
    QuietHours? quiet,
    bool? telegram,
    Remind? remind,
  }) => backend.updateConfig(
    (c) => c.copyWith(
      limits: limits,
      quiet: quiet,
      telegram: telegram,
      remind: remind,
    ),
  );
}

class FakeServerRepo implements ServerRepo {
  const FakeServerRepo(this.backend);

  final FakeBackend backend;

  @override
  Future<Snapshot> snapshot(ServerConfig server) => backend.snapshot(server.id);

  @override
  Future<MetricHistory> history(
    ServerConfig server,
    Metric metric,
    HistoryRange range,
  ) => backend.history(server.id, metric, range);

  @override
  Future<ErrorReport> errors(ServerConfig server, String app) =>
      backend.errors(app);

  @override
  Future<HostKey> hostFingerprint(ServerConfig server) =>
      backend.fingerprint(server);

  @override
  Future<void> checkPendingKey(ServerConfig server) =>
      backend.checkNewKey(server);

  @override
  Future<void> trustHost(ServerConfig server, HostKey key) async =>
      backend.trusted[server.id] = key;
}

class FakeAppRepo implements AppRepo {
  const FakeAppRepo(this.backend);

  final FakeBackend backend;

  @override
  Future<WatcherState?> state() async =>
      backend.watcherLink == null ? null : backend.state();

  @override
  Future<AppHistory?> history(String appId, UptimeRange range) async =>
      backend.watcherLink == null ? null : backend.appHistory(appId, range);
}

class FakeAlertRepo implements AlertRepo {
  const FakeAlertRepo(this.backend, this.clock);

  final FakeBackend backend;
  final DateTime Function() clock;

  @override
  Future<AlertPage> list({String? before}) async => AlertPage(
    alerts: backend.watcherLink == null || before != null
        ? const []
        : await backend.alerts(),
    nextBefore: null,
  );

  @override
  Future<void> mute(String id, Duration duration) => backend.mute(
    id,
    duration == Duration.zero ? null : clock().add(duration),
  );
}

/// [WatcherRepo] on the sample watcher. Pairing accepts code 123456.
class FakeWatcherRepo implements WatcherRepo {
  const FakeWatcherRepo(this.backend);

  static const sampleCode = '123456';

  final FakeBackend backend;

  @override
  Future<WatcherLink?> link() async => backend.watcherLink;

  @override
  Future<PairOutcome> pair({
    required Uri base,
    required String code,
    required String deviceName,
  }) async {
    await backend._trip();
    if (code != sampleCode) {
      throw const WatcherFailure(
        WatcherFailureKind.unauthorized,
        'Kode salah atau sudah habis. Buat kode baru dengan sudo aveska-watcher pair.',
      );
    }
    backend.watcherLink = WatcherLink(
      url: base.toString(),
      deviceId: 'd2',
      deviceName: deviceName,
      revision: 1,
    );
    return PairOutcome.sent;
  }

  @override
  Future<void> useWatcherConfig() async =>
      backend.watcherLink = backend.watcherLink?.copyWith(needsChoice: false);

  @override
  Future<void> usePhoneConfig() async =>
      backend.watcherLink = backend.watcherLink?.copyWith(needsChoice: false);

  @override
  Future<void> unpair() async {
    backend.watcherLink = null;
    backend.pushToken = null;
  }

  @override
  Future<SyncResult> sync() async {
    final l = backend.watcherLink;
    if (l == null) return SyncResult.none;
    return l.needsChoice ? SyncResult.needsChoice : SyncResult.synced;
  }

  @override
  Future<ServerToken> serverToken(String serverId) async {
    await backend._trip();
    if (backend.watcherLink == null) {
      throw const WatcherFailure(WatcherFailureKind.notFound);
    }
    return ServerToken(serverId: serverId, token: 'vps_CONTOH-TOKEN-VPS');
  }

  @override
  Future<void> testNotification() async {
    await backend._trip();
    backend.testNotifications++;
  }

  @override
  Future<void> setPushToken(String? token) async {
    await backend._trip();
    backend.pushToken = token;
  }
}
