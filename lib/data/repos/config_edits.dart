import '../models/config.dart';

/// Changes to [MonitorConfig] shared by every [WorkspaceRepo]. None of them
/// touches a server: removing a VPS here leaves its collector running.
extension ConfigEdits on MonitorConfig {
  MonitorConfig withWorkspace(Workspace workspace) => copyWith(
    workspaces: _replace(workspaces, workspace, (w) => w.id == workspace.id),
  );

  /// Also drops the workspace's servers and apps.
  MonitorConfig withoutWorkspace(String id) => copyWith(
    workspaces: [...workspaces.where((w) => w.id != id)],
    servers: [...servers.where((s) => s.workspaceId != id)],
    apps: [...apps.where((a) => a.workspaceId != id)],
  );

  /// Apps on the server follow it into its workspace.
  MonitorConfig withServer(ServerConfig server) => copyWith(
    servers: _replace(servers, server, (s) => s.id == server.id),
    apps: [
      for (final a in apps)
        a.serverId == server.id
            ? a.copyWith(
                workspaceId: server.workspaceId,
                serverId: a.serverId,
                collectorApp: a.collectorApp,
              )
            : a,
    ],
  );

  /// Apps on the server keep their checks and lose the link.
  MonitorConfig withoutServer(String id) => copyWith(
    servers: [...servers.where((s) => s.id != id)],
    apps: [
      for (final a in apps)
        a.serverId == id ? a.copyWith(serverId: null, collectorApp: null) : a,
    ],
  );

  MonitorConfig withApp(AppConfig app) =>
      copyWith(apps: _replace(apps, app, (a) => a.id == app.id));

  MonitorConfig withoutApp(String id) =>
      copyWith(apps: [...apps.where((a) => a.id != id)]);
}

List<T> _replace<T>(List<T> list, T item, bool Function(T) same) {
  final i = list.indexWhere(same);
  return i < 0
      ? [...list, item]
      : [...list.sublist(0, i), item, ...list.sublist(i + 1)];
}
