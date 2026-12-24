import 'json.dart';

/// Models for the remaining contract files. Each class name matches the file
/// in contracts/ it reads.

/// `history <metric> <range>`. Shape: contracts/history.json.
class MetricHistory {
  const MetricHistory({
    required this.metric,
    required this.range,
    required this.unit,
    required this.step,
    required this.points,
  });

  factory MetricHistory.fromJson(Json json) {
    checkVersion(json);
    return MetricHistory(
      metric: json['metric'] as String,
      range: json['range'] as String,
      unit: json['unit'] as String,
      step: Duration(seconds: json['stepSec'] as int),
      points: listOf(json['points'], HistoryPoint.fromJson),
    );
  }

  final String metric;
  final String range;
  final String unit;
  final Duration step;
  final List<HistoryPoint> points;
}

class HistoryPoint {
  const HistoryPoint({required this.t, required this.avg, required this.max});

  factory HistoryPoint.fromJson(Json json) => HistoryPoint(
    t: fromUnix(json['t']),
    avg: toDoubleOrNull(json['avg']),
    max: toDoubleOrNull(json['max']),
  );

  final DateTime t;
  final double? avg;
  final double? max;
}

/// `GET /v1/apps/{id}/history`. Shape: contracts/app-history.json.
class AppHistory {
  const AppHistory({
    required this.appId,
    required this.range,
    required this.step,
    required this.points,
  });

  factory AppHistory.fromJson(Json json) {
    checkVersion(json);
    return AppHistory(
      appId: json['appId'] as String,
      range: json['range'] as String,
      step: Duration(seconds: json['stepSec'] as int),
      points: listOf(json['points'], AppHistoryPoint.fromJson),
    );
  }

  final String appId;
  final String range;
  final Duration step;
  final List<AppHistoryPoint> points;
}

class AppHistoryPoint {
  const AppHistoryPoint({
    required this.t,
    required this.uptime,
    required this.latencyMs,
  });

  factory AppHistoryPoint.fromJson(Json json) => AppHistoryPoint(
    t: fromUnix(json['t']),
    uptime: toDoubleOrNull(json['uptime']),
    latencyMs: json['latencyMs'] as int?,
  );

  final DateTime t;
  final double? uptime;
  final int? latencyMs;
}

enum AlertSeverity {
  critical,
  high,
  warning;

  static AlertSeverity parse(String v) => switch (v) {
    'critical' => critical,
    'high' => high,
    'warning' => warning,
    _ => throw ContractException('tingkat alert tidak dikenal: $v'),
  };
}

enum AlertStatus {
  pending,
  firing,
  resolved;

  static AlertStatus parse(String v) => switch (v) {
    'pending' => pending,
    'firing' => firing,
    'resolved' => resolved,
    _ => throw ContractException('status alert tidak dikenal: $v'),
  };
}

/// `GET /v1/alerts`. Shape: contracts/alerts.json.
class AlertPage {
  const AlertPage({required this.alerts, required this.nextBefore});

  factory AlertPage.fromJson(Json json) {
    checkVersion(json);
    return AlertPage(
      alerts: listOf(json['alerts'], Alert.fromJson),
      nextBefore: json['nextBefore'] as String?,
    );
  }

  final List<Alert> alerts;
  final String? nextBefore;
}

class Alert {
  const Alert({
    required this.id,
    required this.rule,
    required this.severity,
    required this.status,
    required this.target,
    required this.title,
    required this.body,
    required this.startedAt,
    required this.resolvedAt,
    required this.mutedUntil,
  });

  factory Alert.fromJson(Json json) => Alert(
    id: json['id'] as String,
    rule: json['rule'] as String,
    severity: AlertSeverity.parse(json['severity'] as String),
    status: AlertStatus.parse(json['status'] as String),
    target: AlertTarget.fromJson(json['target'] as Json),
    title: json['title'] as String,
    body: json['body'] as String,
    startedAt: fromUnix(json['startedAt']),
    resolvedAt: fromUnixOrNull(json['resolvedAt']),
    mutedUntil: fromUnixOrNull(json['mutedUntil']),
  );

  final String id;
  final String rule;
  final AlertSeverity severity;
  final AlertStatus status;
  final AlertTarget target;
  final String title;
  final String body;
  final DateTime startedAt;
  final DateTime? resolvedAt;
  final DateTime? mutedUntil;

  Alert withMute(DateTime? until) => Alert(
    id: id,
    rule: rule,
    severity: severity,
    status: status,
    target: target,
    title: title,
    body: body,
    startedAt: startedAt,
    resolvedAt: resolvedAt,
    mutedUntil: until,
  );
}

