import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/ssh_link.dart';

const keyA = HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:AAAA');
const keyB = HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:BBBB');

/// A pretend server behind [FakeConnector].
class FakeServer {
  FakeServer({this.hostKey = keyA, Map<String, String>? answers})
    : answers = answers ?? {};

  HostKey hostKey;

  /// Output by command; a missing command exits 127 like a shell.
  final Map<String, String> answers;

  /// Error thrown by connect, if any.
  SshErrorKind? refuse;

  /// Holds connect until completed, to test parallel opens.
  Completer<void>? gate;

  /// Breaks the next command on an open link.
  bool dropNext = false;

  /// False once the network is gone but the phone has not noticed.
  bool reachable = true;

  /// Private keys allowed to sign in; null allows any.
  Set<String>? acceptedKeys;
}

class FakeConnector implements SshConnector {
  final servers = <String, FakeServer>{};
  final links = <FakeLink>[];
  final commands = <String>[];
  int connects = 0;
  int open = 0;
  int maxOpenAtOnce = 0;

  /// Host key types the pool asked for first, by connect.
  final preferred = <List<String>>[];

  /// Private key used, by connect.
  final keysUsed = <String>[];

  FakeServer add(String host, {HostKey hostKey = keyA}) =>
      servers[host] = FakeServer(hostKey: hostKey);

  @override
  Future<SshLink> connect(
    SshTarget target, {
    required String privateKeyPem,
    required HostKeyCheck verifyHostKey,
    required Duration timeout,
    List<String> hostKeyTypes = const [],
  }) async {
    connects++;
    preferred.add(hostKeyTypes);
    keysUsed.add(privateKeyPem);
    final server = servers[target.host];
    if (server == null) throw const SshConnectError(SshErrorKind.unreachable);
    open++;
    if (open > maxOpenAtOnce) maxOpenAtOnce = open;
    try {
      await server.gate?.future;
      final refuse = server.refuse;
      if (refuse == SshErrorKind.unreachable) {
        throw const SshConnectError(SshErrorKind.unreachable);
      }
      // As in SSH, the host key is checked before signing in.
      if (!await verifyHostKey(server.hostKey)) {
        throw const SshConnectError(SshErrorKind.hostKeyRejected);
      }
      if (refuse != null && refuse != SshErrorKind.shellRefused) {
        throw SshConnectError(refuse);
      }
      final accepted = server.acceptedKeys;
      if (accepted != null && !accepted.contains(privateKeyPem)) {
        throw const SshConnectError(SshErrorKind.auth);
      }
    } finally {
      open--;
    }
    final link = FakeLink(this, server);
    links.add(link);
    return link;
  }
}

class FakeLink implements SshLink {
  FakeLink(this.connector, this.server);

  final FakeConnector connector;
  final FakeServer server;

  @override
  bool isClosed = false;

  @override
  Future<CommandResult> run(String command, {required Duration timeout}) async {
    if (isClosed) throw const SshConnectError(SshErrorKind.unreachable);
    if (server.dropNext) {
      server.dropNext = false;
      isClosed = true;
      throw const SshConnectError(SshErrorKind.unreachable);
    }
    connector.commands.add(command);
    final out = server.answers[command];
    if (out == null) {
      return CommandResult(exitCode: 127, stdout: Uint8List.fromList(const []));
    }
    final failed = out.contains('"error"');
    return CommandResult(
      exitCode: failed ? 1 : 0,
      stdout: Uint8List.fromList(utf8.encode(out)),
    );
  }

  final shells = <FakeShell>[];

  @override
  Future<ShellChannel> shell({
    required int columns,
    required int rows,
    required Duration timeout,
  }) async {
    if (server.refuse == SshErrorKind.shellRefused) {
      throw const SshConnectError(SshErrorKind.shellRefused);
    }
    final shell = FakeShell()..resize(columns, rows);
    shells.add(shell);
    return shell;
  }

  @override
  Future<bool> answers({required Duration timeout}) async =>
      !isClosed && server.reachable;

  @override
  void close() {
    isClosed = true;
    for (final s in shells) {
      s.end();
    }
  }
}

/// A shell that shows what the test [say]s and records what was typed.
class FakeShell implements ShellChannel {
  final _output = StreamController<Uint8List>();
  final _done = Completer<void>();
  final typed = StringBuffer();
  final sizes = <(int, int)>[];

  void say(String text) => _output.add(Uint8List.fromList(utf8.encode(text)));

  /// The shell or its connection ends.
  void end() {
    if (_done.isCompleted) return;
    _done.complete();
    _output.close().ignore();
  }

  @override
  Stream<Uint8List> get output => _output.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void write(Uint8List data) => typed.write(utf8.decode(data));

  @override
  void resize(int columns, int rows) => sizes.add((columns, rows));
}
