import 'dart:convert';
import 'dart:isolate';

import '../ssh/key_store.dart';

/// A terminal private key as it is stored: the PEM exactly as imported, so
/// a passphrase-protected key stays encrypted, plus the passphrase only when
/// the user chose to save it.
class StoredKey {
  const StoredKey({required this.pem, this.passphrase});

  factory StoredKey.decode(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    return StoredKey(
      pem: json['pem'] as String,
      passphrase: json['passphrase'] as String?,
    );
  }

  final String pem;
  final String? passphrase;

  String encode() => jsonEncode({
    'pem': pem,
    if (passphrase != null) 'passphrase': passphrase,
  });

  /// Never prints the key.
  @override
  String toString() => 'StoredKey';
}

enum KeyVaultError {
  cancelled('Kunci belum terbuka. Coba lagi.'),
  unavailable(
    'Terminal butuh kunci layar HP. Aktifkan PIN, pola, atau sidik jari di '
    'setelan HP dulu. Di Android, butuh versi 9 ke atas; versi 9 dan 10 '
    'juga butuh sidik jari atau wajah terdaftar.',
  ),
  unreadable(
    'Key tidak bisa dibaca lagi, misalnya karena kunci layar HP berubah. '
    'Impor ulang atau buat key baru.',
  );

  const KeyVaultError(this.message);

  final String message;
}

class KeyVaultFailure implements Exception {
  const KeyVaultFailure(this.error, [this.detail]);

  final KeyVaultError error;

  /// Platform message for the details line. Holds no key material.
  final String? detail;

  @override
  String toString() => 'KeyVaultFailure(${error.name})';
}

/// Where terminal private keys rest. The phone's vault asks for biometrics
/// or the screen lock in the Keystore or Keychain itself, on every
/// [readAll] and [write]. Methods throw [KeyVaultFailure].
abstract interface class TerminalKeyVault {
  /// All keys by id, after one unlock.
  Future<Map<String, StoredKey>> readAll();

  Future<void> write(String id, StoredKey key);

  Future<void> delete(String id);

  /// Deletes every key, including ones that can no longer be read.
  Future<void> reset();
}

class MemoryTerminalKeyVault implements TerminalKeyVault {
  final Map<String, StoredKey> values = {};

  /// Number of unlocks asked from the user. For tests.
  int unlocks = 0;

  /// Thrown by the next calls, if set.
  KeyVaultFailure? failure;

  @override
  Future<Map<String, StoredKey>> readAll() async {
    unlocks++;
    if (failure case final f?) throw f;
    return {...values};
  }

  @override
  Future<void> write(String id, StoredKey key) async {
    if (failure case final f?) throw f;
    values[id] = key;
  }

  @override
  Future<void> delete(String id) async => values.remove(id);

  @override
  Future<void> reset() async {
    failure = null;
    values.clear();
  }
}

/// Decrypts a PEM. Throws [KeyImportFailure].
typedef KeyOpener = Future<String> Function(String pem, String? passphrase);

/// Off the UI thread: a passphrase is slow to check on purpose.
Future<String> openKeyInBackground(String pem, String? passphrase) =>
    Isolate.run(() => parsePrivateKey(pem, passphrase: passphrase).pem);

/// Unlocked terminal keys. They are in memory only between [unlock] and
/// [lock]; the sessions lock it when the last tab closes and when the app
/// locks.
class TerminalKeyring {
  TerminalKeyring(this.vault, {this.opener = openKeyInBackground});

  final TerminalKeyVault vault;
  final KeyOpener opener;

  Map<String, StoredKey>? _keys;

  /// Decrypted PEMs of keys used since the unlock.
  final Map<String, String> _opened = {};
  Future<void>? _unlocking;

  bool get isOpen => _keys != null;

  /// Asks the user once; calls meanwhile share the same prompt.
  Future<void> unlock() {
    if (isOpen) return Future.value();
    return _unlocking ??= _unlock().whenComplete(() => _unlocking = null);
  }

  Future<void> _unlock() async => _keys = await vault.readAll();

  void lock() {
    _keys = null;
    _opened.clear();
  }

  /// The decrypted private key [id]. Throws [KeyVaultFailure], or
  /// [KeyImportFailure] when a passphrase is missing or wrong. A correct
  /// passphrase is not asked again until [lock].
  Future<String> privateKey(String id, {String? passphrase}) async {
    final keys = _keys;
    if (keys == null) throw const KeyVaultFailure(KeyVaultError.cancelled);
    if (_opened[id] case final pem?) return pem;
    final stored = keys[id];
    if (stored == null) throw const KeyVaultFailure(KeyVaultError.unreadable);
    final pem = await opener(stored.pem, passphrase ?? stored.passphrase);
    // Locked while decrypting: do not keep it.
    if (identical(_keys, keys)) _opened[id] = pem;
    return pem;
  }

  Future<void> add(String id, StoredKey key) async {
    await vault.write(id, key);
    _keys?[id] = key;
  }

  Future<void> remove(String id) async {
    await vault.delete(id);
    _keys?.remove(id);
    _opened.remove(id);
  }

  Future<void> reset() async {
    await vault.reset();
    lock();
  }
}