class AlertTarget {
  const AlertTarget({required this.type, required this.id});

  factory AlertTarget.fromJson(Json json) =>
      AlertTarget(type: json['type'] as String, id: json['id'] as String);

  /// `server` or `app`.
  final String type;
  final String id;
}

/// `errors <app>`. Shape: contracts/errors.json.
class ErrorReport {
  const ErrorReport({
    required this.app,
    required this.since,
    required this.groups,
  });

  factory ErrorReport.fromJson(Json json) {
    checkVersion(json);
    return ErrorReport(
      app: json['app'] as String,
      since: fromUnix(json['since']),
      groups: listOf(json['groups'], ErrorGroup.fromJson),
    );
  }

  final String app;
  final DateTime since;
  final List<ErrorGroup> groups;
}

class ErrorGroup {
  const ErrorGroup({
    required this.fingerprint,
    required this.type,
    required this.message,
    required this.location,
    required this.count,
    required this.firstAt,
    required this.lastAt,
  });

  factory ErrorGroup.fromJson(Json json) => ErrorGroup(
    fingerprint: json['fingerprint'] as String,
    type: json['type'] as String,
    message: json['message'] as String,
    location: json['location'] as String?,
    count: json['count'] as int,
    firstAt: fromUnix(json['firstAt']),
    lastAt: fromUnix(json['lastAt']),
  );

  final String fingerprint;
  final String type;
  final String message;
  final String? location;
  final int count;
  final DateTime firstAt;
  final DateTime lastAt;
}

/// `POST /v1/events`, sent by the collector. Shape: contracts/events.json.
class EventBatch {
  const EventBatch({required this.events});

  factory EventBatch.fromJson(Json json) {
    checkVersion(json);
    return EventBatch(events: listOf(json['events'], CollectorEvent.fromJson));
  }

  final List<CollectorEvent> events;
}

class CollectorEvent {
  const CollectorEvent({
    required this.id,
    required this.type,
    required this.at,
    required this.data,
  });

  factory CollectorEvent.fromJson(Json json) => CollectorEvent(
    id: json['id'] as String,
    type: json['type'] as String,
    at: fromUnix(json['at']),
    data: (json['data'] as Json?) ?? const {},
  );

  final String id;
  final String type;
  final DateTime at;
  final Json data;
}

/// `POST /v1/heartbeat`, sent by the collector. Shape: contracts/heartbeat.json.
class Heartbeat {
  const Heartbeat({
    required this.collector,
    required this.sampledAt,
    required this.cpu,
    required this.ram,
    required this.disk,
    required this.inactiveServices,
  });

  factory Heartbeat.fromJson(Json json) {
    checkVersion(json);
    final r = json['resources'] as Json;
    return Heartbeat(
      collector: json['collector'] as String,
      sampledAt: fromUnix(json['sampledAt']),
      cpu: toDoubleOrNull(r['cpu']),
      ram: toDoubleOrNull(r['ram']),
      disk: toDoubleOrNull(r['disk']),
      inactiveServices: [
        for (final s in json['services'] as List<dynamic>)
          if ((s as Json)['active'] == false) s['name'] as String,
      ],
    );
  }

  final String collector;
  final DateTime sampledAt;
  final double? cpu;
  final double? ram;
  final double? disk;
  final List<String> inactiveServices;
}

/// `version` query. Shape: contracts/version.json.
class CollectorVersion {
  const CollectorVersion({required this.collector});

  factory CollectorVersion.fromJson(Json json) {
    checkVersion(json);
    return CollectorVersion(collector: json['collector'] as String);
  }

  final String collector;
}

/// `POST /v1/pair` response. Shape: contracts/pair.json → `response`.
class PairResult {
  const PairResult({required this.deviceId, required this.token});

  factory PairResult.fromJson(Json json) {
    checkVersion(json);
    return PairResult(
      deviceId: json['deviceId'] as String,
      token: json['token'] as String,
    );
  }

  final String deviceId;
  final String token;
}

/// `POST /v1/servers/{id}/token`. Shape: contracts/server-token.json. The
/// token is shown once with the `aveska watcher add` command.
class ServerToken {
  const ServerToken({required this.serverId, required this.token});

  factory ServerToken.fromJson(Json json) {
    checkVersion(json);
    return ServerToken(
      serverId: json['serverId'] as String,
      token: json['token'] as String,
    );
  }

  final String serverId;
  final String token;
}
