import 'json.dart';

/// Output of `aveska snapshot` over SSH. Shape: contracts/snapshot.json.
class Snapshot {
  const Snapshot({
    required this.collector,
    required this.sampledAt,
    required this.host,
    required this.resources,
    required this.services,
    required this.security,
    required this.apps,
    this.traffic,
    this.packages,
    this.reportsPackages = true,
  });

  factory Snapshot.fromJson(Json json) {
    checkVersion(json);
    return Snapshot(
      collector: json['collector'] as String,
      sampledAt: fromUnix(json['sampledAt']),
      host: HostInfo.fromJson(json['host'] as Json),
      resources: Resources.fromJson(json['resources'] as Json),
      services: listOf(json['services'], ServiceStatus.fromJson),
      security: json['security'] == null
          ? null
          : SecurityInfo.fromJson(json['security'] as Json),
      apps: listOf(json['apps'], CollectorApp.fromJson),
      traffic: json['traffic'] == null
          ? null
          : Traffic.fromJson(json['traffic'] as Json),
      packages: json['packages'] == null
          ? null
          : Packages.fromJson(json['packages'] as Json),
      reportsPackages: json.containsKey('packages'),
    );
  }

  final String collector;
  final DateTime sampledAt;
  final HostInfo host;
  final Resources resources;
  final List<ServiceStatus> services;
  final SecurityInfo? security;
  final List<CollectorApp> apps;

  /// Null when the collector reads no nginx access log.
  final Traffic? traffic;

  /// Null when the server has no apt or no check has worked yet.
  final Packages? packages;

  /// False for a collector from before Tahap 11, which sends no `packages`.
  final bool reportsPackages;
}

/// Pending package updates, from a simulated upgrade on the server.
class Packages {
  const Packages({
    required this.checkedAt,
    required this.listsUpdatedAt,
    required this.upgradable,
    required this.security,
    required this.securityNames,
    required this.rebootRequired,
    required this.rebootPackages,
  });

  factory Packages.fromJson(Json json) => Packages(
    checkedAt: fromUnix(json['checkedAt']),
    listsUpdatedAt: fromUnixOrNull(json['listsUpdatedAt']),
    upgradable: json['upgradable'] as int,
    security: json['security'] as int,
    securityNames: (json['securityNames'] as List<dynamic>).cast<String>(),
    rebootRequired: json['rebootRequired'] as bool,
    rebootPackages: (json['rebootPackages'] as List<dynamic>).cast<String>(),
  );

  final DateTime checkedAt;

  /// Null when the server never fetched its package lists, so zero updates
  /// says nothing.
  final DateTime? listsUpdatedAt;
  final int upgradable;
  final int security;

  /// At most 50 each.
  final List<String> securityNames;
  final bool rebootRequired;
  final List<String> rebootPackages;
}

class HostInfo {
  const HostInfo({
    required this.name,
    required this.os,
    required this.arch,
    required this.uptime,
  });

  factory HostInfo.fromJson(Json json) => HostInfo(
    name: json['name'] as String?,
    os: json['os'] as String?,
    arch: json['arch'] as String,
    uptime: json['uptimeSec'] == null
        ? null
        : Duration(seconds: json['uptimeSec'] as int),
  );

  /// Null when the collector could not read them.
  final String? name;
  final String? os;
  final String arch;
  final Duration? uptime;
}

class Resources {
  const Resources({
    required this.cpu,
    required this.iowait,
    required this.steal,
    required this.ram,
    required this.ramTotal,
    required this.ramUsed,
    required this.swap,
    required this.disk,
    required this.diskTotal,
    required this.diskUsed,
    required this.inode,
    required this.netRx,
    required this.netTx,
    required this.load,
  });

