import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/local/database.dart';
import 'package:aveska/data/local/db_workspace_repo.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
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
