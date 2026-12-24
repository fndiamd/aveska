@Tags(['sshd'])
library;

import 'dart:io';

import 'package:aveska/data/models/config.dart';
import 'package:aveska/data/repos/repos.dart';
import 'package:aveska/data/repos/ssh_server_repo.dart';
import 'package:aveska/data/ssh/dartssh2_connector.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/ssh/ssh_pool.dart';
import 'package:flutter_test/flutter_test.dart';

/// The phone against a real OpenSSH server running the released collector,
/// started by test/integration/start_sshd.sh. Runs in CI:
/// `flutter test --tags sshd test/integration`. Skipped without the
/// container.
final _env = Platform.environment;
final _host = _env['AVESKA_SSHD_HOST'];
final _skip = _host == null ? 'Butuh container sshd (start_sshd.sh)' : false;

String _key(String name) => File('test/fixtures/keys/$name').readAsStringSync();

ServerConfig _server({
  String id = 's1',
  String? port,
  String user = 'aveska',
}) => ServerConfig(
  id: id,
  workspaceId: 'w1',
  name: 'container',
  mode: ConnectionMode.ssh,
  host: _host ?? '127.0.0.1',
  port: int.parse(port ?? _env['AVESKA_SSHD_PORT'] ?? '2222'),
  user: user,
);

Matcher _failsWith(ServerFailureKind kind) =>
    throwsA(isA<ServerFailure>().having((f) => f.kind, 'kind', kind));

