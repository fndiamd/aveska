import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/local/database.dart';
import 'package:aveska/data/local/db_workspace_repo.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/terminal/terminal_keyring.dart';
import 'package:aveska/data/terminal/terminal_keys.dart';
import 'package:aveska/data/terminal/terminal_models.dart';
import 'package:aveska/data/terminal/terminal_store.dart';
import 'package:aveska/features/settings/device_settings.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tahap 7: the private key never shows up in a log, a backup, or what the
/// watcher would receive.
void main() {
  const server = ServerConfig(
    id: 's-1',
    workspaceId: 'w-pribadi',
    name: 'vps-satu',
    mode: ConnectionMode.ssh,
    host: '192.0.2.1',
    port: 22,
    user: 'aveska',
  );

  /// Base64 lines of the PEM body: any one of them leaking is a leak.
  List<String> secretLines(String pem) => [
    for (final line in const LineSplitter().convert(pem))
      if (line.isNotEmpty && !line.startsWith('-----')) line,
  ];

  test('the database file holds no private key material', () async {
    final dir = await Directory.systemTemp.createTemp('aveska-secret');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/aveska.sqlite');

    final keys = KeyStore(MemoryVault());
    await keys.generate();
    await keys.generate(); // a key change in progress keeps two
    final pems = [(await keys.pem())!, (await keys.pendingPem())!];

    final db = AppDatabase(NativeDatabase(file));
    final repo = DbWorkspaceRepo(db);
    await repo.saveServer(server);
    await DbHostKeyStore(db).write(
      's-1',
      const HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:AAAA'),
    );
    await DbKeyCheckStore(db)
        .record('s-1', (await keys.pending())!.fingerprint, DateTime.utc(2026));
    await DbDeviceSettingsStore(db).save(const DeviceSettings());
    await db.close();

    final bytes = latin1.decode(file.readAsBytesSync());
    expect(bytes, isNot(contains('PRIVATE KEY')));
    for (final pem in pems) {
      for (final line in secretLines(pem)) {
        expect(bytes, isNot(contains(line)));
      }
    }
  });

  test('the database file holds no terminal key or passphrase', () async {
    final dir = await Directory.systemTemp.createTemp('aveska-secret');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/aveska.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await DbWorkspaceRepo(db).saveServer(server);
    final store = DbTerminalStore(db);
    final vault = MemoryTerminalKeyVault();
    var id = 0;
    final keys = TerminalKeys(
      store: store,
      keyring: TerminalKeyring(vault),
      monitoring: MemoryKeyStore(),
      newId: () => 'k-${++id}',
      now: () => DateTime.utc(2026),
    );
    await keys.generate('HP');
    final imported = await keys.import(
      'Laptop',
      File('test/fixtures/keys/ed25519_pass').readAsStringSync(),
      passphrase: 'rahasia-tes',
      savePassphrase: true,
    );
    await store.saveAccess(
      TerminalAccess(
        serverId: 's-1',
        keyId: imported.id,
        host: '192.0.2.1',
        port: 22,
        username: 'deploy',
      ),
    );
    // What the watcher would receive says nothing about the terminal.
    final body = jsonEncode((await readConfig(db)).toJson());
    expect(body, isNot(contains('deploy')));
    expect(body, isNot(contains(imported.publicKey.split(' ')[1])));
    await db.close();

    final bytes = latin1.decode(file.readAsBytesSync());
    // The public part is there, so the search below can find things.
    expect(bytes, contains(imported.publicKey.split(' ')[1]));
    expect(bytes, isNot(contains('PRIVATE KEY')));
    expect(bytes, isNot(contains('rahasia-tes')));
    expect(vault.values, hasLength(2));
    for (final key in vault.values.values) {
      for (final line in secretLines(key.pem)) {
        expect(bytes, isNot(contains(line.trim())));
      }
    }
  });

  test('the terminal never reads the monitoring key', () {
    // Only the "is this the monitoring key" check may touch that store.
    final offenders = [
      for (final dir in ['lib/data/terminal', 'lib/features/terminal'])
        for (final f in Directory(dir).listSync(recursive: true))
          if (f is File &&
              RegExp(r'keyStoreProvider|pendingPem\(|monitoring\.pem')
                  .hasMatch(f.readAsStringSync()))
            f.path,
    ];
    expect(offenders, isEmpty);
  });

  test('what the watcher receives has no keys of any kind', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await DbWorkspaceRepo(db).saveServer(server);
    await DbHostKeyStore(db).write(
      's-1',
      const HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:AAAA'),
    );
    final keys = KeyStore(MemoryVault());
    final device = await keys.generate();

    // PUT /v1/config sends MonitorConfig.toJson.
    final body = jsonEncode((await readConfig(db)).toJson());
    expect(body, isNot(contains('SHA256:')));
    expect(body, isNot(contains('PRIVATE')));
    expect(body, isNot(contains(device.publicKey.split(' ')[1])));
    for (final line in secretLines((await keys.pem())!)) {
      expect(body, isNot(contains(line)));
    }
  });

  test('the app writes no logs', () {
    final calls = RegExp(r'\bprint\(|debugPrint\(|dart:developer|\blog\(');
    final offenders = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            !f.path.endsWith('.g.dart') &&
            calls.hasMatch(f.readAsStringSync()))
          f.path,
    ];
    expect(offenders, isEmpty);
  });

  test('Android keeps app data out of every backup', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:fullBackupContent="false"'));
    final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml')
        .readAsStringSync();
    for (final part in ['cloud-backup', 'device-transfer']) {
      final section = RegExp(
        '<$part>(.*?)</$part>',
        dotAll: true,
      ).firstMatch(rules)!.group(1)!;
      for (final domain in ['root', 'file', 'database', 'sharedpref']) {
        expect(section, contains('<exclude domain="$domain" />'));
      }
    }
  });
}
