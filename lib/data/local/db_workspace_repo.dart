import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../models/config.dart';
import '../models/json.dart';
import '../repos/config_edits.dart';
import '../repos/repos.dart';
import '../ssh/host_keys.dart';
import '../ssh/key_checks.dart';
import '../watcher/watcher_repos.dart';
import 'database.dart';

const _configSetting = 'config';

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

/// [WorkspaceRepo] on the local database. Every change is one transaction
/// that applies a [ConfigEdits] change, bumps the revision, and writes the
/// rows that differ, so the rules for what follows a deleted workspace or
/// server live in one place.
class DbWorkspaceRepo implements WorkspaceRepo, ConfigStore {
  DbWorkspaceRepo(
    this.db, {
    this.onServerRemoved,
    this.onEdited,
    Random? random,
  }) : _random = random ?? Random.secure();

  final AppDatabase db;

  /// Called for every server that leaves the config, so its pinned host
  /// key and connection go too.
  final Future<void> Function(String serverId)? onServerRemoved;

  /// Called after each change the user made, with the change itself, so
  /// the watcher sync can apply it again after a conflict.
  final Future<void> Function(ConfigEdit edit)? onEdited;

  final Random _random;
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
  Future<MonitorConfig> load() => readConfig(db);

  Future<void> _update(ConfigEdit change, {bool edit = true}) {
    final next = _queue.then((_) async {
      late MonitorConfig current;
      late MonitorConfig updated;
      await db.transaction(() async {
        current = await readConfig(db);
        // A user edit bumps the local revision; a config taken from the
        // watcher keeps the watcher's.
        updated = edit
            ? change(current).copyWith(revision: current.revision + 1)
            : change(current);
        await writeConfig(db, updated);
      });
      final removed = current.servers
          .where((s) => updated.server(s.id) == null)
          .map((s) => s.id);
      for (final id in removed) {
        await onServerRemoved?.call(id);
      }
      if (edit) await onEdited?.call(change);
    });
    // Keep the queue going after a failed write; the caller still sees it.
    _queue = next.catchError((_) {});
    return next;
  }

  @override
  Future<void> replace(MonitorConfig config) =>
      _update((_) => config, edit: false);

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
  Future<void> saveRules({
    Limits? limits,
    QuietHours? quiet,
    bool? telegram,
    Remind? remind,
  }) => _update(
    (c) => c.copyWith(
      limits: limits,
      quiet: quiet,
      telegram: telegram,
      remind: remind,
    ),
  );
}

/// The stored config, or [initialConfig] before anything was saved.
Future<MonitorConfig> readConfig(AppDatabase db) async {
  final text = await db.setting(_configSetting);
  if (text == null) return initialConfig();
  final head = jsonDecode(text) as Json;
  final workspaces = await (db.select(
    db.workspaces,
  )..orderBy([(t) => OrderingTerm(expression: t.position)])).get();
  final servers = await (db.select(
    db.servers,
  )..orderBy([(t) => OrderingTerm(expression: t.position)])).get();
  final apps = await (db.select(
    db.apps,
  )..orderBy([(t) => OrderingTerm(expression: t.position)])).get();
  return MonitorConfig(
    revision: head['revision'] as int,
    timezone: head['timezone'] as String,
    quiet: QuietHours.fromJson(head['quiet'] as Json),
    limits: Limits.fromJson(head['limits'] as Json),
    telegram: head['telegram'] as bool? ?? true,
    remind: Remind.fromJson(head['remind'] as Json?),
    workspaces: [for (final w in workspaces) Workspace(id: w.id, name: w.name)],
    servers: [
      for (final s in servers)
        ServerConfig(
          id: s.id,
          workspaceId: s.workspaceId,
          name: s.name,
          mode: ConnectionMode.parse(s.mode),
          host: s.host,
          port: s.port,
          user: s.user,
        ),
    ],
    apps: [
      for (final a in apps)
        AppConfig(
          id: a.id,
          workspaceId: a.workspaceId,
          serverId: a.serverId,
          collectorApp: a.collectorApp,
          name: a.name,
          url: a.url,
          healthPath: a.healthPath,
        ),
    ],
  );
}

