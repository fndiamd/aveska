import 'json.dart';

/// Status as judged by the watcher. Contract values: `ok`, `warning`, `down`.
enum WatchStatus {
  ok,
  warning,
  down;

  static WatchStatus parse(String v) => switch (v) {
    'ok' => ok,
    'warning' => warning,
    'down' => down,
    _ => throw ContractException('status tidak dikenal: $v'),
  };
}

/// `GET /v1/state`. Shape: contracts/state.json.
class WatcherState {
  const WatcherState({
    required this.now,
    required this.servers,
    required this.apps,
    this.cached = false,
  });

  factory WatcherState.fromJson(Json json, {bool cached = false}) {
    checkVersion(json);
    return WatcherState(
      now: fromUnix(json['now']),
      servers: listOf(json['servers'], ServerWatch.fromJson),
      apps: listOf(json['apps'], AppWatch.fromJson),
      cached: cached,
    );
  }

  /// The watcher's clock when it answered.
  final DateTime now;

  /// The watcher could not be reached; this is the last state received.
  final bool cached;
  final List<ServerWatch> servers;
  final List<AppWatch> apps;

  ServerWatch? server(String id) {
    for (final s in servers) {
      if (s.id == id) return s;
    }
    return null;
  }

  AppWatch? app(String id) {
    for (final a in apps) {
      if (a.id == id) return a;
    }
    return null;
  }
}

class ServerWatch {
  const ServerWatch({
    required this.id,
    required this.status,
    required this.lastHeartbeatAt,
    required this.last,
  });

  factory ServerWatch.fromJson(Json json) => ServerWatch(
    id: json['id'] as String,
    status: WatchStatus.parse(json['status'] as String),
    lastHeartbeatAt: fromUnixOrNull(json['lastHeartbeatAt']),
    last: json['last'] == null
        ? null
        : LastResources.fromJson(json['last'] as Json),
  );

  final String id;
  final WatchStatus status;
  final DateTime? lastHeartbeatAt;
  final LastResources? last;
}

class LastResources {
  const LastResources({required this.cpu, required this.ram, this.disk});

  factory LastResources.fromJson(Json json) => LastResources(
    cpu: toDoubleOrNull(json['cpu']),
    ram: toDoubleOrNull(json['ram']),
    disk: toDoubleOrNull(json['disk']),
  );

  final double? cpu;
  final double? ram;
  final double? disk;
}

class AppWatch {
  const AppWatch({
    required this.id,
    required this.status,
    required this.checkedAt,
    required this.httpStatus,
    required this.latencyMs,
    required this.uptime24h,
    required this.sslExpiresAt,
    required this.error,
  });

  factory AppWatch.fromJson(Json json) => AppWatch(
    id: json['id'] as String,
    status: WatchStatus.parse(json['status'] as String),
    checkedAt: fromUnixOrNull(json['checkedAt']),
    httpStatus: json['httpStatus'] as int?,
    latencyMs: json['latencyMs'] as int?,
    uptime24h: toDoubleOrNull(json['uptime24h']),
    sslExpiresAt: fromUnixOrNull(json['sslExpiresAt']),
    error: json['error'] as String?,
  );

  final String id;
  final WatchStatus status;
  final DateTime? checkedAt;
  final int? httpStatus;
  final int? latencyMs;
  final double? uptime24h;
  final DateTime? sslExpiresAt;
  final String? error;
}
