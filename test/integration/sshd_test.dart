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
}
