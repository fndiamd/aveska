import 'dart:async';
import 'dart:typed_data';

import 'host_keys.dart';

/// Where to connect. Kept separate from ServerConfig so this layer does not
/// depend on the app's models.
class SshTarget {
  const SshTarget({required this.host, required this.port, required this.user});

  final String host;
  final int port;
  final String user;

  @override
  String toString() => '$user@$host:$port';
}

/// Output of one command run on its own channel.
class CommandResult {
  const CommandResult({required this.exitCode, required this.stdout});

  /// Null when the server did not report one.
  final int? exitCode;
  final Uint8List stdout;
}

/// Decides whether to go on with the host key the server presented.
typedef HostKeyCheck = FutureOr<bool> Function(HostKey presented);

/// One open, authenticated SSH connection.
abstract interface class SshLink {
  /// Runs [command] on a new channel. Throws [SshConnectError] when the
  /// connection breaks or the command does not finish in time.
  Future<CommandResult> run(String command, {required Duration timeout});

  bool get isClosed;

  void close();
}

/// Opens [SshLink]s. The real one uses dartssh2; tests use a fake.
abstract interface class SshConnector {
  /// Connects, checks the host key with [verifyHostKey] before
  /// authenticating, and signs in with [privateKeyPem]. [hostKeyTypes] puts
  /// these key types first, so a server keeps showing the pinned type.
  ///
  /// Throws [SshConnectError].
  Future<SshLink> connect(
    SshTarget target, {
    required String privateKeyPem,
    required HostKeyCheck verifyHostKey,
    required Duration timeout,
    List<String> hostKeyTypes = const [],
  });
}

enum SshErrorKind {
  /// No answer, refused, name not found, or the connection dropped.
  unreachable,

  /// The server refused the phone's key.
  auth,

  /// [HostKeyCheck] returned false.
  hostKeyRejected,
}

class SshConnectError implements Exception {
  const SshConnectError(this.kind, [this.detail]);

  final SshErrorKind kind;

  /// Library message for debugging. Never shown to the user and never holds
  /// key material.
  final String? detail;

  @override
  String toString() =>
      'SshConnectError(${kind.name}${detail == null ? '' : ': $detail'})';
}
