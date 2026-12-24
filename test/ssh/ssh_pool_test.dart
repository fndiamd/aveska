import 'dart:async';

import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/ssh/ssh_link.dart';
import 'package:aveska/data/ssh/ssh_pool.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_connector.dart';

SshTarget target(String host, {int port = 22}) =>
    SshTarget(host: host, port: port, user: 'aveska');

void main() {
  late FakeConnector connector;
  late MemoryHostKeyStore hostKeys;
  late DateTime now;
  late SshPool pool;

  setUp(() {
    connector = FakeConnector();
    hostKeys = MemoryHostKeyStore();
    now = DateTime.utc(2026, 12, 24, 10);
    pool = SshPool(
      connector: connector,
      keys: MemoryKeyStore('PEM'),
      hostKeys: hostKeys,
      now: () => now,
    );
  });

  Future<void> pin(String id, HostKey key) => hostKeys.write(id, key);

  test('one connection per server, a new channel per query', () async {
    connector.add('a').answers['snapshot'] = '{}';
    await pin('s1', keyA);
    await pool.run('s1', target('a'), 'snapshot');
    await pool.run('s1', target('a'), 'snapshot');
    await pool.run('s1', target('a'), 'version');
    expect(connector.connects, 1);
    expect(connector.commands, ['snapshot', 'snapshot', 'version']);
    expect(pool.openCount, 1);
  });

  test('the pinned key type is asked for first', () async {
    connector.add('a').answers['snapshot'] = '{}';
    await pin('s1', keyA);
    await pool.run('s1', target('a'), 'snapshot');
    expect(connector.preferred.single, ['ssh-ed25519']);
  });

  group('host key', () {
    test('a changed host key blocks every query', () async {
      connector.add('a', hostKey: keyB).answers['snapshot'] = '{}';
      await pin('s1', keyA);
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(hours: 1));
        pool.retryNow();
        await expectLater(
          pool.run('s1', target('a'), 'snapshot'),
          throwsA(
            isA<HostKeyMismatch>()
                .having((e) => e.change.pinned, 'pinned', keyA)
                .having((e) => e.change.presented, 'presented', keyB),
          ),
        );
      }
      expect(connector.commands, isEmpty);
      expect(pool.openCount, 0);
    });

    test('a server without a pinned key is blocked too', () async {
      connector.add('a').answers['snapshot'] = '{}';
      await expectLater(
        pool.run('s1', target('a'), 'snapshot'),
        throwsA(
          isA<HostKeyMismatch>().having(
            (e) => e.change.pinned,
            'pinned',
            isNull,
          ),
        ),
      );
      expect(connector.commands, isEmpty);
    });

    test('another key type with the same fingerprint counts as changed', () {
      const other = HostKey(type: 'rsa-sha2-512', fingerprint: 'SHA256:AAAA');
      expect(keyA.matches(other), isFalse);
    });

    test('works again once the user approves the new key', () async {
      connector.add('a', hostKey: keyB).answers['snapshot'] = '{}';
      await pin('s1', keyA);
      await expectLater(
        pool.run('s1', target('a'), 'snapshot'),
        throwsA(isA<HostKeyMismatch>()),
      );
      await pin('s1', keyB);
      pool.forget('s1');
      await pool.run('s1', target('a'), 'snapshot');
      expect(connector.commands, ['snapshot']);
    });

    test('probe reports the presented key and pins nothing', () async {
      connector.add('a', hostKey: keyB).answers['version'] = '{}';
      final (key, _) = await pool.probe(target('a'), 'version');
      expect(key, keyB);
      expect(await hostKeys.read('s1'), isNull);
      expect(connector.links.single.isClosed, isTrue);
    });
  });

  test('without a device key nothing connects', () async {
    final p = SshPool(
      connector: connector,
      keys: MemoryKeyStore(),
      hostKeys: hostKeys,
    );
    connector.add('a');
    await expectLater(
      p.run('s1', target('a'), 'snapshot'),
      throwsA(isA<NoDeviceKey>()),
    );
    await expectLater(
      p.probe(target('a'), 'version'),
      throwsA(isA<NoDeviceKey>()),
    );
    expect(connector.connects, 0);
  });

  test('auth errors come through', () async {
    connector.add('a').refuse = SshErrorKind.auth;
    await pin('s1', keyA);
    await expectLater(
      pool.run('s1', target('a'), 'snapshot'),
      throwsA(
        isA<SshConnectError>().having((e) => e.kind, 'kind', SshErrorKind.auth),
      ),
    );
  });

  group('retries', () {
    setUp(() async {
      connector.add('a')
        ..answers['snapshot'] = '{}'
        ..refuse = SshErrorKind.unreachable;
      await pin('s1', keyA);
    });

    Future<void> fails() => expectLater(
      pool.run('s1', target('a'), 'snapshot'),
      throwsA(isA<SshConnectError>()),
    );

    test('wait longer after each failure, up to the maximum', () async {
      await fails();
      expect(connector.connects, 1);

      // Within 5 s the last error is repeated without connecting.
      now = now.add(const Duration(seconds: 4));
      await fails();
      expect(connector.connects, 1);

      now = now.add(const Duration(seconds: 2));
      await fails();
      expect(connector.connects, 2);

      // Second failure: 10 s.
      now = now.add(const Duration(seconds: 9));
      await fails();
      expect(connector.connects, 2);
      now = now.add(const Duration(seconds: 2));
      await fails();
      expect(connector.connects, 3);

      // Many failures later the wait stops at 5 minutes.
      for (var i = 0; i < 10; i++) {
        now = now.add(const Duration(hours: 1));
        await fails();
      }
      final before = connector.connects;
      now = now.add(const Duration(minutes: 5, seconds: 1));
      await fails();
      expect(connector.connects, before + 1);
    });

    test('retryNow skips the wait', () async {
      await fails();
      pool.retryNow();
      await fails();
      expect(connector.connects, 2);
    });

    test('success resets the wait', () async {
      await fails();
      connector.servers['a']!.refuse = null;
      now = now.add(const Duration(seconds: 6));
      await pool.run('s1', target('a'), 'snapshot');
      expect(connector.commands, ['snapshot']);
    });
  });

  test('a dropped connection is reopened once for the same query', () async {
    final server = connector.add('a')..answers['snapshot'] = '{}';
    await pin('s1', keyA);
    await pool.run('s1', target('a'), 'snapshot');
    server.dropNext = true;
    await pool.run('s1', target('a'), 'snapshot');
    expect(connector.connects, 2);
    expect(connector.commands, ['snapshot', 'snapshot']);
  });

  test('at most four connections are opened at once', () async {
    final gate = Completer<void>();
    final runs = <Future<void>>[];
    for (var i = 0; i < 7; i++) {
      connector.add('h$i')
        ..answers['snapshot'] = '{}'
        ..gate = gate;
      await pin('s$i', keyA);
      runs.add(pool.run('s$i', target('h$i'), 'snapshot'));
    }
    await pumpEventQueue();
    expect(connector.open, 4);
    gate.complete();
    await Future.wait(runs);
    expect(connector.maxOpenAtOnce, 4);
    expect(pool.openCount, 7);
  });

  test('closeAll closes every connection; the next query reconnects', () async {
    connector.add('a').answers['snapshot'] = '{}';
    connector.add('b').answers['snapshot'] = '{}';
    await pin('s1', keyA);
    await pin('s2', keyA);
    await pool.run('s1', target('a'), 'snapshot');
    await pool.run('s2', target('b'), 'snapshot');
    expect(pool.openCount, 2);

    await pool.closeAll();
    expect(pool.openCount, 0);
    expect(connector.links.every((l) => l.isClosed), isTrue);

    await pool.run('s1', target('a'), 'snapshot');
    expect(connector.connects, 3);
  });

  test('a connection that opens after closeAll is not kept', () async {
    final gate = Completer<void>();
    connector.add('a')
      ..answers['snapshot'] = '{}'
      ..gate = gate;
    await pin('s1', keyA);
    final run = pool.run('s1', target('a'), 'snapshot');
    await pumpEventQueue();
    await pool.closeAll();
    gate.complete();
    await run;
    expect(pool.openCount, 0);
    expect(connector.links.single.isClosed, isTrue);
  });

  test('a new address for the server starts a new connection', () async {
    connector.add('a').answers['snapshot'] = '{}';
    connector.add('b').answers['snapshot'] = '{}';
    await pin('s1', keyA);
    await pool.run('s1', target('a'), 'snapshot');
    await pool.run('s1', target('b'), 'snapshot');
    expect(connector.connects, 2);
    expect(connector.links.first.isClosed, isTrue);
  });
}
