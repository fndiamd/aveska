import '../models/config.dart';
import '../models/snapshot.dart';
import '../models/watcher_misc.dart';
import '../models/watcher_state.dart';
import '../ssh/host_keys.dart';
import '../watcher/watcher_client.dart';
import '../watcher/watcher_link.dart';

/// Screens only know these interfaces. Tahap 5 uses the fakes in `fake/`;
/// later stages swap in SSH, local database and watcher implementations.

abstract interface class WorkspaceRepo {
  /// A new id for a workspace ("w"), server ("s"), or app ("a").
  String newId(String prefix);

  /// Workspaces, servers, apps and alert rules.
  Future<MonitorConfig> load();

  Future<void> saveWorkspace(Workspace workspace);

  /// Also removes the workspace's servers and apps from the app. Nothing
  /// changes on the servers themselves.
  Future<void> deleteWorkspace(String id);

  Future<void> saveServer(ServerConfig server);

  /// Removes the server from the app only; apps on it keep running checks
  /// from the watcher and lose the link.
  Future<void> deleteServer(String id);

  Future<void> saveApp(AppConfig app);

  Future<void> deleteApp(String id);

  Future<void> saveRules({
    Limits? limits,
    QuietHours? quiet,
    bool? telegram,
    Remind? remind,
  });
}

/// Metrics for `history <metric> <range>`.
enum Metric {
  cpu('CPU'),
  ram('RAM'),
  disk('Disk'),
  net('Jaringan');

  const Metric(this.label);

  final String label;
}

enum HistoryRange {
  hour('1h', '1 jam', Duration(hours: 1)),
  day('24h', '24 jam', Duration(days: 1)),
  week('7d', '7 hari', Duration(days: 7));

  const HistoryRange(this.arg, this.label, this.length);

  /// Value sent to the collector.
  final String arg;
  final String label;
  final Duration length;
}

abstract interface class ServerRepo {
  /// Runs `snapshot` on the server. Throws [ServerFailure] when the server
  /// cannot be read, or [OfflineFailure] when the phone has no network.
  Future<Snapshot> snapshot(ServerConfig server);

  Future<MetricHistory> history(
    ServerConfig server,
    Metric metric,
    HistoryRange range,
  );

  /// `errors <app>` for an app name known to the collector.
  Future<ErrorReport> errors(ServerConfig server, String app);

  /// Connects once, accepting whatever host key the server shows, checks
  /// that the phone's key and the collector work, and returns that host key
  /// for the user to compare before saving. Nothing is trusted yet.
  Future<HostKey> hostFingerprint(ServerConfig server);

  /// Signs in to [server] with the pending key of a key change and runs
  /// `version`, checking the host key against the pinned one. Throws
  /// [ServerFailure]; [ServerFailureKind.auth] means the new key is not
  /// registered there yet.
  Future<void> checkPendingKey(ServerConfig server);

  /// Pins [key] for [server]: from now on any other host key blocks every
  /// query. Called only after the user compared the fingerprint.
  Future<void> trustHost(ServerConfig server, HostKey key);
}

/// Connection housekeeping that screens trigger but do not need to know
/// about. Null in sample-data mode.
abstract interface class ConnectionControl {
  /// Drops the waits between retries, for a refresh the user asked for.
  void retryNow();

  /// Closes every SSH connection, for when the app goes to the background.
  Future<void> closeAll();
}

abstract interface class AppRepo {
  /// Latest watcher judgement for all servers and apps, or null when no
  /// watcher is paired. When the watcher cannot be reached, the last state
  /// received is returned with [WatcherState.cached] set, so SSH data still
  /// loads.
  Future<WatcherState?> state();

  /// Uptime and response time of an app, or null without a watcher.
  /// Throws [WatcherFailure].
  Future<AppHistory?> history(String appId, UptimeRange range);
}

abstract interface class AlertRepo {
  /// One page, newest first; [before] is the previous page's
  /// [AlertPage.nextBefore]. Empty without a watcher. Throws
  /// [WatcherFailure].
  Future<AlertPage> list({String? before});

  /// Mutes for [duration]; [Duration.zero] unmutes. Throws [WatcherFailure];
  /// [WatcherFailureKind.conflict] means the alert already recovered.
  Future<void> mute(String id, Duration duration);
}

/// The paired watcher: pairing, config sync, VPS tokens, and push.
abstract interface class WatcherRepo {
  /// Null when no watcher is paired.
  Future<WatcherLink?> link();

  /// Pairs with the code from `sudo aveska-watcher pair` and syncs the
  /// config. Throws [WatcherFailure].
  Future<PairOutcome> pair({
    required Uri base,
    required String code,
    required String deviceName,
  });

  /// Replaces the phone's config with the watcher's.
  Future<void> useWatcherConfig();

  /// Overwrites the watcher's config with the phone's.
  Future<void> usePhoneConfig();

  /// Forgets the watcher. The local config stays.
  Future<void> unpair();

  /// Sends pending changes, or takes a newer config from the watcher.
  /// Never throws.
  Future<SyncResult> sync();

  /// A new VPS token, shown once. Throws [WatcherFailure].
  Future<ServerToken> serverToken(String serverId);

  /// Throws [WatcherFailure].
  Future<void> testNotification();

  /// Sends this phone's FCM token; null turns push off. Throws
  /// [WatcherFailure].
  Future<void> setPushToken(String? token);
}

/// Why a single server could not be read. Messages follow the table in
/// docs/05-mobile-app.md.
enum ServerFailureKind {
  timeout('Server tidak menjawab. Cek alamat, port, atau firewall.'),
  auth('Key HP ini belum terdaftar di server.'),
  hostKeyChanged('Identitas server berubah. Koneksi dihentikan.'),
  noCollector('SSH terhubung, tetapi collector belum terpasang.'),
  noKey('HP ini belum punya SSH key. Buat atau impor key di Pengaturan.'),
  collectorError(
    'Collector belum punya data atau tidak bisa membaca databasenya. '
    'Cek dengan sudo aveska doctor.',
  );

  const ServerFailureKind(this.message);

  final String message;
}

class ServerFailure implements Exception {
  const ServerFailure(this.kind, {this.last, this.hostKey});

  final ServerFailureKind kind;

  /// The newest snapshot read earlier, shown with its age.
  final Snapshot? last;

  /// The pinned and presented host keys, for [ServerFailureKind.hostKeyChanged].
  final HostKeyChange? hostKey;

  ServerFailure withLast(Snapshot? snapshot) =>
      ServerFailure(kind, last: snapshot, hostKey: hostKey);

  @override
  String toString() => 'ServerFailure(${kind.name})';
}

/// The phone itself has no usable network.
class OfflineFailure implements Exception {
  const OfflineFailure();

  @override
  String toString() => 'OfflineFailure';
}
