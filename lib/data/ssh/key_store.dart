import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:pinenacl/ed25519.dart' as ed25519;

/// Where the phone's SSH key came from.
enum KeyOrigin { app, imported }

/// The phone's SSH key as screens may see it: only public parts.
class DeviceKey {
  const DeviceKey({
    required this.type,
    required this.publicKey,
    required this.fingerprint,
    this.origin = KeyOrigin.imported,
  });

  /// "ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", ...
  final String type;

  /// One authorized_keys line: type, base64 blob, and comment if any.
  final String publicKey;

  /// `SHA256:<base64>`, as `ssh-keygen -l` prints it.
  final String fingerprint;

  final KeyOrigin origin;

  DeviceKey withOrigin(KeyOrigin origin) => DeviceKey(
    type: type,
    publicKey: publicKey,
    fingerprint: fingerprint,
    origin: origin,
  );
}

enum KeyImportError {
  /// Not an OpenSSH, PKCS#1 RSA, or SEC1 EC private key.
  unreadable('Bukan private key OpenSSH yang bisa dibaca.'),

  /// The .pub file was pasted instead.
  publicKey(
    'Ini public key. Tempel private key, yaitu file tanpa akhiran .pub.',
  ),

  /// Encrypted and no passphrase given.
  needsPassphrase('Key ini memakai passphrase. Isi passphrase-nya.'),

  /// Passphrase given but wrong.
  wrongPassphrase('Passphrase salah.'),

  /// The file holds more than one key.
  severalKeys('File berisi lebih dari satu key. Impor satu key saja.'),

  /// A key type this app cannot sign with.
  unsupported('Jenis key ini belum didukung. Pakai Ed25519.');

  const KeyImportError(this.message);

  final String message;
}

class KeyImportFailure implements Exception {
  const KeyImportFailure(this.error);

  final KeyImportError error;

  @override
  String toString() => 'KeyImportFailure(${error.name})';
}

/// A private key ready to store: decrypted and re-encoded as an unencrypted
/// OpenSSH PEM, so the passphrase is never kept. Secure storage protects it.
class ParsedKey {
  const ParsedKey({required this.pem, required this.key});

  final String pem;
  final DeviceKey key;

  /// Never prints the private key.
  @override
  String toString() => 'ParsedKey(${key.fingerprint})';
}

final _publicKeyLine = RegExp(
  r'^(ssh-|ecdsa-|sk-|-----BEGIN PUBLIC KEY|---- BEGIN SSH2 PUBLIC)',
);

/// Reads a pasted private key. Throws [KeyImportFailure]. Error messages
/// never repeat any part of the input.
ParsedKey parsePrivateKey(String text, {String? passphrase}) {
  final pemText = text.trim();
  if (_publicKeyLine.hasMatch(pemText)) {
    throw const KeyImportFailure(KeyImportError.publicKey);
  }
  final pass = (passphrase == null || passphrase.isEmpty) ? null : passphrase;
  final bool encrypted;
  try {
    encrypted = SSHKeyPair.isEncryptedPem(pemText);
  } on UnsupportedError {
    throw const KeyImportFailure(KeyImportError.unsupported);
  } on Object {
    throw const KeyImportFailure(KeyImportError.unreadable);
  }
  if (encrypted && pass == null) {
    throw const KeyImportFailure(KeyImportError.needsPassphrase);
  }
  final List<SSHKeyPair> pairs;
  try {
    pairs = SSHKeyPair.fromPem(pemText, pass);
  } on UnsupportedError {
    throw const KeyImportFailure(KeyImportError.unsupported);
  } on Object {
    // OpenSSH keys report a wrong passphrase as SSHKeyDecryptError, PKCS#1
    // and SEC1 keys only as a key that does not decode.
    throw KeyImportFailure(
      encrypted ? KeyImportError.wrongPassphrase : KeyImportError.unreadable,
    );
  }
  if (pairs.isEmpty) throw const KeyImportFailure(KeyImportError.unreadable);
  if (pairs.length > 1) {
    throw const KeyImportFailure(KeyImportError.severalKeys);
  }
  final pair = pairs.single;
  final String pem;
  try {
    pem = pair.toPem();
  } on Object {
    throw const KeyImportFailure(KeyImportError.unsupported);
  }
  return ParsedKey(pem: pem, key: describeKey(pair));
}

/// Public description of [pair].
DeviceKey describeKey(SSHKeyPair pair) {
  final blob = pair.toPublicKey().encode();
  final type = SSHHostKey.getType(blob);
  final comment = pair.comment?.trim() ?? '';
  final b64 = base64.encode(blob);
  return DeviceKey(
    type: type,
    publicKey: comment.isEmpty ? '$type $b64' : '$type $b64 $comment',
    fingerprint: fingerprintOf(blob),
  );
}

/// OpenSSH fingerprint of a public key blob in wire format.
String fingerprintOf(List<int> blob) =>
    'SHA256:${base64.encode(sha256.convert(blob).bytes).replaceAll('=', '')}';

/// Comment written into keys made on the phone.
const generatedKeyComment = 'aveska-hp';

