import 'dart:io';

import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/repos/repos.dart';
import 'package:aveska/data/repos/ssh_server_repo.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/ssh/ssh_link.dart';
import 'package:aveska/data/ssh/ssh_pool.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_connector.dart';

String contract(String name) => File('contracts/$name').readAsStringSync();

const server = ServerConfig(
  id: 's1',
  workspaceId: 'w1',
  name: 'db-prod-1',
  mode: ConnectionMode.ssh,
  host: 'vps',
  port: 22,
  user: 'aveska',
);

Matcher failsWith(ServerFailureKind kind) =>
    throwsA(isA<ServerFailure>().having((f) => f.kind, 'kind', kind));

void main() {
  late FakeConnector connector;
  late FakeServer vps;
  late MemoryHostKeyStore hostKeys;
  late SshServerRepo repo;

  setUp(() async {
    connector = FakeConnector();
    vps = connector.add('vps');
    vps.answers.addAll({
      'snapshot': contract('snapshot.json'),
      'history cpu 24h': contract('history.json'),
      'errors portal-data': contract('errors.json'),
      'version': contract('version.json'),
    });
    hostKeys = MemoryHostKeyStore();
    await hostKeys.write('s1', keyA);
    repo = SshServerRepo(
      SshPool(
        connector: connector,
        keys: MemoryKeyStore('PEM'),
        hostKeys: hostKeys,
      ),
    );
  });

  test('reads the contract queries', () async {
    final snap = await repo.snapshot(server);
    expect(snap.host.name, isNotEmpty);
    final h = await repo.history(server, Metric.cpu, HistoryRange.day);
    expect(h.points, isNotEmpty);
    final e = await repo.errors(server, 'portal-data');
    expect(e.groups, isNotEmpty);
    expect(connector.commands, [
      'snapshot',
      'history cpu 24h',
      'errors portal-data',
    ]);
    expect(connector.connects, 1);
  });

  test('only sends app names the collector accepts', () async {
    await expectLater(
      repo.errors(server, 'app; rm -rf /'),
      throwsA(isA<ArgumentError>()),
    );
    expect(connector.commands, isEmpty);
  });

  group('failures follow the table in docs/05-mobile-app.md', () {
    test('timeout', () async {
      vps.refuse = SshErrorKind.unreachable;
      await expectLater(
        repo.snapshot(server),
        failsWith(ServerFailureKind.timeout),
      );
    });

    test('key not registered', () async {
      vps.refuse = SshErrorKind.auth;
      await expectLater(
        repo.snapshot(server),
        failsWith(ServerFailureKind.auth),
      );
    });

    test('host key changed, with both keys', () async {
      vps.hostKey = keyB;
      await expectLater(
        repo.snapshot(server),
        throwsA(
          isA<ServerFailure>()
              .having((f) => f.kind, 'kind', ServerFailureKind.hostKeyChanged)
              .having((f) => f.hostKey?.pinned, 'pinned', keyA)
              .having((f) => f.hostKey?.presented, 'presented', keyB),
        ),
      );
      expect(connector.commands, isEmpty);
    });

    test('collector missing: command not found', () async {
      vps.answers.remove('snapshot');
      await expectLater(
        repo.snapshot(server),
        failsWith(ServerFailureKind.noCollector),
      );
    });

    test('collector error JSON', () async {
      vps.answers['snapshot'] =
          '{"v": 1, "error": {"code": "unavailable", "message": "x"}}';
      await expectLater(
        repo.snapshot(server),
        failsWith(ServerFailureKind.collectorError),
      );
    });

    test('newer contract version', () async {
      vps.answers['snapshot'] = '{"v": 2}';
      await expectLater(
        repo.snapshot(server),
        failsWith(ServerFailureKind.collectorError),
      );
    });

    test('no key on the phone', () async {
      final r = SshServerRepo(
        SshPool(
          connector: connector,
          keys: MemoryKeyStore(),
          hostKeys: hostKeys,
        ),
      );
      await expectLater(r.snapshot(server), failsWith(ServerFailureKind.noKey));
    });
  });

  test('a failed read carries the last snapshot', () async {
    final first = await repo.snapshot(server);
    vps.refuse = SshErrorKind.unreachable;
    await repo.closeAll();
    repo.retryNow();
    await expectLater(
      repo.snapshot(server),
      throwsA(
        isA<ServerFailure>()
            .having((f) => f.kind, 'kind', ServerFailureKind.timeout)
            .having((f) => f.last?.sampledAt, 'last', first.sampledAt),
      ),
    );
  });

  group('adding a server', () {
    test('hostFingerprint checks the collector and pins nothing', () async {
      await hostKeys.delete('s1');
      vps.hostKey = keyB;
      expect(await repo.hostFingerprint(server), keyB);
      expect(await hostKeys.read('s1'), isNull);
      expect(connector.commands, ['version']);
    });

    test('hostFingerprint reports a missing collector', () async {
      vps.answers.remove('version');
      await expectLater(
        repo.hostFingerprint(server),
        failsWith(ServerFailureKind.noCollector),
      );
    });

    test('trustHost pins the key and unblocks queries', () async {
      vps.hostKey = keyB;
      await expectLater(
        repo.snapshot(server),
        failsWith(ServerFailureKind.hostKeyChanged),
      );
      await repo.trustHost(server, keyB);
      expect(await hostKeys.read('s1'), keyB);
      await repo.snapshot(server);
    });

    test('forget removes the pinned key', () async {
      await repo.forget('s1');
      expect(await hostKeys.read('s1'), isNull);
    });
  });

  group('checkPendingKey', () {
    late MemoryKeyStore keys;

    setUp(() async {
      keys = MemoryKeyStore();
      await keys.generate();
      repo = SshServerRepo(
        SshPool(connector: connector, keys: keys, hostKeys: hostKeys),
      );
    });

    test('without a key change there is nothing to test', () async {
      await expectLater(
        repo.checkPendingKey(server),
        failsWith(ServerFailureKind.noKey),
      );
    });

    test('a new key the server does not know fails as auth', () async {
      await keys.generate();
      vps.acceptedKeys = {(await keys.pem())!};
      await expectLater(
        repo.checkPendingKey(server),
        failsWith(ServerFailureKind.auth),
      );
      // The servers are still read with the old key.
      await repo.snapshot(server);
      expect(connector.keysUsed.last, await keys.pem());
    });

    test('a registered new key passes on its own connection', () async {
      await repo.snapshot(server);
      await keys.generate();
      final newPem = (await keys.pendingPem())!;
      vps.acceptedKeys = {(await keys.pem())!, newPem};
      await repo.checkPendingKey(server);
      expect(connector.keysUsed.last, newPem);
      expect(connector.commands.last, 'version');
      // The test link is closed; the pool's own connection stays open.
      expect(connector.links.last.isClosed, isTrue);
      expect(repo.pool.openCount, 1);
    });

    test('the host key must still match the pinned one', () async {
      await keys.generate();
      vps.hostKey = keyB;
      await expectLater(
        repo.checkPendingKey(server),
        failsWith(ServerFailureKind.hostKeyChanged),
      );
    });
  });
}