  factory Resources.fromJson(Json json) => Resources(
    cpu: toDoubleOrNull(json['cpu']),
    iowait: toDoubleOrNull(json['iowait']),
    steal: toDoubleOrNull(json['steal']),
    ram: toDoubleOrNull(json['ram']),
    ramTotal: json['ramTotal'] as int?,
    ramUsed: json['ramUsed'] as int?,
    swap: toDoubleOrNull(json['swap']),
    disk: toDoubleOrNull(json['disk']),
    diskTotal: json['diskTotal'] as int?,
    diskUsed: json['diskUsed'] as int?,
    inode: toDoubleOrNull(json['inode']),
    netRx: toDoubleOrNull(json['netRx']),
    netTx: toDoubleOrNull(json['netTx']),
    load: (json['load'] as List<dynamic>?)?.map(toDouble).toList(),
  );

  /// Percentages, 0–100. Null when the collector could not read them.
  final double? cpu;
  final double? iowait;
  final double? steal;
  final double? ram;
  final double? swap;
  final double? disk;
  final double? inode;

  /// Bytes.
  final int? ramTotal;
  final int? ramUsed;
  final int? diskTotal;
  final int? diskUsed;

  /// Bytes per second, averaged over the sample.
  final double? netRx;
  final double? netTx;

  /// 1, 5 and 15 minute load averages.
  final List<double>? load;
}

class ServiceStatus {
  const ServiceStatus({required this.name, required this.active});

  factory ServiceStatus.fromJson(Json json) => ServiceStatus(
    name: json['name'] as String,
    active: json['active'] as bool?,
  );

  final String name;

  /// Null when systemd could not be asked.
  final bool? active;

  bool get stopped => active == false;
}

class SecurityInfo {
  const SecurityInfo({
    required this.failedLogins24h,
    required this.topFailedIp,
    required this.lastLogin,
  });

  factory SecurityInfo.fromJson(Json json) => SecurityInfo(
    failedLogins24h: json['failedLogins24h'] as int?,
    topFailedIp: json['topFailedIp'] as String?,
    lastLogin: json['lastLogin'] == null
        ? null
        : LoginInfo.fromJson(json['lastLogin'] as Json),
  );

  /// Null when the collector cannot read journald.
  final int? failedLogins24h;
  final String? topFailedIp;
  final LoginInfo? lastLogin;
}

class LoginInfo {
  const LoginInfo({required this.at, required this.user, required this.ip});

  factory LoginInfo.fromJson(Json json) => LoginInfo(
    at: fromUnix(json['at']),
    user: json['user'] as String,
    ip: json['ip'] as String,
  );

  final DateTime at;
  final String user;
  final String ip;
}

/// An app the collector knows about on this server (from its config).
class CollectorApp {
  const CollectorApp({
    required this.name,
    required this.type,
    required this.queueSeenAt,
    required this.schedulerSeenAt,
    required this.errors24h,
  });

  factory CollectorApp.fromJson(Json json) => CollectorApp(
    name: json['name'] as String,
    type: json['type'] as String?,
    queueSeenAt: fromUnixOrNull(json['queueSeenAt']),
    schedulerSeenAt: fromUnixOrNull(json['schedulerSeenAt']),
    errors24h: json['errors24h'] as int?,
  );

  final String name;
  final String? type;
  final DateTime? queueSeenAt;
  final DateTime? schedulerSeenAt;
  final int? errors24h;
}

/// Requests in the nginx access logs over the last hour.
class Traffic {
  const Traffic({
    required this.requests1h,
    required this.status,
    required this.topIps,
    required this.topPaths,
  });

  factory Traffic.fromJson(Json json) {
    final st = json['status'] as Json;
    return Traffic(
      requests1h: json['requests1h'] as int,
      status: {
        for (final k in ['2xx', '3xx', '4xx', '5xx']) k: st[k] as int? ?? 0,
      },
      topIps: [
        for (final e in json['topIps'] as List<dynamic>)
          (key: (e as Json)['ip'] as String, count: e['count'] as int),
      ],
      topPaths: [
        for (final e in json['topPaths'] as List<dynamic>)
          (key: (e as Json)['path'] as String, count: e['count'] as int),
      ],
    );
  }

  final int requests1h;

  /// Responses per status class: "2xx", "3xx", "4xx", "5xx".
  final Map<String, int> status;

  /// At most 5 each, most requests first. Paths have no query string.
  final List<({String key, int count})> topIps;
  final List<({String key, int count})> topPaths;
}
