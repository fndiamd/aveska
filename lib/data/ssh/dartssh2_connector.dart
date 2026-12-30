import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'host_keys.dart';
import 'ssh_link.dart';

/// [SshConnector] on dartssh2. Host keys are always checked through
/// `onVerifyHostKey`: without it dartssh2 accepts any key.
class DartSsh2Connector implements SshConnector {
  const DartSsh2Connector();

  @override
  Future<SshLink> connect(
    SshTarget target, {
    required String privateKeyPem,
    required HostKeyCheck verifyHostKey,
    required Duration timeout,
    List<String> hostKeyTypes = const [],
  }) async {
    final List<SSHKeyPair> identities;
    try {
      identities = SSHKeyPair.fromPem(privateKeyPem);
    } on Object {
      // The stored key was checked on import; say nothing about its content.
      throw const SshConnectError(SshErrorKind.auth, 'stored key unreadable');
    }

    final deadline = DateTime.now().add(timeout);
    Duration left() {
      final d = deadline.difference(DateTime.now());
      return d.isNegative ? Duration.zero : d;
    }

    final SSHSocket socket;
    try {
      socket = await SSHSocket.connect(
        target.host,
        target.port,
        timeout: timeout,
      ).timeout(timeout);
    } on Object catch (e) {
      throw SshConnectError(SshErrorKind.unreachable, e.runtimeType.toString());
    }

    var rejected = false;
    final client = SSHClient(
      socket,
      username: target.user,
      identities: identities,
      algorithms: SSHAlgorithms(hostkey: preferHostKeyTypes(hostKeyTypes)),
      handshakeTimeout: left(),
      authTimeout: timeout,
      // Never ask for a password: the only accepted sign-in is the key.
      preferredAuthMethods: const [SSHAuthMethod.publicKey],
      onVerifyHostKey: (type, fingerprint) async {
        final ok = await verifyHostKey(
          HostKey(type: type, fingerprint: utf8.decode(fingerprint)),
        );
        if (!ok) rejected = true;
        return ok;
      },
    );

    try {
      await client.authenticated.timeout(left());
    } on Object catch (e) {
      client.close();
      if (rejected) {
        throw const SshConnectError(SshErrorKind.hostKeyRejected);
      }
      if (e is SSHAuthFailError) {
        throw const SshConnectError(SshErrorKind.auth);
      }
      throw SshConnectError(SshErrorKind.unreachable, e.runtimeType.toString());
    }
    return _Link(client);
  }
}

/// dartssh2's host key algorithms with [preferred] moved to the front, in
/// the given order. Unknown names are skipped.
List<SSHHostkeyType> preferHostKeyTypes(List<String> preferred) {
  final defaults = const SSHAlgorithms().hostkey;
  final first = [
    for (final name in preferred)
      ...defaults.where((t) => t.name == name).take(1),
  ];
  return [...first, ...defaults.where((t) => !first.contains(t))];
}

class _Link implements SshLink {
  _Link(this._client);

  final SSHClient _client;

  @override
  bool get isClosed => _client.isClosed;

  @override
  Future<CommandResult> run(String command, {required Duration timeout}) async {
    try {
      final r = await _client
          .runWithResult(command, stderr: false)
          .timeout(timeout);
      return CommandResult(
        exitCode: r.exitCode,
        stdout: Uint8List.fromList(r.stdout),
      );
    } on Object catch (e) {
      // A command that hangs or a broken channel leaves the connection in an
      // unknown state; the pool opens a fresh one next time.
      _client.close();
      throw SshConnectError(SshErrorKind.unreachable, e.runtimeType.toString());
    }
  }

  @override
  Future<ShellChannel> shell({
    required int columns,
    required int rows,
    required Duration timeout,
  }) async {
    try {
      final session = await _client
          .shell(
            pty: SSHPtyConfig(width: columns, height: rows),
          )
          .timeout(timeout);
      return _Shell(session, _client);
    } on SSHChannelRequestError catch (e) {
      throw SshConnectError(SshErrorKind.shellRefused, e.message);
    } on SSHChannelOpenError catch (e) {
      throw SshConnectError(SshErrorKind.shellRefused, e.description);
    } on Object catch (e) {
      throw SshConnectError(SshErrorKind.unreachable, e.runtimeType.toString());
    }
  }

  @override
  Future<bool> answers({required Duration timeout}) async {
    try {
      await _client.ping().timeout(timeout);
      return true;
    } on Object {
      return false;
    }
  }

  @override
  void close() => _client.close();
}

class _Shell implements ShellChannel {
  _Shell(this._session, SSHClient client) {
    // A dropped connection may end only the client; the errors both report
    // say nothing the user can act on.
    void ended(_) {
      if (!_done.isCompleted) _done.complete();
    }

    _session.done.then(ended, onError: ended);
    client.done.then(ended, onError: ended);
  }

  final SSHSession _session;
  final _done = Completer<void>();

  @override
  Stream<Uint8List> get output => _session.stdout;

  @override
  Future<void> get done => _done.future;

  @override
  void write(Uint8List data) {
    if (!_done.isCompleted) _session.write(data);
  }

  @override
  void resize(int columns, int rows) {
    if (!_done.isCompleted) _session.resizeTerminal(columns, rows);
  }
}
