import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'host_keys.dart';
import 'key_store.dart';
import 'ssh_link.dart';

/// The server presented another host key than the pinned one, or none is
/// pinned. Every query stays blocked until the user approves a key.
class HostKeyMismatch implements Exception {
  const HostKeyMismatch(this.change);

  final HostKeyChange change;

  @override
  String toString() => 'HostKeyMismatch';
}

/// The phone has no SSH key yet.
class NoDeviceKey implements Exception {
  const NoDeviceKey();

  @override
  String toString() => 'NoDeviceKey';
}

/// One SSH connection per server while the app is in the foreground; every
/// query runs on a new channel of it. At most [maxConnecting] connections
/// are being opened at once. After a failure the next automatic attempt
/// waits longer each time, from [firstRetry] up to [maxRetry].
class SshPool {
  SshPool({
    required this.connector,
    required this.keys,
    required this.hostKeys,
    DateTime Function()? now,
    this.maxConnecting = 4,
    this.timeout = const Duration(seconds: 10),
    this.firstRetry = const Duration(seconds: 5),
    this.maxRetry = const Duration(minutes: 5),
  }) : _now = now ?? DateTime.now;

  final SshConnector connector;
  final KeyStore keys;
  final HostKeyStore hostKeys;
  final int maxConnecting;
  final Duration timeout;
  final Duration firstRetry;
  final Duration maxRetry;
  final DateTime Function() _now;

  final _entries = <String, _Entry>{};
  final _waiting = Queue<Completer<void>>();
  int _connecting = 0;

  /// Bumped by [closeAll], so connections that finish opening afterwards
  /// are not kept.
  int _generation = 0;

  /// Number of servers with an open connection. For tests.
  int get openCount =>
      _entries.values.where((e) => e.link?.isClosed == false).length;

  /// Runs [command] on server [serverId] at [target]. Throws
  /// [SshConnectError], [HostKeyMismatch], or [NoDeviceKey].
  Future<CommandResult> run(
    String serverId,
    SshTarget target,
    String command,
  ) async {
    final generation = _generation;
    final entry = _entry(serverId, target);
    final reused = entry.link?.isClosed == false;
    var link = await _link(serverId, entry);
    try {
      return await _runOn(entry, link, command);
    } on SshConnectError catch (e) {
      // A connection kept from earlier may have been dropped by the server
      // or the network; try once more on a fresh one before counting it as
      // a failure.
      if (!reused || e.kind != SshErrorKind.unreachable) {
        _failed(entry, e);
        rethrow;
      }
      link = await _link(serverId, entry);
      try {
        return await _runOn(entry, link, command);
      } on Object catch (e) {
        _failed(entry, e);
        rethrow;
      }
    } finally {
      // closeAll ran while this query was in flight.
      if (generation != _generation) link.close();
    }
  }

  /// Connects to [target] without a pinned host key, runs [command], and
  /// closes. Returns the host key the server presented, so the user can
  /// compare it before saving. Throws like [run].
  Future<(HostKey, CommandResult)> probe(
    SshTarget target,
    String command,
  ) async {
    final pem = await keys.pem();
    if (pem == null) throw const NoDeviceKey();
    HostKey? seen;
    final link = await _limited(
      () => connector.connect(
        target,
        privateKeyPem: pem,
        timeout: timeout,
        verifyHostKey: (presented) {
          seen = presented;
          return true;
        },
      ),
    );
    try {
      final result = await link.run(command, timeout: timeout);
      return (seen!, result);
    } finally {
      link.close();
    }
  }

  /// Signs in to server [serverId] with [privateKeyPem] instead of the key
  /// in use, runs [command] on that one-off connection, and closes it. The
  /// host key must match the pinned one. For testing a new key during a key
  /// change; the pool's own connection is not touched. Throws like [run].
  Future<CommandResult> runWithKey(
    String serverId,
    SshTarget target,
    String privateKeyPem,
    String command,
  ) async {
    final link = await _connectPinned(serverId, target, privateKeyPem);
    try {
      return await link.run(command, timeout: timeout);
    } finally {
      link.close();
    }
  }

