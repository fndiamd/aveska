import 'json.dart';

/// The user's monitoring setup. Shape: contracts/config.json, synced to the
/// watcher through `PUT /v1/config`. Host keys and private keys never live
/// here.
class MonitorConfig {
  const MonitorConfig({
    required this.revision,
    required this.timezone,
    required this.quiet,
    required this.limits,
    required this.workspaces,
    required this.servers,
    required this.apps,
    this.telegram = true,
    this.remind = const Remind(),
  });

  factory MonitorConfig.fromJson(Json json) {
    checkVersion(json);
    return MonitorConfig(
      revision: json['revision'] as int,
      timezone: json['timezone'] as String,
      quiet: QuietHours.fromJson(json['quiet'] as Json),
      limits: Limits.fromJson(json['limits'] as Json),
      workspaces: listOf(json['workspaces'], Workspace.fromJson),
      servers: listOf(json['servers'], ServerConfig.fromJson),
      apps: listOf(json['apps'], AppConfig.fromJson),
      telegram: (json['notify'] as Json?)?['telegram'] as bool? ?? true,
      remind: Remind.fromJson(json['remind'] as Json?),
    );
  }

  final int revision;
  final String timezone;
  final QuietHours quiet;
  final Limits limits;
  final List<Workspace> workspaces;
  final List<ServerConfig> servers;
  final List<AppConfig> apps;

  /// `notify.telegram`: true sends every alert to Telegram as well as push,
  /// false uses Telegram only when push did not get through.
  final bool telegram;

  /// Daily reminder of warnings that are still active, sent by the watcher.
  final Remind remind;

  MonitorConfig copyWith({
    int? revision,
    QuietHours? quiet,
    Limits? limits,
    List<Workspace>? workspaces,
    List<ServerConfig>? servers,
    List<AppConfig>? apps,
    bool? telegram,
    Remind? remind,
  }) => MonitorConfig(
    revision: revision ?? this.revision,
    timezone: timezone,
    quiet: quiet ?? this.quiet,
    limits: limits ?? this.limits,
    workspaces: workspaces ?? this.workspaces,
    servers: servers ?? this.servers,
    apps: apps ?? this.apps,
    telegram: telegram ?? this.telegram,
    remind: remind ?? this.remind,
  );

  Json toJson() => {
    'v': contractVersion,
    'revision': revision,
    'timezone': timezone,
    'quiet': quiet.toJson(),
    'notify': {'telegram': telegram},
    'remind': remind.toJson(),
    'limits': limits.toJson(),
    'workspaces': [for (final w in workspaces) w.toJson()],
    'servers': [for (final s in servers) s.toJson()],
    'apps': [for (final a in apps) a.toJson()],
  };

  Workspace? workspace(String id) => _find(workspaces, (w) => w.id == id);

  ServerConfig? server(String id) => _find(servers, (s) => s.id == id);

  AppConfig? app(String id) => _find(apps, (a) => a.id == id);
}

class QuietHours {
  const QuietHours({
    required this.enabled,
    required this.from,
    required this.to,
    required this.workspaceIds,
  });

  factory QuietHours.fromJson(Json json) => QuietHours(
    enabled: json['enabled'] as bool,
    from: json['from'] as String,
    to: json['to'] as String,
    workspaceIds: (json['workspaceIds'] as List<dynamic>).cast<String>(),
  );

  final bool enabled;

  /// "HH:mm" in [MonitorConfig.timezone].
  final String from;
  final String to;
  final List<String> workspaceIds;

  Json toJson() => {
    'enabled': enabled,
    'from': from,
    'to': to,
    'workspaceIds': workspaceIds,
  };

  QuietHours copyWith({
    bool? enabled,
    String? from,
    String? to,
    List<String>? workspaceIds,
  }) => QuietHours(
    enabled: enabled ?? this.enabled,
    from: from ?? this.from,
    to: to ?? this.to,
    workspaceIds: workspaceIds ?? this.workspaceIds,
  );
}

class Remind {
  const Remind({this.daily = true, this.at = '09:00'});

  /// Null for a config saved before Tahap 12, which gets the defaults.
  factory Remind.fromJson(Json? json) => Remind(
    daily: json?['daily'] as bool? ?? true,
    at: json?['at'] as String? ?? '09:00',
  );

  final bool daily;

  /// "HH:mm" in [MonitorConfig.timezone].
  final String at;

