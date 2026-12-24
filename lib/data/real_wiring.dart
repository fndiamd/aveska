import 'dart:io';

import 'package:flutter_riverpod/misc.dart';
import 'package:path_provider/path_provider.dart';

import 'clock.dart';
import 'local/local_workspace_repo.dart';
import 'local/secure_stores.dart';
import 'providers.dart';
import 'repos/ssh_server_repo.dart';
import 'ssh/dartssh2_connector.dart';
import 'ssh/ssh_pool.dart';

/// Provider overrides for a real phone: SSH to the servers, the private key
/// and host keys in secure storage, and the config in a JSON file. There is
/// no watcher yet (Tahap 8).
Future<List<Override>> realOverrides() async {
  final dir = await getApplicationSupportDirectory();
  const keys = SecureKeyStore();
  final repo = SshServerRepo(
    SshPool(
      connector: const DartSsh2Connector(),
      keys: keys,
      hostKeys: const SecureHostKeyStore(),
    ),
  );
  final workspaces = LocalWorkspaceRepo(
    DiskConfigFile(File('${dir.path}/config.json')),
    onServerRemoved: repo.forget,
  );
  return [
    sampleDataProvider.overrideWithValue(false),
    clockProvider.overrideWithValue(const SystemClock()),
    keyStoreProvider.overrideWithValue(keys),
    connectionControlProvider.overrideWithValue(repo),
    serverRepoProvider.overrideWithValue(repo),
    workspaceRepoProvider.overrideWithValue(workspaces),
    appRepoProvider.overrideWithValue(const NoWatcherAppRepo()),
    alertRepoProvider.overrideWithValue(const NoWatcherAlertRepo()),
  ];
}