/// Writes [config] in full; rows missing from it are deleted. Call it
/// inside a transaction.
Future<void> writeConfig(AppDatabase db, MonitorConfig config) async {
  await db.putSetting(
    _configSetting,
    jsonEncode({
      'revision': config.revision,
      'timezone': config.timezone,
      'quiet': config.quiet.toJson(),
      'limits': config.limits.toJson(),
      'telegram': config.telegram,
      'remind': config.remind.toJson(),
    }),
  );
  final keepW = {for (final w in config.workspaces) w.id};
  final keepS = {for (final s in config.servers) s.id};
  final keepA = {for (final a in config.apps) a.id};
  await (db.delete(db.workspaces)..where((t) => t.id.isNotIn(keepW))).go();
  await (db.delete(db.servers)..where((t) => t.id.isNotIn(keepS))).go();
  await (db.delete(db.apps)..where((t) => t.id.isNotIn(keepA))).go();

  for (final (i, w) in config.workspaces.indexed) {
    await db
        .into(db.workspaces)
        .insertOnConflictUpdate(
          WorkspaceRow(id: w.id, name: w.name, position: i),
        );
  }
  for (final (i, s) in config.servers.indexed) {
    await db
        .into(db.servers)
        .insertOnConflictUpdate(
          ServerRow(
            id: s.id,
            workspaceId: s.workspaceId,
            name: s.name,
            mode: s.mode.name,
            host: s.host,
            port: s.port,
            user: s.user,
            position: i,
          ),
        );
  }
  for (final (i, a) in config.apps.indexed) {
    await db
        .into(db.apps)
        .insertOnConflictUpdate(
          AppRow(
            id: a.id,
            workspaceId: a.workspaceId,
            serverId: a.serverId,
            collectorApp: a.collectorApp,
            name: a.name,
            url: a.url,
            healthPath: a.healthPath,
            position: i,
            // Null must clear an old link, not be skipped.
          ).toCompanion(false),
        );
  }
}

/// [HostKeyStore] on the local database.
class DbHostKeyStore implements HostKeyStore {
  const DbHostKeyStore(this.db);

  final AppDatabase db;

  @override
  Future<HostKey?> read(String serverId) async {
    final row = await (db.select(
      db.hostKeys,
    )..where((t) => t.serverId.equals(serverId))).getSingleOrNull();
    return row == null
        ? null
        : HostKey(type: row.type, fingerprint: row.fingerprint);
  }

  @override
  Future<void> write(String serverId, HostKey key) => db
      .into(db.hostKeys)
      .insertOnConflictUpdate(
        HostKeyRow(
          serverId: serverId,
          type: key.type,
          fingerprint: key.fingerprint,
        ),
      );

  @override
  Future<void> delete(String serverId) =>
      (db.delete(db.hostKeys)..where((t) => t.serverId.equals(serverId))).go();
}

/// [KeyCheckStore] on the local database.
class DbKeyCheckStore implements KeyCheckStore {
  const DbKeyCheckStore(this.db);

  final AppDatabase db;

  @override
  Future<Set<String>> passed(String fingerprint) async {
    final rows = await (db.select(
      db.keyChecks,
    )..where((t) => t.fingerprint.equals(fingerprint))).get();
    return {for (final r in rows) r.serverId};
  }

  @override
  Future<void> record(String serverId, String fingerprint, DateTime at) => db
      .into(db.keyChecks)
      .insertOnConflictUpdate(
        KeyCheckRow(
          serverId: serverId,
          fingerprint: fingerprint,
          checkedAt: at.toUtc().millisecondsSinceEpoch ~/ 1000,
        ),
      );

  @override
  Future<void> forget(String serverId) =>
      (db.delete(db.keyChecks)..where((t) => t.serverId.equals(serverId))).go();

  @override
  Future<void> clear() => db.delete(db.keyChecks).go();
}
