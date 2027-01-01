import 'dart:io';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:path_provider/path_provider.dart';

import '../features/settings/biometric_lock.dart';
import '../features/settings/device_settings.dart';
import 'clock.dart';
import 'github_releases.dart';
import 'local/database.dart';
import 'local/db_workspace_repo.dart';
import 'local/legacy_files.dart';
import 'local/secure_stores.dart';
import 'providers.dart';
import 'repos/ssh_server_repo.dart';
import 'ssh/dartssh2_connector.dart';
import 'ssh/key_store.dart';
import 'ssh/ssh_pool.dart';
import 'terminal/secure_key_vault.dart';
import 'terminal/terminal_keyring.dart';
import 'terminal/terminal_store.dart';
import 'watcher/watcher_repos.dart';

/// Provider overrides for a real phone: SSH to the servers, the paired
/// watcher over HTTPS, private keys and the watcher token in secure
/// storage, and everything else in the local database.
Future<List<Override>> realOverrides() async {
  final dir = await getApplicationSupportDirectory();
  final db = AppDatabase(
    driftDatabase(
      name: 'aveska',
      native: DriftNativeOptions(databaseDirectory: () async => dir),
    ),
  );
  await importLegacy(
    db,
    file: DiskConfigFile(File('${dir.path}/config.json')),
    oldHostKeys: const LegacySecureHostKeyStore(),
  );
  final keys = KeyStore(const SecureVault());
  final checks = DbKeyCheckStore(db);
  final repo = SshServerRepo(
    SshPool(
      connector: const DartSsh2Connector(),
      keys: keys,
      hostKeys: DbHostKeyStore(db),
    ),
  );
  final session = WatcherSession(db: db, vault: const SecureVault());
  late final RealWatcherRepo watcher;
  final workspaces = DbWorkspaceRepo(
    db,
    onServerRemoved: (id) async {
      await repo.forget(id);
      await checks.forget(id);
    },
    onEdited: (edit) => watcher.recordEdit(edit),
  );
  watcher = RealWatcherRepo(session, workspaces);
  final settingsStore = DbDeviceSettingsStore(db);
  final settings = await settingsStore.load();
  return [
    sampleDataProvider.overrideWithValue(false),
    clockProvider.overrideWithValue(const SystemClock()),
    keyStoreProvider.overrideWithValue(keys),
    keyCheckStoreProvider.overrideWithValue(checks),
    connectionControlProvider.overrideWithValue(repo),
    terminalStoreProvider.overrideWithValue(DbTerminalStore(db)),
    terminalKeyringProvider.overrideWithValue(
      TerminalKeyring(const SecureTerminalKeyVault()),
    ),
    terminalConnectorProvider.overrideWithValue(const DartSsh2Connector()),
    releaseSourceProvider.overrideWithValue(GithubReleases(db)),
    serverRepoProvider.overrideWithValue(repo),
    workspaceRepoProvider.overrideWithValue(workspaces),
    appRepoProvider.overrideWithValue(WatcherAppRepo(session)),
    alertRepoProvider.overrideWithValue(WatcherAlertRepo(session)),
    watcherRepoProvider.overrideWithValue(watcher),
    deviceSettingsStoreProvider.overrideWithValue(settingsStore),
    initialDeviceSettingsProvider.overrideWithValue(settings),
    authenticatorProvider.overrideWithValue(const LocalAuthenticator()),
  ];
}
