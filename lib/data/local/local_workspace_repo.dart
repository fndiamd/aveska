import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/config.dart';
import '../models/json.dart';
import '../models/watcher_misc.dart';
import '../models/watcher_state.dart';
import '../repos/config_edits.dart';
import '../repos/repos.dart';

/// Where the config JSON lives.
abstract interface class ConfigFile {
  /// Null when nothing was saved yet.
  Future<String?> read();

  Future<void> write(String text);
}

/// [ConfigFile] on disk. Writes go to a temporary file first and are then
/// renamed, so a crash never leaves half a file.
class DiskConfigFile implements ConfigFile {
  DiskConfigFile(this.file);

  final File file;

  @override
  Future<String?> read() async =>
      await file.exists() ? await file.readAsString() : null;

  @override
  Future<void> write(String text) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(file.path);
  }
}

class MemoryConfigFile implements ConfigFile {
  MemoryConfigFile([this.text]);

  String? text;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> write(String text) async => this.text = text;
}

/// What a fresh install starts with: one workspace, no servers or apps,
/// quiet hours off.
MonitorConfig initialConfig() => const MonitorConfig(
  revision: 0,
  timezone: 'Asia/Jakarta',
  quiet: QuietHours(
    enabled: false,
    from: '22:00',
    to: '07:00',
    workspaceIds: [],
  ),
  limits: Limits(ram: 90, disk: 80),
  workspaces: [Workspace(id: 'w-pribadi', name: 'Pribadi')],
  servers: [],
  apps: [],
);

/// [WorkspaceRepo] stored as one JSON file in the shape of
/// contracts/config.json. Temporary until the local database of Tahap 7.
class LocalWorkspaceRepo implements WorkspaceRepo {
  LocalWorkspaceRepo(this.file, {this.onServerRemoved, Random? random})
    : _random = random ?? Random.secure();

  final ConfigFile file;

  /// Called for every server that leaves the config, so its pinned host
  /// key and connection go too.
  final Future<void> Function(String serverId)? onServerRemoved;

  final Random _random;
  MonitorConfig? _config;
  Future<void> _queue = Future.value();

  @override
  String newId(String prefix) {
    final hex = [
      for (var i = 0; i < 4; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    return '$prefix-$hex';
  }

  @override
  Future<MonitorConfig> load() async => _config ??= await _read();

  Future<MonitorConfig> _read() async {
    final text = await file.read();
    if (text == null) return initialConfig();
    return MonitorConfig.fromJson(jsonDecode(text) as Json);
  }

  /// Applies [change] after earlier changes finished, bumps the revision,
  /// and writes the file.
  Future<void> _update(MonitorConfig Function(MonitorConfig) change) {
    final next = _queue.then((_) async {
      final current = await load();
      final updated = change(current).copyWith(revision: current.revision + 1);
      await file.write(
        const JsonEncoder.withIndent('  ').convert(updated.toJson()),
      );
      _config = updated;
      final removed = current.servers
          .where((s) => updated.server(s.id) == null)
          .map((s) => s.id);
      for (final id in removed) {
        await onServerRemoved?.call(id);
      }
    });
    // Keep the queue going after a failed write; the caller still sees it.
    _queue = next.catchError((_) {});
    return next;
  }

  @override
  Future<void> saveWorkspace(Workspace workspace) =>
      _update((c) => c.withWorkspace(workspace));

  @override
  Future<void> deleteWorkspace(String id) =>
      _update((c) => c.withoutWorkspace(id));

  @override
  Future<void> saveServer(ServerConfig server) =>
      _update((c) => c.withServer(server));

  @override
  Future<void> deleteServer(String id) => _update((c) => c.withoutServer(id));

  @override
  Future<void> saveApp(AppConfig app) => _update((c) => c.withApp(app));

  @override
  Future<void> deleteApp(String id) => _update((c) => c.withoutApp(id));

  @override
  Future<void> saveRules({Limits? limits, QuietHours? quiet}) =>
      _update((c) => c.copyWith(limits: limits, quiet: quiet));
}

/// [AppRepo] without a watcher: Tahap 8 pairs one.
class NoWatcherAppRepo implements AppRepo {
  const NoWatcherAppRepo();

  @override
  Future<WatcherState?> state() async => null;
}

/// [AlertRepo] without a watcher: alerts come from the watcher (Tahap 8).
class NoWatcherAlertRepo implements AlertRepo {
  const NoWatcherAlertRepo();

  @override
  Future<List<Alert>> list() async => const [];

  @override
  Future<void> mute(String id, Duration duration) async {}
}
