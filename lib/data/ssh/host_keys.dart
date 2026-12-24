/// A server's host key as the phone remembers it: the negotiated key type
/// and the OpenSSH fingerprint (`SHA256:<base64>`).
class HostKey {
  const HostKey({required this.type, required this.fingerprint});

  /// Parses [encode]'s output; null for anything else.
  static HostKey? decode(String? value) {
    if (value == null) return null;
    final parts = value.split(' ');
    if (parts.length != 2 || !parts[1].startsWith('SHA256:')) return null;
    return HostKey(type: parts[0], fingerprint: parts[1]);
  }

  final String type;
  final String fingerprint;

  String encode() => '$type $fingerprint';

  /// Same key. The type is compared too, so a server that suddenly offers
  /// another kind of key is treated as changed.
  bool matches(HostKey other) =>
      type == other.type && fingerprint == other.fingerprint;

  @override
  bool operator ==(Object other) => other is HostKey && matches(other);

  @override
  int get hashCode => Object.hash(type, fingerprint);

  @override
  String toString() => encode();
}

/// What the user must compare when a server's identity changed. [pinned] is
/// null when no host key is on record for the server.
class HostKeyChange {
  const HostKeyChange({required this.pinned, required this.presented});

  final HostKey? pinned;
  final HostKey presented;
}

/// Pinned host keys by server id. Kept apart from the synced config: host
/// keys never go to the watcher.
abstract interface class HostKeyStore {
  Future<HostKey?> read(String serverId);

  Future<void> write(String serverId, HostKey key);

  Future<void> delete(String serverId);
}

class MemoryHostKeyStore implements HostKeyStore {
  final Map<String, HostKey> keys = {};

  @override
  Future<HostKey?> read(String serverId) async => keys[serverId];

  @override
  Future<void> write(String serverId, HostKey key) async =>
      keys[serverId] = key;

  @override
  Future<void> delete(String serverId) async => keys.remove(serverId);
}
