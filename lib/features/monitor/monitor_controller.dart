import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/models/watcher_state.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../data/ssh/host_keys.dart';
import '../../data/watcher/watcher_link.dart';
import 'resource_item.dart';

enum MonitorTab { all, issues, servers, apps }

class WorkspaceSummary {
  const WorkspaceSummary({
    required this.workspace,
    required this.servers,
    required this.apps,
    required this.problems,
    required this.health,
  });

  final Workspace workspace;
  final int servers;
  final int apps;
  final int problems;
  final Health health;

  bool get isEmpty => servers == 0 && apps == 0;
}

class MonitorData {
  const MonitorData({
    required this.config,
    required this.items,
    required this.updatedAt,
    this.readings = const {},
    this.watcher,
    this.offline = false,
    this.hostKeyChanges = const {},
  });

  final MonitorConfig config;

  /// Every server and app in every workspace.
  final List<ResourceItem> items;

  /// When this data was read.
  final DateTime updatedAt;

  /// SSH result per server id.
  final Map<String, ServerReading> readings;

  /// Watcher judgement, null without a paired watcher.
  final WatcherState? watcher;

  /// The latest refresh failed for lack of network; [items] are from
  /// [updatedAt].
  final bool offline;

  /// Pinned and presented host keys of servers whose identity changed.
  final Map<String, HostKeyChange> hostKeyChanges;

  MonitorData asOffline() => MonitorData(
    config: config,
    items: items,
    updatedAt: updatedAt,
    readings: readings,
    watcher: watcher,
    offline: true,
    hostKeyChanges: hostKeyChanges,
  );

  ResourceItem? item(ResourceKind kind, String id) {
    for (final i in items) {
      if (i.kind == kind && i.id == id) return i;
    }
    return null;
  }

  List<ResourceItem> inWorkspace(String id) =>
      sortByHealth(items.where((i) => i.workspaceId == id));

  WorkspaceSummary summary(Workspace w) {
    final mine = items.where((i) => i.workspaceId == w.id).toList();
    return WorkspaceSummary(
      workspace: w,
      servers: mine.where((i) => i.kind == ResourceKind.server).length,
      apps: mine.where((i) => i.kind == ResourceKind.app).length,
      problems: mine.where((i) => i.health.isProblem).length,
      health: Health.worst(mine.map((i) => i.health)),
    );
  }
}

class MonitorController extends AsyncNotifier<MonitorData> {
  @override
  Future<MonitorData> build() {
    // The watcher may hold a newer config; never wait for it, since it can
    // be unreachable for the whole timeout.
    Future.microtask(syncWatcher);
    return _load();
  }

  /// Sends pending config changes to the watcher, or takes its newer
  /// config, and reloads when the config changed.
  Future<void> syncWatcher() async {
    try {
      final workspaces = ref.read(workspaceRepoProvider);
      final before = (await workspaces.load()).revision;
      final result = await ref.read(watcherRepoProvider).sync();
      if (!ref.mounted) return;
      ref.invalidate(watcherLinkProvider);
      if (result == SyncResult.synced &&
          (await workspaces.load()).revision != before &&
          ref.mounted) {
        await refresh(manual: false);
      }
    } catch (_) {
      // Offline or the config cannot be read: the next refresh tries again.
    }
  }

  /// Reloads in place. When the phone is offline the previous data stays,
  /// marked [MonitorData.offline]. A [manual] refresh, asked for by the
  /// user, skips the waits between SSH retries.
  Future<void> refresh({bool manual = true}) async {
    if (manual) {
      ref.read(connectionControlProvider)?.retryNow();
      unawaited(syncWatcher());
    }
    final previous = state.value;
    try {
      state = AsyncData(await _load());
    } on OfflineFailure catch (e, st) {
      state = previous == null
          ? AsyncError(e, st)
          : AsyncData(previous.asOffline());
    } catch (e, st) {
      if (previous == null) state = AsyncError(e, st);
    }
  }

  Future<MonitorData> _load() async {
    final config = await ref.read(workspaceRepoProvider).load();
    final servers = ref.read(serverRepoProvider);
    final hostKeys = <String, HostKeyChange>{};
    // Future.wait observes every future, so a second failure is not left
    // unhandled; the first error is rethrown.
    final results = await Future.wait<Object?>([
      ref.read(appRepoProvider).state(),
      Future.wait(config.servers.map((s) => _read(servers, s, hostKeys))),
    ]);
    final watcher = results[0] as WatcherState?;
    final readings = results[1] as List<ServerReading>;
    final now = ref.read(clockProvider).now();
    final snapshots = {
      for (var i = 0; i < config.servers.length; i++)
        config.servers[i].id: readings[i].snapshot,
    };
    return MonitorData(
      config: config,
      updatedAt: now,
      watcher: watcher,
      hostKeyChanges: hostKeys,
      readings: {
        for (var i = 0; i < config.servers.length; i++)
          config.servers[i].id: readings[i],
      },
      items: [
        for (var i = 0; i < config.servers.length; i++)
          serverItem(
            server: config.servers[i],
            reading: readings[i],
            watch: watcher?.server(config.servers[i].id),
            limits: config.limits,
            now: now,
          ),
        for (final a in config.apps)
          appItem(
            app: a,
            watch: watcher?.app(a.id),
            now: now,
            collector: collectorApp(a, snapshots[a.serverId]),
          ),
      ],
    );
  }

  Future<ServerReading> _read(
    ServerRepo repo,
    ServerConfig s,
    Map<String, HostKeyChange> hostKeys,
  ) async {
    try {
      return (snapshot: await repo.snapshot(s), failure: null);
    } on ServerFailure catch (f) {
      final change = f.hostKey;
      if (change != null) hostKeys[s.id] = change;
      return (snapshot: f.last, failure: f.kind);
    }
  }
}

/// The paired watcher, null without one. Invalidate after pairing, sync,
/// or unpairing.
final watcherLinkProvider = FutureProvider<WatcherLink?>(
  (ref) => ref.read(watcherRepoProvider).link(),
  retry: (_, _) => null,
);

final monitorProvider = AsyncNotifierProvider<MonitorController, MonitorData>(
  MonitorController.new,
  retry: (_, _) => null,
);

class SelectedWorkspace extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String id) => state = id;
}

/// The chosen workspace id; null means the first one.
final selectedWorkspaceProvider = NotifierProvider<SelectedWorkspace, String?>(
  SelectedWorkspace.new,
);

class MonitorTabState extends Notifier<MonitorTab> {
  @override
  MonitorTab build() => MonitorTab.all;

  void select(MonitorTab tab) => state = tab;
}

final monitorTabProvider = NotifierProvider<MonitorTabState, MonitorTab>(
  MonitorTabState.new,
);
