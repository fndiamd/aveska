import 'json.dart';

/// Where a tapped push notification leads. Shape: the `data` map of
/// contracts/push.json; every value is a string, empty when absent.
class PushTarget {
  const PushTarget({
    required this.level,
    this.alertId,
    this.targetType,
    this.targetId,
  });

  factory PushTarget.fromData(Map<String, dynamic> data) {
    String? text(String k) {
      final v = data[k];
      return v is String && v.isNotEmpty ? v : null;
    }

    return PushTarget(
      level: text('level') ?? '',
      alertId: text('alertId'),
      targetType: text('targetType'),
      targetId: text('targetId'),
    );
  }

  /// Reads the example message in contracts/push.json.
  factory PushTarget.fromContract(Json json) => PushTarget.fromData(
    ((json['message'] as Json)['data'] as Map).cast<String, dynamic>(),
  );

  /// `critical`, `warning`, `resolved`, `summary`, or `test`.
  final String level;
  final String? alertId;
  final String? targetType;
  final String? targetId;

  /// The screen to open: the alert's server or app, or the alert list.
  String get route {
    final id = targetId;
    if (alertId == null || id == null || !_idPattern.hasMatch(id)) {
      return '/alerts';
    }
    return switch (targetType) {
      'server' => '/server/$id',
      'app' => '/app/$id',
      _ => '/alerts',
    };
  }

  static final _idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$');
}