void main() {
  late MemoryHostKeyStore hostKeys;
  late SshServerRepo repo;

  SshServerRepo repoWith(String key) => SshServerRepo(
    SshPool(
      connector: const DartSsh2Connector(),
      keys: MemoryKeyStore(parsePrivateKey(_key(key)).pem),
      hostKeys: hostKeys,
    ),
  );

  setUp(() {
    hostKeys = MemoryHostKeyStore();
    repo = repoWith('ed25519');
  });

  tearDown(() => repo.closeAll());

  /// The collector samples every 2 s; the first query may come before it.
  Future<void> waitForSample(ServerConfig s) async {
    for (var i = 0; i < 30; i++) {
      try {
        await repo.snapshot(s);
        return;
      } on ServerFailure catch (f) {
        if (f.kind != ServerFailureKind.collectorError) rethrow;
        repo.retryNow();
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    fail('collector has no sample after 30 s');
  }

  test('add the server: fingerprint as ssh-keygen prints it', () async {
    final key = await repo.hostFingerprint(_server());
    expect(key.type, 'ssh-ed25519');
    expect(key.fingerprint, _env['AVESKA_SSHD_FP']);
    expect(await hostKeys.read('s1'), isNull);
  }, skip: _skip);

  test('reads snapshot, history, and version from the collector', () async {
    final s = _server();
    await repo.trustHost(s, await repo.hostFingerprint(s));
    await waitForSample(s);
    final snap = await repo.snapshot(s);
    expect(snap.host.name, isNotEmpty);
    expect(snap.resources.ram, isNotNull);
    final h = await repo.history(s, Metric.cpu, HistoryRange.hour);
    expect(h.points, isNotEmpty);
    // One connection for all of it.
    expect(repo.pool.openCount, 1);
  }, skip: _skip);

  test('a changed host key blocks the query', () async {
    final s = _server();
    await repo.trustHost(s, await repo.hostFingerprint(s));
    await waitForSample(s);

    // Same server id, now answered by a server with another host key.
    final moved = _server(port: _env['AVESKA_SSHD_ALT_PORT']);
    await expectLater(
      repo.snapshot(moved),
      throwsA(
        isA<ServerFailure>()
            .having((f) => f.kind, 'kind', ServerFailureKind.hostKeyChanged)
            .having(
              (f) => f.hostKey?.presented.fingerprint,
              'presented',
              _env['AVESKA_SSHD_ALT_FP'],
            )
            .having(
              (f) => f.hostKey?.pinned?.fingerprint,
              'pinned',
              _env['AVESKA_SSHD_FP'],
            ),
      ),
    );
  }, skip: _skip);

  test('a key that is not registered', () async {
    repo = repoWith('ecdsa');
    await expectLater(
      repo.hostFingerprint(_server()),
      _failsWith(ServerFailureKind.auth),
    );
  }, skip: _skip);

  test('SSH works but no collector answers', () async {
    await expectLater(
      repo.hostFingerprint(_server(user: 'plain')),
      _failsWith(ServerFailureKind.noCollector),
    );
  }, skip: _skip);

  test('a closed port is a timeout', () async {
    await expectLater(
      repo.hostFingerprint(_server(port: '1')),
      _failsWith(ServerFailureKind.timeout),
    );
  }, skip: _skip);

  test('closeAll closes, the next read reconnects', () async {
    final s = _server();
    await repo.trustHost(s, await repo.hostFingerprint(s));
    await waitForSample(s);
    expect(repo.pool.openCount, 1);
    await repo.closeAll();
    expect(repo.pool.openCount, 0);
    await repo.snapshot(s);
    expect(repo.pool.openCount, 1);
  }, skip: _skip);

  test('the restricted key cannot run anything else', () async {
    final s = _server();
    await repo.trustHost(s, await repo.hostFingerprint(s));
    final r = await repo.pool.run('s1', targetOf(s), 'id');
    expect(r.exitCode, isNot(0));
    expect(String.fromCharCodes(r.stdout), contains('unknown_command'));
  }, skip: _skip);

  group('keys made by the app', () {
    final container = _env['AVESKA_SSHD_CONTAINER'] ?? 'aveska-sshd';

    /// `aveska key add` or `key remove` as root in the container: the
    /// command the app shows the user, run the way the user runs it.
    Future<void> collectorKey(List<String> args) async {
      final r = await Process.run('docker', [
        'exec',
        container,
        '/usr/local/bin/aveska',
        'key',
        ...args,
      ]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    }

    Future<String> sshKeygen(List<String> args) async {
      final r = await Process.run('ssh-keygen', args);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return (r.stdout as String).trim();
    }

    test('OpenSSH accepts the generated key pair', () async {
      final dir = await Directory.systemTemp.createTemp('aveska-key');
      addTearDown(() => dir.delete(recursive: true));
      final store = KeyStore(MemoryVault());
      final key = await store.generate();
      final pub = File('${dir.path}/hp.pub')
        ..writeAsStringSync('${key.publicKey}\n');
      final priv = File('${dir.path}/hp')
        ..writeAsStringSync((await store.pem())!);
      await Process.run('chmod', ['600', priv.path]);

      // ssh-keygen -l reads the public key and prints the same fingerprint.
      final listed = await sshKeygen(['-l', '-E', 'sha256', '-f', pub.path]);
      expect(listed.split(' ')[1], key.fingerprint);
      expect(listed, endsWith('(ED25519)'));
      // ssh-keygen -y reads the private key and derives the same public key.
      final derived = await sshKeygen(['-y', '-f', priv.path]);
      final parts = key.publicKey.split(' ');
      expect(derived.split(' ').take(2), parts.take(2));
    }, skip: _skip);

    test('second phone: key add on a server that has a collector', () async {
      final phone2 = KeyStore(MemoryVault());
      final key = await phone2.generate();
      final repo2 = SshServerRepo(
        SshPool(
          connector: const DartSsh2Connector(),
          keys: phone2,
          hostKeys: MemoryHostKeyStore(),
        ),
      );
      addTearDown(repo2.closeAll);
      final s = _server(id: 's2');
      await expectLater(
        repo2.hostFingerprint(s),
        _failsWith(ServerFailureKind.auth),
      );

      await collectorKey(['add', key.publicKey]);
      final fp = await repo2.hostFingerprint(s);
      expect(fp.fingerprint, _env['AVESKA_SSHD_FP']);
      await repo2.trustHost(s, fp);
      final snap = await repo2.snapshot(s);
      expect(snap.host.name, isNotEmpty);

      // The first phone still reads the same server.
      final first = _server();
      await repo.trustHost(first, await repo.hostFingerprint(first));
      await waitForSample(first);
      await collectorKey(['remove', key.fingerprint]);
    }, skip: _skip);

    test('a key change never cuts access', () async {
      final keys = KeyStore(MemoryVault());
      final old = await keys.generate();
      await collectorKey(['add', old.publicKey]);
      final rotating = SshServerRepo(
        SshPool(
          connector: const DartSsh2Connector(),
          keys: keys,
          hostKeys: hostKeys,
        ),
      );
      addTearDown(rotating.closeAll);
      final s = _server(id: 's3');
      await rotating.trustHost(s, await rotating.hostFingerprint(s));
      await rotating.snapshot(s);

      // New key made but not registered: the test fails, reads go on.
      final next = await keys.generate();
      await expectLater(
        rotating.checkPendingKey(s),
        _failsWith(ServerFailureKind.auth),
      );
      await rotating.closeAll();
      await rotating.snapshot(s);

      // Registered: the test passes, still on the old key until the switch.
      await collectorKey(['add', next.publicKey]);
      await rotating.checkPendingKey(s);
      expect((await keys.current())!.fingerprint, old.fingerprint);

      final oldPem = (await keys.pem())!;
      final retired = await keys.usePending();
      expect(retired!.fingerprint, old.fingerprint);
      await rotating.closeAll();
      await rotating.snapshot(s);

      // The removal command the app shows for the old key.
      await collectorKey(['remove', old.fingerprint]);
      await rotating.closeAll();
      await rotating.snapshot(s);

      // And the old key no longer signs in.
      final oldOnly = SshServerRepo(
        SshPool(
          connector: const DartSsh2Connector(),
          keys: MemoryKeyStore(oldPem),
          hostKeys: MemoryHostKeyStore(),
        ),
      );
      await expectLater(
        oldOnly.hostFingerprint(s),
        _failsWith(ServerFailureKind.auth),
      );
      await collectorKey(['remove', next.fingerprint]);
    }, skip: _skip);
  });
}
