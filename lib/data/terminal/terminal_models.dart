import '../ssh/host_keys.dart';
import '../ssh/ssh_link.dart';

/// The monitoring user on every server. The terminal refuses it: its key is
/// restricted to the collector, and the two sign-ins stay apart.
const monitoringUser = 'aveska';

/// A terminal SSH key as screens and the database may see it: only public
/// parts. The private key lives in the keyring (terminal_keyring.dart).
class SshKeyInfo {
  const SshKeyInfo({
    required this.id,
    required this.name,
    required this.type,
    required this.publicKey,
    required this.fingerprint,
    required this.createdAt,
  });

  final String id;
  final String name;

  /// "ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", ...
  final String type;

  /// One authorized_keys line.
  final String publicKey;

  /// `SHA256:<base64>`.
  final String fingerprint;
  final DateTime createdAt;

  String get typeLabel => switch (type) {
    'ssh-ed25519' => 'Ed25519',
    'ssh-rsa' => 'RSA',
    _ when type.startsWith('ecdsa-') => 'ECDSA',
    _ => type,
  };
}

/// How the terminal signs in to one server. Never synced to the watcher.
class TerminalAccess {
  const TerminalAccess({
    required this.serverId,
    required this.keyId,
    required this.host,
    required this.port,
    required this.username,
    this.hostKey,
  });

  final String serverId;

  /// Null after the terminal keys were reset: the user picks a key again.
  final String? keyId;
  final String host;
  final int port;
  final String username;

  /// The approved host key, or null before the first approved connection.
  final HostKey? hostKey;

  SshTarget get target => SshTarget(host: host, port: port, user: username);

  TerminalAccess withHostKey(HostKey? key) => TerminalAccess(
    serverId: serverId,
    keyId: keyId,
    host: host,
    port: port,
    username: username,
    hostKey: key,
  );

  TerminalAccess withoutKey() => TerminalAccess(
    serverId: serverId,
    keyId: null,
    host: host,
    port: port,
    username: username,
    hostKey: hostKey,
  );
}