  Json toJson() => {'daily': daily, 'at': at};

  Remind copyWith({bool? daily, String? at}) =>
      Remind(daily: daily ?? this.daily, at: at ?? this.at);
}

class Limits {
  const Limits({required this.ram, required this.disk});

  factory Limits.fromJson(Json json) =>
      Limits(ram: toDouble(json['ram']), disk: toDouble(json['disk']));

  /// Alert thresholds in percent.
  final double ram;
  final double disk;

  Json toJson() => {'ram': _num(ram), 'disk': _num(disk)};

  Limits copyWith({double? ram, double? disk}) =>
      Limits(ram: ram ?? this.ram, disk: disk ?? this.disk);
}

class Workspace {
  const Workspace({required this.id, required this.name});

  factory Workspace.fromJson(Json json) =>
      Workspace(id: json['id'] as String, name: json['name'] as String);

  final String id;
  final String name;

  Json toJson() => {'id': id, 'name': name};
}

enum ConnectionMode {
  ssh,
  tailscale;

  static ConnectionMode parse(String v) => switch (v) {
    'ssh' => ssh,
    'tailscale' => tailscale,
    _ => throw ContractException('mode koneksi tidak dikenal: $v'),
  };
}

class ServerConfig {
  const ServerConfig({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.mode,
    required this.host,
    required this.port,
    required this.user,
  });

  factory ServerConfig.fromJson(Json json) => ServerConfig(
    id: json['id'] as String,
    workspaceId: json['workspaceId'] as String,
    name: json['name'] as String,
    mode: ConnectionMode.parse(json['mode'] as String),
    host: json['host'] as String,
    port: json['port'] as int,
    user: json['user'] as String,
  );

  final String id;
  final String workspaceId;
  final String name;
  final ConnectionMode mode;
  final String host;
  final int port;
  final String user;

  Json toJson() => {
    'id': id,
    'workspaceId': workspaceId,
    'name': name,
    'mode': mode.name,
    'host': host,
    'port': port,
    'user': user,
  };

  ServerConfig copyWith({
    String? workspaceId,
    String? name,
    ConnectionMode? mode,
    String? host,
    int? port,
    String? user,
  }) => ServerConfig(
    id: id,
    workspaceId: workspaceId ?? this.workspaceId,
    name: name ?? this.name,
    mode: mode ?? this.mode,
    host: host ?? this.host,
    port: port ?? this.port,
    user: user ?? this.user,
  );
}

class AppConfig {
  const AppConfig({
    required this.id,
    required this.workspaceId,
    required this.serverId,
    required this.collectorApp,
    required this.name,
    required this.url,
    required this.healthPath,
  });

  factory AppConfig.fromJson(Json json) => AppConfig(
    id: json['id'] as String,
    workspaceId: json['workspaceId'] as String,
    serverId: json['serverId'] as String?,
    collectorApp: json['collectorApp'] as String?,
    name: json['name'] as String,
    url: json['url'] as String,
    healthPath: json['healthPath'] as String,
  );

  final String id;
  final String workspaceId;

  /// The VPS this app runs on, if it is monitored too.
  final String? serverId;

  /// App name in the collector's config, linking errors, queue and scheduler.
  final String? collectorApp;
  final String name;
  final String url;
  final String healthPath;

  Json toJson() => {
    'id': id,
    'workspaceId': workspaceId,
    'serverId': serverId,
    'collectorApp': collectorApp,
    'name': name,
    'url': url,
    'healthPath': healthPath,
  };

  /// Copy with the given fields. [serverId] and [collectorApp] are always
  /// taken as given, since null is a valid value for both.
  AppConfig copyWith({
    String? workspaceId,
    required String? serverId,
    required String? collectorApp,
    String? name,
    String? url,
    String? healthPath,
  }) => AppConfig(
    id: id,
    workspaceId: workspaceId ?? this.workspaceId,
    serverId: serverId,
    collectorApp: collectorApp,
    name: name ?? this.name,
    url: url ?? this.url,
    healthPath: healthPath ?? this.healthPath,
  );
}

/// Whole numbers as int, so 90.0 is written as 90 like the contract.
num _num(double v) => v == v.roundToDouble() ? v.toInt() : v;

T? _find<T>(List<T> list, bool Function(T) test) {
  for (final x in list) {
    if (test(x)) return x;
  }
  return null;
}
