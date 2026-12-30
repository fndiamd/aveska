import '../ssh/key_store.dart';
import 'terminal_keyring.dart';
import 'terminal_models.dart';
import 'terminal_store.dart';

/// A key that may not be added, with the reason for the user.
class KeyRejected implements Exception {
  const KeyRejected(this.message);

  final String message;

  @override
  String toString() => 'KeyRejected';
}

/// Comment written into terminal keys made on the phone.
const terminalKeyComment = 'aveska-terminal';

/// Adds and removes terminal keys: the private part in the keyring, the
/// public part in the store.
class TerminalKeys {
  TerminalKeys({
    required this.store,
    required this.keyring,
    required this.monitoring,
    required this.newId,
    required this.now,
  });

  final TerminalStore store;
  final TerminalKeyring keyring;

  /// The monitoring key, which is never accepted here.
  final KeyStore monitoring;
  final String Function() newId;
  final DateTime Function() now;

  /// A new Ed25519 key. Throws [KeyVaultFailure].
  Future<SshKeyInfo> generate(String name) {
    final key = generateEd25519(comment: terminalKeyComment);
    return _add(name, key.key, StoredKey(pem: key.pem));
  }

  /// Stores a pasted key as it is, still encrypted if it has a passphrase.
  /// The passphrase proves the key can be opened and is kept only with
  /// [savePassphrase]. Throws [KeyImportFailure], [KeyRejected], or
  /// [KeyVaultFailure], and then changes nothing.
  Future<SshKeyInfo> import(
    String name,
    String text, {
    String? passphrase,
    bool savePassphrase = false,
  }) async {
    final parsed = parsePrivateKey(text, passphrase: passphrase);
    final pass = passphrase == null || passphrase.isEmpty ? null : passphrase;
    return _add(
      name,
      parsed.key,
      StoredKey(
        pem: '${text.trim()}\n',
        passphrase: savePassphrase ? pass : null,
      ),
    );
  }

  Future<SshKeyInfo> _add(String name, DeviceKey key, StoredKey stored) async {
    for (final own in [
      await monitoring.current(),
      await monitoring.pending(),
    ]) {
      if (own?.fingerprint == key.fingerprint) {
        throw const KeyRejected(
          'Ini key monitoring HP ini. Pakai key lain untuk terminal.',
        );
      }
    }
    for (final k in await store.keys()) {
      if (k.fingerprint == key.fingerprint) {
        throw KeyRejected('Key ini sudah tersimpan sebagai "${k.name}".');
      }
    }
    final info = SshKeyInfo(
      id: newId(),
      name: name,
      type: key.type,
      publicKey: key.publicKey,
      fingerprint: key.fingerprint,
      createdAt: now(),
    );
    try {
      await keyring.add(info.id, stored);
    } on KeyVaultFailure catch (f) {
      // With no key left to lose, a vault the phone made unusable is
      // simply started over.
      if (f.error != KeyVaultError.unreadable ||
          (await store.keys()).isNotEmpty) {
        rethrow;
      }
      await keyring.reset();
      await keyring.add(info.id, stored);
    }
    try {
      await store.addKey(info);
    } on Object {
      await keyring.remove(info.id);
      rethrow;
    }
    return info;
  }

  /// Throws [KeyInUse] while a server uses the key.
  Future<void> delete(String id) async {
    await store.deleteKey(id);
    await keyring.remove(id);
  }

  /// Starts over after the phone made the keys unreadable.
  Future<void> reset() async {
    await keyring.reset();
    await store.deleteAllKeys();
  }
}
