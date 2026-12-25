import '../models/json.dart';

/// This phone's tie to its watcher. The phone token is kept apart in secure
/// storage; everything here may sit in the local database.
class WatcherLink {
  const WatcherLink({
    required this.url,
    required this.deviceId,
    required this.deviceName,
    this.revision = 0,
    this.dirty = false,
    this.needsChoice = false,
    this.revoked = false,
    this.syncedAt,
  });

  factory WatcherLink.fromJson(Json json) => WatcherLink(
    url: json['url'] as String,
    deviceId: json['deviceId'] as String,
    deviceName: json['deviceName'] as String,
    revision: json['revision'] as int? ?? 0,
    dirty: json['dirty'] as bool? ?? false,
    needsChoice: json['needsChoice'] as bool? ?? false,
    revoked: json['revoked'] as bool? ?? false,
    syncedAt: fromUnixOrNull(json['syncedAt']),
  );

  /// The watcher's address, such as `https://watcher.example.com`.
  final String url;

  /// `d` and a number, as `sudo aveska-watcher devices` lists it.
  final String deviceId;
  final String deviceName;

  /// The watcher's config revision the local config is based on.
  final int revision;

  /// The local config has changes the watcher has not got yet.
  final bool dirty;

  /// The phone and the watcher hold different configs and the user must
  /// pick one.
  final bool needsChoice;

  /// The watcher rejected the phone token: it was revoked.
  final bool revoked;

  /// Last time the config matched the watcher's.
  final DateTime? syncedAt;

  Uri get base => Uri.parse(url);

  WatcherLink copyWith({
    int? revision,
    bool? dirty,
    bool? needsChoice,
    bool? revoked,
    DateTime? syncedAt,
  }) => WatcherLink(
    url: url,
    deviceId: deviceId,
    deviceName: deviceName,
    revision: revision ?? this.revision,
    dirty: dirty ?? this.dirty,
    needsChoice: needsChoice ?? this.needsChoice,
    revoked: revoked ?? this.revoked,
    syncedAt: syncedAt ?? this.syncedAt,
  );

  Json toJson() => {
    'url': url,
    'deviceId': deviceId,
    'deviceName': deviceName,
    'revision': revision,
    'dirty': dirty,
    'needsChoice': needsChoice,
    'revoked': revoked,
    if (syncedAt != null)
      'syncedAt': syncedAt!.toUtc().millisecondsSinceEpoch ~/ 1000,
  };
}

/// What happened right after pairing.
enum PairOutcome {
  /// The watcher had no config; the phone's was sent.
  sent,

  /// The phone had nothing yet; the watcher's config was taken.
  restored,

  /// Both hold a config; the user picks one.
  needsChoice,
}

/// Result of one config sync.
enum SyncResult {
  /// No watcher is paired.
  none,
  synced,

  /// The user must pick between the phone's and the watcher's config.
  needsChoice,
  unreachable,
  revoked,
}