/// A new Ed25519 key in OpenSSH format, as `ssh-keygen -t ed25519` makes
/// it. [seed] is for tests only; without it 32 random bytes come from the
/// system's secure random source.
ParsedKey generateEd25519({
  String comment = generatedKeyComment,
  List<int>? seed,
}) {
  final signing = seed == null
      ? ed25519.SigningKey.generate()
      : ed25519.SigningKey(seed: Uint8List.fromList(seed));
  final pair = OpenSSHEd25519KeyPair(
    Uint8List.fromList(signing.verifyKey.asTypedList),
    // Seed followed by the public key: the 64 bytes OpenSSH stores.
    Uint8List.fromList(signing.asTypedList),
    comment,
  );
  return ParsedKey(
    pem: pair.toPem(),
    key: describeKey(pair).withOrigin(KeyOrigin.app),
  );
}

/// Small secret strings by name: secure storage on the phone, a map in
/// tests.
abstract interface class SecretVault {
  Future<String?> read(String name);

  Future<void> write(String name, String value);

  Future<void> delete(String name);
}

class MemoryVault implements SecretVault {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String name) async => values[name];

  @override
  Future<void> write(String name, String value) async => values[name] = value;

  @override
  Future<void> delete(String name) async => values.remove(name);
}

/// The key in use, and during a key change the new key. Tahap 6 stored a
/// bare PEM under the same name; it reads as an imported key.
const _currentSlot = 'ssh.privateKey';
const _pendingSlot = 'ssh.pendingKey';

/// The phone's private keys. Only the SSH layer reads [pem] and
/// [pendingPem]; screens see [DeviceKey]s.
///
/// A key change keeps both keys: the current one stays in use until
/// [usePending], which the app calls only after the new key passed a test
/// on every server.
class KeyStore {
  KeyStore(this.vault);

  final SecretVault vault;

  Future<({String pem, KeyOrigin origin})?> _slot(String name) async {
    final raw = await vault.read(name);
    if (raw == null) return null;
    if (!raw.trimLeft().startsWith('{')) {
      return (pem: raw, origin: KeyOrigin.imported);
    }
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return (
      pem: json['pem'] as String,
      origin: KeyOrigin.values.byName(json['origin'] as String),
    );
  }

  Future<void> _store(String name, ParsedKey key) => vault.write(
    name,
    jsonEncode({'origin': key.key.origin.name, 'pem': key.pem}),
  );

  Future<DeviceKey?> _describe(String name) async {
    final s = await _slot(name);
    if (s == null) return null;
    return parsePrivateKey(s.pem).key.withOrigin(s.origin);
  }

  /// Public parts of the key in use, or null when there is none.
  Future<DeviceKey?> current() => _describe(_currentSlot);

  /// Public parts of the new key during a key change, or null.
  Future<DeviceKey?> pending() => _describe(_pendingSlot);

  /// The key in use as OpenSSH PEM, or null.
  Future<String?> pem() async => (await _slot(_currentSlot))?.pem;

  /// The new key as OpenSSH PEM, or null.
  Future<String?> pendingPem() async => (await _slot(_pendingSlot))?.pem;

  /// Makes a new Ed25519 key. With no key in use it becomes the key in use;
  /// otherwise it becomes the pending key of a key change.
  Future<DeviceKey> generate() async => _add(generateEd25519());

  /// Parses and stores a pasted key like [generate] does. Throws
  /// [KeyImportFailure] and then changes nothing.
  Future<DeviceKey> import(String text, {String? passphrase}) async =>
      _add(parsePrivateKey(text, passphrase: passphrase));

  Future<DeviceKey> _add(ParsedKey key) async {
    final inUse = await vault.read(_currentSlot);
    await _store(inUse == null ? _currentSlot : _pendingSlot, key);
    return key.key;
  }

  /// Ends a key change: the pending key becomes the key in use and the old
  /// one is forgotten. Returns the old key, whose removal from the servers
  /// the user is told about.
  Future<DeviceKey?> usePending() async {
    final next = await vault.read(_pendingSlot);
    if (next == null) throw StateError('no pending key');
    final old = await current();
    await vault.write(_currentSlot, next);
    await vault.delete(_pendingSlot);
    return old;
  }

  /// Cancels a key change; the key in use stays.
  Future<void> discardPending() => vault.delete(_pendingSlot);

  /// Forgets every key on the phone.
  Future<void> delete() async {
    await vault.delete(_pendingSlot);
    await vault.delete(_currentSlot);
  }
}

/// [KeyStore] in memory, for tests and sample data. [pem] is stored as is.
class MemoryKeyStore extends KeyStore {
  MemoryKeyStore([String? pem]) : super(MemoryVault()) {
    if (pem != null) _values[_currentSlot] = pem;
  }

  /// Starts with [key] in use, keeping its origin.
  MemoryKeyStore.withKey(ParsedKey key) : super(MemoryVault()) {
    _values[_currentSlot] = jsonEncode({
      'origin': key.key.origin.name,
      'pem': key.pem,
    });
  }

  Map<String, String> get _values => (vault as MemoryVault).values;
}
