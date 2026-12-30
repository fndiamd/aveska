import 'dart:io';

import 'package:aveska/data/local/database.dart';
import 'package:aveska/data/local/db_workspace_repo.dart';
import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/terminal/terminal_models.dart';
import 'package:aveska/data/terminal/terminal_store.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/db.dart';
import '../ssh/fake_connector.dart';

const _server = ServerConfig(
  id: 's-1',
  workspaceId: 'w-pribadi',
  name: 'vps-satu',
  mode: ConnectionMode.ssh,
  host: '192.0.2.1',
  port: 22,
  user: 'aveska',
);

final _key = SshKeyInfo(
  id: 'k-1',
  name: 'Laptop',
  type: 'ssh-ed25519',
  publicKey: 'ssh-ed25519 AAAA laptop',
  fingerprint: 'SHA256:K1',
  createdAt: DateTime.utc(2026, 12, 30),
);

const _access = TerminalAccess(
  serverId: 's-1',
  keyId: 'k-1',
  host: '192.0.2.1',
  port: 2200,
  username: 'deploy',
  hostKey: keyA,
);

void main() {
  late AppDatabase db;
  late DbWorkspaceRepo config;
  late DbTerminalStore store;

  setUp(() async {
    db = memoryDb();
    config = DbWorkspaceRepo(db);
    store = DbTerminalStore(db);
    await config.saveServer(_server);
    await store.addKey(_key);
    await store.saveAccess(_access);
  });
  tearDown(() => db.close());

  test('keys and sign-ins read back as saved', () async {
    final key = (await store.keys()).single;
    expect(key.publicKey, _key.publicKey);
    expect(key.createdAt, _key.createdAt);
    final a = (await store.access('s-1'))!;
    expect('${a.target}', '${_access.target}');
    expect(a.keyId, 'k-1');
    expect(a.hostKey, keyA);

    // A cleared host key is really cleared.
    await store.saveAccess(a.withHostKey(null));
    expect((await store.access('s-1'))!.hostKey, isNull);
    expect(await store.accesses(), hasLength(1));
  });

  test('a key in use cannot be deleted, a free one can', () async {
    await expectLater(
      store.deleteKey('k-1'),
      throwsA(isA<KeyInUse>().having((e) => e.serverIds, 'servers', ['s-1'])),
    );
    expect(await store.keys(), hasLength(1));
    await store.deleteAccess('s-1');
    await store.deleteKey('k-1');
    expect(await store.keys(), isEmpty);
  });

  test('deleting the server deletes its sign-in, not the key', () async {
    await config.deleteServer('s-1');
    expect(await store.accesses(), isEmpty);
    expect(await store.keys(), hasLength(1));
  });

  test('editing or syncing the config keeps the sign-in', () async {
    await config.saveServer(_server);
    await config.replace(await config.load());
    expect((await store.access('s-1'))?.username, 'deploy');
  });

  test('a reset keeps the address but asks for a new key', () async {
    await store.deleteAllKeys();
    expect(await store.keys(), isEmpty);
    final a = (await store.access('s-1'))!;
    expect(a.keyId, isNull);
    expect(a.username, 'deploy');
    expect(a.hostKey, keyA);
  });

  test('a database from the last release gains the tables', () async {
    final dir = await Directory.systemTemp.createTemp('aveska-migrate');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/aveska.sqlite');

    final old = AppDatabase(NativeDatabase(file));
    await DbWorkspaceRepo(old).saveServer(_server);
    // Schema 1 is today's schema without the two terminal tables.
    await old.customStatement('DROP TABLE terminal_credentials');
    await old.customStatement('DROP TABLE ssh_keys');
    await old.customStatement('PRAGMA user_version = 1');
    await old.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    expect((await DbWorkspaceRepo(upgraded).load()).servers, hasLength(1));
    final s = DbTerminalStore(upgraded);
    await s.addKey(_key);
    await s.saveAccess(_access);
    await DbWorkspaceRepo(upgraded).deleteServer('s-1');
    expect(await s.accesses(), isEmpty);
  });
}
