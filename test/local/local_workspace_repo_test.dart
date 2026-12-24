import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:aveska/data/local/local_workspace_repo.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/models/json.dart';
import 'package:flutter_test/flutter_test.dart';

const server = ServerConfig(
  id: 's-1',
  workspaceId: 'w-pribadi',
  name: 'vps-satu',
  mode: ConnectionMode.ssh,
  host: '192.0.2.1',
  port: 22,
  user: 'aveska',
);

void main() {
  test('config toJson writes contracts/config.json back unchanged', () {
    final json =
        jsonDecode(File('contracts/config.json').readAsStringSync()) as Json;
    expect(MonitorConfig.fromJson(json).toJson(), json);
  });

  test('starts with one workspace and quiet hours off', () async {
    final repo = LocalWorkspaceRepo(MemoryConfigFile());
    final c = await repo.load();
    expect(c.workspaces, hasLength(1));
    expect(c.servers, isEmpty);
    expect(c.quiet.enabled, isFalse);
  });

  test('changes survive a restart', () async {
    final file = MemoryConfigFile();
    final repo = LocalWorkspaceRepo(file);
    await repo.saveServer(server);
    await repo.saveRules(limits: const Limits(ram: 85, disk: 75));

    final again = await LocalWorkspaceRepo(file).load();
    expect(again.servers.single.host, '192.0.2.1');
    expect(again.limits.ram, 85);
    expect(again.revision, 2);
  });

  test('writes are applied in order', () async {
    final file = MemoryConfigFile();
    final repo = LocalWorkspaceRepo(file);
    await Future.wait([
      for (var i = 0; i < 5; i++)
        repo.saveServer(server.copyWith(name: 'vps-$i').withId('s-$i')),
    ]);
    final c = await LocalWorkspaceRepo(file).load();
    expect(c.servers.map((s) => s.id), ['s-0', 's-1', 's-2', 's-3', 's-4']);
    expect(c.revision, 5);
  });

  test('removing a server or its workspace reports it', () async {
    final removed = <String>[];
    final repo = LocalWorkspaceRepo(
      MemoryConfigFile(),
      onServerRemoved: (id) async => removed.add(id),
    );
    await repo.saveServer(server);
    await repo.saveServer(server.withId('s-2'));
    await repo.deleteServer('s-1');
    expect(removed, ['s-1']);
    await repo.deleteWorkspace('w-pribadi');
    expect(removed, ['s-1', 's-2']);
  });

  test('new ids are random and prefixed', () {
    final repo = LocalWorkspaceRepo(MemoryConfigFile(), random: Random(1));
    final a = repo.newId('s');
    final b = repo.newId('s');
    expect(a, matches(RegExp(r'^s-[0-9a-f]{8}$')));
    expect(a, isNot(b));
  });

  test('DiskConfigFile writes through a temporary file', () async {
    final dir = await Directory.systemTemp.createTemp('aveska-config');
    addTearDown(() => dir.delete(recursive: true));
    final file = DiskConfigFile(File('${dir.path}/sub/config.json'));
    expect(await file.read(), isNull);
    await file.write('{"a": 1}');
    expect(await file.read(), '{"a": 1}');
    expect(File('${dir.path}/sub/config.json.tmp').existsSync(), isFalse);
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
