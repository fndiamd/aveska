/// Progress of a key change: the servers where the new key passed its test.
/// Results are kept by the new key's fingerprint, so starting over with
/// another key starts from nothing.
abstract interface class KeyCheckStore {
  /// Ids of servers where the key with [fingerprint] passed.
  Future<Set<String>> passed(String fingerprint);

  Future<void> record(String serverId, String fingerprint, DateTime at);

  /// Forgets a server's result, after its test failed or it was removed.
  Future<void> forget(String serverId);

  Future<void> clear();
}

class MemoryKeyCheckStore implements KeyCheckStore {
  final Map<String, String> results = {};

  @override
  Future<Set<String>> passed(String fingerprint) async => {
    for (final e in results.entries)
      if (e.value == fingerprint) e.key,
  };

  @override
  Future<void> record(String serverId, String fingerprint, DateTime at) async =>
      results[serverId] = fingerprint;

  @override
  Future<void> forget(String serverId) async => results.remove(serverId);

  @override
  Future<void> clear() async => results.clear();
}
