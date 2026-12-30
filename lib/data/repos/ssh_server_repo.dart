import 'dart:convert';

import '../models/config.dart';
import '../models/json.dart';
import '../models/snapshot.dart';
import '../models/watcher_misc.dart';
import '../ssh/host_keys.dart';
import '../ssh/ssh_link.dart';
import '../ssh/ssh_pool.dart';
import 'repos.dart';

/// [ServerRepo] over SSH: runs the collector's fixed queries through
/// [SshPool] and keeps the newest snapshot of each server in memory, so a
/// server that stops answering still shows its last data.
class SshServerRepo implements ServerRepo, ConnectionControl {
  SshServerRepo(this.pool);

  final SshPool pool;
  final _last = <String, Snapshot>{};

  @override
  Future<Snapshot> snapshot(ServerConfig server) async {
    try {
      final snap = Snapshot.fromJson(await _query(server, 'snapshot'));
      _last[server.id] = snap;
      return snap;
    } on ServerFailure catch (f) {
      throw f.withLast(_last[server.id]);
    }
  }

  @override
  Future<MetricHistory> history(
    ServerConfig server,
    Metric metric,
    HistoryRange range,
  ) async => MetricHistory.fromJson(
    await _query(server, 'history ${metric.name} ${range.arg}'),
  );

  @override
  Future<ErrorReport> errors(ServerConfig server, String app) async {
    if (!collectorAppName.hasMatch(app)) {
      throw ArgumentError.value(app, 'app', 'bukan nama app collector');
    }
    return ErrorReport.fromJson(await _query(server, 'errors $app'));
  }

  @override
  Future<HostKey> hostFingerprint(ServerConfig server) async {
    final (key, result) = await _guard(
      () => pool.probe(targetOf(server), 'version'),
    );
    CollectorVersion.fromJson(_decode(result));
    return key;
  }

  @override
  Future<void> checkPendingKey(ServerConfig server) async {
    final pem = await pool.keys.pendingPem();
    if (pem == null) throw const ServerFailure(ServerFailureKind.noKey);
    final result = await _guard(
      () => pool.runWithKey(server.id, targetOf(server), pem, 'version'),
    );
    CollectorVersion.fromJson(_decode(result));
  }

  @override
  Future<void> trustHost(ServerConfig server, HostKey key) async {
    await pool.hostKeys.write(server.id, key);
    pool.forget(server.id);
  }

  /// Forgets everything about a removed server, its pinned host key too.
  Future<void> forget(String serverId) async {
    _last.remove(serverId);
    pool.forget(serverId);
    await pool.hostKeys.delete(serverId);
  }

  @override
  void retryNow() => pool.retryNow();

  @override
  Future<void> closeAll() => pool.closeAll();

  Future<Json> _query(ServerConfig server, String command) async {
    final result = await _guard(
      () => pool.run(server.id, targetOf(server), command),
    );
    return _decode(result);
  }
}

/// Collector app names, as docs/02-kontrak-data.md allows them.
final collectorAppName = RegExp(r'^[a-z0-9-]{1,40}$');

SshTarget targetOf(ServerConfig s) =>
    SshTarget(host: s.host, port: s.port, user: s.user);

/// Runs [task] and turns SSH errors into [ServerFailure].
Future<T> _guard<T>(Future<T> Function() task) async {
  try {
    return await task();
  } on HostKeyMismatch catch (e) {
    throw ServerFailure(ServerFailureKind.hostKeyChanged, hostKey: e.change);
  } on NoDeviceKey {
    throw const ServerFailure(ServerFailureKind.noKey);
  } on SshConnectError catch (e) {
    throw ServerFailure(switch (e.kind) {
      SshErrorKind.unreachable => ServerFailureKind.timeout,
      // Queries never ask for a shell.
      SshErrorKind.shellRefused => ServerFailureKind.timeout,
      SshErrorKind.auth => ServerFailureKind.auth,
      // Only probe accepts any key, and the pool reports a rejected key as
      // HostKeyMismatch; keep the safe reading anyway.
      SshErrorKind.hostKeyRejected => ServerFailureKind.hostKeyChanged,
    });
  }
}

/// Reads the collector's answer. A JSON error from the collector is
/// [ServerFailureKind.collectorError]; anything else that is not a JSON
/// object, or a non-zero exit, means the collector is not there (for
/// example "command not found").
Json decodeCollectorOutput(CommandResult r) => _decode(r);

Json _decode(CommandResult r) {
  Json? body;
  try {
    final v = jsonDecode(utf8.decode(r.stdout));
    if (v is Map<String, dynamic>) body = v;
  } on FormatException {
    body = null;
  }
  if (body != null && body['error'] is Map) {
    throw const ServerFailure(ServerFailureKind.collectorError);
  }
  if (body == null || r.exitCode != 0) {
    throw const ServerFailure(ServerFailureKind.noCollector);
  }
  if (body['v'] != contractVersion) {
    throw const ServerFailure(ServerFailureKind.collectorError);
  }
  return body;
}
