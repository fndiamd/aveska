import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:aveska/data/local/database.dart';
import 'package:aveska/data/local/db_workspace_repo.dart';
import 'package:aveska/data/local/legacy_files.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/features/settings/device_settings.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/db.dart';

const server = ServerConfig(
  id: 's-1',
  workspaceId: 'w-pribadi',
  name: 'vps-satu',
  mode: ConnectionMode.ssh,
  host: '192.0.2.1',
  port: 22,
  user: 'aveska',
);

const app = AppConfig(
  id: 'a-1',
  workspaceId: 'w-pribadi',
  serverId: 's-1',
  collectorApp: 'toko',
  name: 'Toko',
  url: 'https://toko.example.com',
  healthPath: '/up',
);

const hostKey = HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:AAAA');

void main() {
  late AppDatabase db;

  setUp(() => db = memoryDb());
  tearDown(() => db.close());

  test('config toJson writes contracts/config.json back unchanged', () {
    final json =
        jsonDecode(File('contracts/config.json').readAsStringSync()) as Json;
    expect(MonitorConfig.fromJson(json).toJson(), json);
  });

  test('starts with one workspace and quiet hours off', () async {
    final c = await DbWorkspaceRepo(db).load();
    expect(c.workspaces, hasLength(1));
    expect(c.servers, isEmpty);
    expect(c.quiet.enabled, isFalse);
  });

  test('contracts/config.json survives a trip through the tables', () async {
    final json =
        jsonDecode(File('contracts/config.json').readAsStringSync()) as Json;
    await db.transaction(() => writeConfig(db, MonitorConfig.fromJson(json)));
    expect((await readConfig(db)).toJson(), json);
  });

  test('changes survive a restart of the app', () async {
    final dir = await Directory.systemTemp.createTemp('aveska-db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/aveska.sqlite');

    final first = AppDatabase(NativeDatabase(file));
    final repo = DbWorkspaceRepo(first);
    await repo.saveServer(server);
    await repo.saveApp(app);
    await repo.saveRules(limits: const Limits(ram: 85, disk: 75));
    await first.close();

    final second = AppDatabase(NativeDatabase(file));
    addTearDown(second.close);
    final again = await DbWorkspaceRepo(second).load();
    expect(again.servers.single.host, '192.0.2.1');
    expect(again.apps.single.collectorApp, 'toko');
    expect(again.limits.ram, 85);
    expect(again.revision, 3);
  });

  test('writes are applied in order and keep the order of adding', () async {
    final repo = DbWorkspaceRepo(db);
    await Future.wait([
      for (var i = 0; i < 5; i++)
        repo.saveServer(server.copyWith(name: 'vps-$i').withId('s-$i')),
    ]);
    // Saving an existing server again keeps its place.
    await repo.saveServer(server.copyWith(name: 'baru').withId('s-0'));
    final c = await repo.load();
    expect(c.servers.map((s) => s.id), ['s-0', 's-1', 's-2', 's-3', 's-4']);
    expect(c.servers.first.name, 'baru');
    expect(c.revision, 6);
  });

  test('a workspace takes its servers and apps along', () async {
    final repo = DbWorkspaceRepo(db);
    await repo.saveWorkspace(const Workspace(id: 'w-2', name: 'Client'));
    await repo.saveServer(server.copyWith(workspaceId: 'w-2'));
    await repo.saveApp(
      app.copyWith(workspaceId: 'w-2', serverId: 's-1', collectorApp: 'toko'),
    );
    await repo.deleteWorkspace('w-2');
    final c = await repo.load();
    expect(c.workspaces.map((w) => w.id), ['w-pribadi']);
    expect(c.servers, isEmpty);
    expect(c.apps, isEmpty);
    expect(await db.select(db.servers).get(), isEmpty);
    expect(await db.select(db.apps).get(), isEmpty);
  });

  test('apps keep their checks when their server goes', () async {
    final repo = DbWorkspaceRepo(db);
    await repo.saveServer(server);
    await repo.saveApp(app);
    await repo.deleteServer('s-1');
    final a = (await repo.load()).apps.single;
    expect(a.serverId, isNull);
    expect(a.collectorApp, isNull);
    expect(a.url, app.url);
  });

  test('removing a server or its workspace reports it', () async {
    final removed = <String>[];
    final repo = DbWorkspaceRepo(
      db,
      onServerRemoved: (id) async => removed.add(id),
    );
    await repo.saveServer(server);
    await repo.saveServer(server.withId('s-2'));
    await repo.deleteServer('s-1');
    expect(removed, ['s-1']);
    await repo.deleteWorkspace('w-pribadi');
    expect(removed, ['s-1', 's-2']);
  });

  test('a change that fails halfway leaves the tables as they were', () async {
    final repo = DbWorkspaceRepo(db);
    await repo.saveServer(server);
    await expectLater(
      db.transaction(() async {
        await writeConfig(db, (await readConfig(db)).copyWith(servers: []));
        throw StateError('boom');
      }),
      throwsStateError,
    );
    expect((await repo.load()).servers.single.id, 's-1');
  });

  test('new ids are random and prefixed', () {
    final repo = DbWorkspaceRepo(db, random: Random(1));
    final a = repo.newId('s');
    final b = repo.newId('s');
    expect(a, matches(RegExp(r'^s-[0-9a-f]{8}$')));
    expect(a, isNot(b));
  });

  test('host keys are kept per server and can be removed', () async {
    final store = DbHostKeyStore(db);
    expect(await store.read('s-1'), isNull);
    await store.write('s-1', hostKey);
    expect(await store.read('s-1'), hostKey);
    await store.write(
      's-1',
      const HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:BBBB'),
    );
    expect((await store.read('s-1'))!.fingerprint, 'SHA256:BBBB');
    await store.delete('s-1');
    expect(await store.read('s-1'), isNull);
  });

  test('key check results are kept by fingerprint', () async {
    final checks = DbKeyCheckStore(db);
    final at = DateTime.utc(2026, 12, 24);
    await checks.record('s-1', 'SHA256:new', at);
    await checks.record('s-2', 'SHA256:other', at);
    expect(await checks.passed('SHA256:new'), {'s-1'});
    await checks.forget('s-1');
    expect(await checks.passed('SHA256:new'), isEmpty);
    await checks.clear();
    expect(await checks.passed('SHA256:other'), isEmpty);
  });

  test(
    'device settings are stored, with defaults for missing fields',
    () async {
      final store = DbDeviceSettingsStore(db);
      expect(await store.load(), isNull);
      await store.save(
        const DeviceSettings(biometric: true, pollSeconds: 30, chartPeak: true),
      );
      final s = (await store.load())!;
      expect(s.biometric, isTrue);
      expect(s.pollSeconds, 30);
      expect(s.chartPeak, isTrue);
      expect(s.chartAutoScale, isFalse);
      expect(DeviceSettings.fromJson(const {}).biometric, isFalse);
    },
  );

  group('importLegacy', () {
    const legacy = '''
{"v": 1, "revision": 4, "timezone": "Asia/Jakarta",
 "quiet": {"enabled": false, "from": "22:00", "to": "07:00", "workspaceIds": []},
 "limits": {"ram": 90, "disk": 80},
 "workspaces": [{"id": "w1", "name": "Pribadi"}],
 "servers": [{"id": "s1", "workspaceId": "w1", "name": "db-prod-1",
   "mode": "ssh", "host": "vps", "port": 22, "user": "aveska"}],
 "apps": []}
''';

    test('moves the Tahap 6 file and host keys into the database', () async {
      final file = MemoryConfigFile(legacy);
      final old = MemoryHostKeyStore()..keys['s1'] = hostKey;
      await importLegacy(db, file: file, oldHostKeys: old);

      final c = await readConfig(db);
      expect(c.revision, 4);
      expect(c.servers.single.name, 'db-prod-1');
      expect(await DbHostKeyStore(db).read('s1'), hostKey);
      expect(old.keys, isEmpty);
      expect(file.text, isNull);
    });

    test('never overwrites a database that already has a config', () async {
      await DbWorkspaceRepo(db).saveServer(server);
      final file = MemoryConfigFile(legacy);
      await importLegacy(db, file: file, oldHostKeys: MemoryHostKeyStore());
      expect((await readConfig(db)).servers.single.id, 's-1');
      expect(file.text, isNull);
    });

    test('leaves an unreadable file in place', () async {
      final file = MemoryConfigFile('{rusak');
      await importLegacy(db, file: file, oldHostKeys: MemoryHostKeyStore());
      expect(file.text, '{rusak');
      expect(await db.setting('config'), isNull);
    });
  });
}

extension on ServerConfig {
  ServerConfig withId(String id) => ServerConfig(
    id: id,
    workspaceId: workspaceId,
    name: name,
    mode: mode,
    host: host,
    port: port,
    user: user,
  );
}
