import 'package:drift/drift.dart';

part 'database.g.dart';

/// The phone's local database: the monitoring config (workspaces, servers,
/// apps, rules), pinned host keys, settings of this phone, progress of a key
/// change, and the terminal's sign-ins. Private keys and passphrases never
/// live here; they stay in secure storage.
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

/// Public parts of the keys the terminal signs in with.
@DataClassName('SshKeyRow')
class SshKeys extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get publicKey => text()();
  TextColumn get fingerprint => text().unique()();

  /// Unix seconds, UTC.
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// How the terminal signs in to a server, apart from the monitoring user in
/// [Servers]. Never synced to the watcher.
@DataClassName('TerminalCredentialRow')
class TerminalCredentials extends Table {
  TextColumn get serverId =>
      text().references(Servers, #id, onDelete: KeyAction.cascade)();

  /// Null after the terminal keys were reset.
  TextColumn get keyId => text().nullable().references(
    SshKeys,
    #id,
    onDelete: KeyAction.restrict,
  )();
  TextColumn get host => text()();
  IntColumn get port => integer()();
  TextColumn get username => text()();
  TextColumn get hostKeyType => text().nullable()();
  TextColumn get hostFingerprint => text().nullable()();

  /// Unix seconds, UTC.
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {serverId};
}

@DriftDatabase(
  tables: [
    Workspaces,
    Servers,
    Apps,
    Settings,
    HostKeys,
    KeyChecks,
    SshKeys,
    TerminalCredentials,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(sshKeys);
        await m.createTable(terminalCredentials);
      }
    },
    // SQLite ignores foreign keys unless asked, on every connection.
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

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
