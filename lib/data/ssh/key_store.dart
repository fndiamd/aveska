import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';

/// The phone's SSH key as screens may see it: only public parts.
class DeviceKey {
  const DeviceKey({
    required this.type,
    required this.publicKey,
    required this.fingerprint,
  });

  /// "ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", ...
  final String type;

  /// One authorized_keys line: type, base64 blob, and comment if any.
  final String publicKey;

  /// `SHA256:<base64>`, as `ssh-keygen -l` prints it.
  final String fingerprint;
}

enum KeyImportError {
  /// Not an OpenSSH, PKCS#1 RSA, or SEC1 EC private key.
  unreadable('Bukan private key OpenSSH yang bisa dibaca.'),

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
}

/// Reads a pasted private key. Throws [KeyImportFailure]. Error messages
/// never repeat any part of the input.
ParsedKey parsePrivateKey(String text, {String? passphrase}) {
  final pemText = text.trim();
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

/// Where the phone's private key lives. Only the SSH layer reads [pem].
abstract interface class KeyStore {
  /// Public parts of the stored key, or null when none is stored.
  Future<DeviceKey?> current();

  /// The stored private key as OpenSSH PEM, or null.
  Future<String?> pem();

  /// Parses and stores a pasted key, replacing any stored one. Throws
  /// [KeyImportFailure] and then keeps the stored key.
  Future<DeviceKey> import(String text, {String? passphrase});

  Future<void> delete();
}

class MemoryKeyStore implements KeyStore {
  MemoryKeyStore([this._pem]);

  String? _pem;

  @override
  Future<DeviceKey?> current() async {
    final p = _pem;
    return p == null ? null : describeKey(SSHKeyPair.fromPem(p).single);
  }

  @override
  Future<String?> pem() async => _pem;

  @override
  Future<DeviceKey> import(String text, {String? passphrase}) async {
    final parsed = parsePrivateKey(text, passphrase: passphrase);
    _pem = parsed.pem;
    return parsed.key;
  }

  @override
  Future<void> delete() async => _pem = null;
}
