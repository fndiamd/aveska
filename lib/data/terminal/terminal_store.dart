import 'package:drift/drift.dart';

import '../local/database.dart';
import '../ssh/host_keys.dart';
import 'terminal_models.dart';

/// A key that servers still use cannot be deleted.
class KeyInUse implements Exception {
  const KeyInUse(this.serverIds);

  final List<String> serverIds;

  @override
  String toString() => 'KeyInUse(${serverIds.length})';
}

/// Terminal keys (public parts) and the terminal sign-in of each server.
abstract interface class TerminalStore {
  /// Oldest first.
  Future<List<SshKeyInfo>> keys();

  Future<void> addKey(SshKeyInfo key);

  /// Throws [KeyInUse].
  Future<void> deleteKey(String id);

  /// Drops every key and clears it from the servers that used it. Their
  /// address, user, and approved host key stay.
  Future<void> deleteAllKeys();

  Future<List<TerminalAccess>> accesses();

  Future<TerminalAccess?> access(String serverId);

  Future<void> saveAccess(TerminalAccess access);

  Future<void> deleteAccess(String serverId);
}

class MemoryTerminalStore implements TerminalStore {
  final Map<String, SshKeyInfo> _keys = {};
  final Map<String, TerminalAccess> _accesses = {};

  @override
  Future<List<SshKeyInfo>> keys() async => [..._keys.values];

  @override
  Future<void> addKey(SshKeyInfo key) async => _keys[key.id] = key;

  @override
  Future<void> deleteKey(String id) async {
    final users = [
      for (final a in _accesses.values)
        if (a.keyId == id) a.serverId,
    ];
    if (users.isNotEmpty) throw KeyInUse(users);
    _keys.remove(id);
  }

  @override
  Future<void> deleteAllKeys() async {
    _accesses.updateAll((_, a) => a.withoutKey());
    _keys.clear();
  }

  @override
  Future<List<TerminalAccess>> accesses() async => [..._accesses.values];

  @override
  Future<TerminalAccess?> access(String serverId) async => _accesses[serverId];

  @override
  Future<void> saveAccess(TerminalAccess access) async =>
      _accesses[access.serverId] = access;

  @override
  Future<void> deleteAccess(String serverId) async =>
      _accesses.remove(serverId);
}

/// [TerminalStore] on the local database. A server's sign-in goes with the
/// server (foreign key, ON DELETE CASCADE).
class DbTerminalStore implements TerminalStore {
  DbTerminalStore(this.db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _now;

  static int _seconds(DateTime t) => t.toUtc().millisecondsSinceEpoch ~/ 1000;

  @override
  Future<List<SshKeyInfo>> keys() async {
    final rows = await (db.select(
      db.sshKeys,
    )..orderBy([(t) => OrderingTerm(expression: t.createdAt)])).get();
    return [
      for (final r in rows)
        SshKeyInfo(
          id: r.id,
          name: r.name,
          type: r.type,
          publicKey: r.publicKey,
          fingerprint: r.fingerprint,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            r.createdAt * 1000,
            isUtc: true,
          ),
        ),
    ];
  }

  @override
  Future<void> addKey(SshKeyInfo key) => db
      .into(db.sshKeys)
      .insert(
        SshKeyRow(
          id: key.id,
          name: key.name,
          type: key.type,
          publicKey: key.publicKey,
          fingerprint: key.fingerprint,
          createdAt: _seconds(key.createdAt),
        ),
      );

  @override
  Future<void> deleteKey(String id) => db.transaction(() async {
    final users = await (db.select(
      db.terminalCredentials,
    )..where((t) => t.keyId.equals(id))).get();
    if (users.isNotEmpty) {
      throw KeyInUse([for (final u in users) u.serverId]);
    }
    await (db.delete(db.sshKeys)..where((t) => t.id.equals(id))).go();
  });

  @override
  Future<void> deleteAllKeys() => db.transaction(() async {
    await db
        .update(db.terminalCredentials)
        .write(const TerminalCredentialsCompanion(keyId: Value(null)));
    await db.delete(db.sshKeys).go();
  });

  TerminalAccess _access(TerminalCredentialRow r) {
    final type = r.hostKeyType;
    final fingerprint = r.hostFingerprint;
    return TerminalAccess(
      serverId: r.serverId,
      keyId: r.keyId,
      host: r.host,
      port: r.port,
      username: r.username,
      hostKey: type == null || fingerprint == null
          ? null
          : HostKey(type: type, fingerprint: fingerprint),
    );
  }

  @override
  Future<List<TerminalAccess>> accesses() async => [
    for (final r in await db.select(db.terminalCredentials).get()) _access(r),
  ];

  @override
  Future<TerminalAccess?> access(String serverId) async {
    final row = await (db.select(
      db.terminalCredentials,
    )..where((t) => t.serverId.equals(serverId))).getSingleOrNull();
    return row == null ? null : _access(row);
  }

  @override
  Future<void> saveAccess(TerminalAccess a) {
    final now = _seconds(_now());
    // Null values must clear old ones, not be skipped.
    final row = TerminalCredentialsCompanion(
      serverId: Value(a.serverId),
      keyId: Value(a.keyId),
      host: Value(a.host),
      port: Value(a.port),
      username: Value(a.username),
      hostKeyType: Value(a.hostKey?.type),
      hostFingerprint: Value(a.hostKey?.fingerprint),
      updatedAt: Value(now),
    );
    return db
        .into(db.terminalCredentials)
        .insert(
          row.copyWith(createdAt: Value(now)),
          onConflict: DoUpdate((_) => row),
        );
  }

  @override
  Future<void> deleteAccess(String serverId) => (db.delete(
    db.terminalCredentials,
  )..where((t) => t.serverId.equals(serverId))).go();
}