  /// Drops the waits between retries, for a refresh the user asked for.
  void retryNow() {
    for (final e in _entries.values) {
      e.retryAt = null;
    }
  }

  /// Closes every connection. Waits between retries are kept.
  Future<void> closeAll() async {
    _generation++;
    for (final e in _entries.values) {
      e.link?.close();
      e.link = null;
      e.connecting = null;
    }
  }

  /// Closes the server's connection and forgets its failures, after its
  /// host key or address changed or it was removed.
  void forget(String serverId) {
    final e = _entries.remove(serverId);
    e?.link?.close();
  }

  _Entry _entry(String serverId, SshTarget target) {
    final e = _entries[serverId];
    if (e != null && e.target.toString() == target.toString()) return e;
    e?.link?.close();
    return _entries[serverId] = _Entry(target);
  }

  Future<SshLink> _link(String serverId, _Entry entry) async {
    final open = entry.link;
    if (open != null && !open.isClosed) return open;
    entry.link = null;
    final pending = entry.connecting;
    if (pending != null) return pending;
    final retryAt = entry.retryAt;
    final error = entry.lastError;
    if (retryAt != null && error != null && _now().isBefore(retryAt)) {
      throw error;
    }
    final generation = _generation;
    final future = _open(serverId, entry);
    entry.connecting = future;
    try {
      final link = await future;
      entry.failures = 0;
      entry.retryAt = null;
      entry.lastError = null;
      if (generation == _generation) entry.link = link;
      return link;
    } on Object catch (e) {
      _failed(entry, e);
      rethrow;
    } finally {
      if (identical(entry.connecting, future)) entry.connecting = null;
    }
  }

  Future<CommandResult> _runOn(
    _Entry entry,
    SshLink link,
    String command,
  ) async {
    try {
      return await link.run(command, timeout: timeout);
    } on Object {
      if (identical(entry.link, link)) entry.link = null;
      link.close();
      rethrow;
    }
  }

  void _failed(_Entry entry, Object error) {
    entry.failures++;
    entry.lastError = error;
    final factor = math.pow(2, math.min(entry.failures - 1, 16)).toInt();
    final wait = firstRetry * factor;
    entry.retryAt = _now().add(wait > maxRetry ? maxRetry : wait);
  }

  Future<SshLink> _open(String serverId, _Entry entry) async {
    final pem = await keys.pem();
    if (pem == null) throw const NoDeviceKey();
    return _connectPinned(serverId, entry.target, pem);
  }

  Future<SshLink> _connectPinned(
    String serverId,
    SshTarget target,
    String pem,
  ) async {
    final pinned = await hostKeys.read(serverId);
    HostKeyChange? change;
    try {
      return await _limited(
        () => connector.connect(
          target,
          privateKeyPem: pem,
          timeout: timeout,
          hostKeyTypes: [if (pinned != null) pinned.type],
          verifyHostKey: (presented) {
            if (pinned != null && pinned.matches(presented)) return true;
            change = HostKeyChange(pinned: pinned, presented: presented);
            return false;
          },
        ),
      );
    } on SshConnectError catch (e) {
      final c = change;
      if (e.kind == SshErrorKind.hostKeyRejected && c != null) {
        throw HostKeyMismatch(c);
      }
      rethrow;
    }
  }

  Future<T> _limited<T>(Future<T> Function() task) async {
    while (_connecting >= maxConnecting) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _connecting++;
    try {
      return await task();
    } finally {
      _connecting--;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }
}

class _Entry {
  _Entry(this.target);

  /// A different target for the same server starts a fresh entry.
  final SshTarget target;

  SshLink? link;
  Future<SshLink>? connecting;
  int failures = 0;
  DateTime? retryAt;
  Object? lastError;
}
