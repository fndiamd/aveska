import 'dart:convert';
import 'dart:io';

import '../models/config.dart';
import '../models/json.dart';
import '../ssh/host_keys.dart';
import 'database.dart';
import 'db_workspace_repo.dart';

/// Tahap 6 kept the config in a JSON file and the host keys in secure
/// storage. They are read once, moved into the database, and removed.
abstract interface class ConfigFile {
  /// Null when there is no file.
  Future<String?> read();

  Future<void> delete();
}

class DiskConfigFile implements ConfigFile {
  DiskConfigFile(this.file);

  final File file;

  @override
  Future<String?> read() async =>
      await file.exists() ? await file.readAsString() : null;

  @override
  Future<void> delete() async {
    if (await file.exists()) await file.delete();
  }
}

class MemoryConfigFile implements ConfigFile {
  MemoryConfigFile([this.text]);

  String? text;

  @override
  Future<String?> read() async => text;

  @override
  Future<void> delete() async => text = null;
}

/// Moves a Tahap 6 config file and its host keys into [db]. Does nothing
/// when the database already holds a config; the file is then only removed.
/// A file that cannot be read is left in place so nothing is lost.
Future<void> importLegacy(
  AppDatabase db, {
  required ConfigFile file,
  required HostKeyStore oldHostKeys,
}) async {
  final text = await file.read();
  if (text == null) return;
  if (await db.setting('config') != null) {
    await file.delete();
    return;
  }
  final MonitorConfig config;
  try {
    config = MonitorConfig.fromJson(jsonDecode(text) as Json);
  } on Object {
    return;
  }
  final hostKeys = DbHostKeyStore(db);
  final moved = <String>[];
  await db.transaction(() async {
    await writeConfig(db, config);
    for (final s in config.servers) {
      final key = await oldHostKeys.read(s.id);
      if (key == null) continue;
      await hostKeys.write(s.id, key);
      moved.add(s.id);
    }
  });
  for (final id in moved) {
    await oldHostKeys.delete(id);
  }
  await file.delete();
}
