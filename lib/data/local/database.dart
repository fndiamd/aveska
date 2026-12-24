import 'package:drift/drift.dart';

part 'database.g.dart';

/// The phone's local database: the monitoring config (workspaces, servers,
/// apps, rules), pinned host keys, settings of this phone, and progress of a
/// key change. Private keys never live here; they stay in secure storage.
///
/// `position` keeps the order the user added things in.

@DataClassName('WorkspaceRow')
class Workspaces extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ServerRow')
class Servers extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get name => text()();

  /// "ssh" or "tailscale".
  TextColumn get mode => text()();
  TextColumn get host => text()();
  IntColumn get port => integer()();
  TextColumn get user => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('AppRow')
class Apps extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text()();
  TextColumn get serverId => text().nullable()();
  TextColumn get collectorApp => text().nullable()();
  TextColumn get name => text()();
  TextColumn get url => text()();
  TextColumn get healthPath => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Small JSON values by name: the config's revision, timezone, quiet hours
/// and limits, and this phone's own settings.
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get name => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {name};
}

/// Pinned host key per server. Never synced to the watcher.
@DataClassName('HostKeyRow')
class HostKeys extends Table {
  TextColumn get serverId => text()();
  TextColumn get type => text()();
  TextColumn get fingerprint => text()();

  @override
  Set<Column> get primaryKey => {serverId};
}

/// Servers where the new key of a key change passed its test, by the new
/// key's fingerprint. Rows for another fingerprint are stale.
@DataClassName('KeyCheckRow')
class KeyChecks extends Table {
  TextColumn get serverId => text()();
  TextColumn get fingerprint => text()();

  /// Unix seconds, UTC.
  IntColumn get checkedAt => integer()();

  @override
  Set<Column> get primaryKey => {serverId};
}

@DriftDatabase(
  tables: [Workspaces, Servers, Apps, Settings, HostKeys, KeyChecks],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  Future<String?> setting(String name) async {
    final row = await (select(
      settings,
    )..where((s) => s.name.equals(name))).getSingleOrNull();
    return row?.value;
  }

  Future<void> putSetting(String name, String value) =>
      into(settings)
          .insertOnConflictUpdate(SettingRow(name: name, value: value));
}
