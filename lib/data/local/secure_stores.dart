import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ssh/host_keys.dart';
import '../ssh/key_store.dart';

/// Android Keystore or iOS Keychain. Android backup is switched off in the
/// manifest, so the private keys never leave the phone.
const secureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);

/// [SecretVault] in secure storage, holding the phone's private keys.
class SecureVault implements SecretVault {
  const SecureVault([this.storage = secureStorage]);

  final FlutterSecureStorage storage;

  @override
  Future<String?> read(String name) => storage.read(key: name);

  @override
  Future<void> write(String name, String value) =>
      storage.write(key: name, value: value);

  @override
  Future<void> delete(String name) => storage.delete(key: name);
}

/// Host keys as Tahap 6 kept them in secure storage. Read only to move
/// them into the database (legacy_files.dart).
class LegacySecureHostKeyStore implements HostKeyStore {
  const LegacySecureHostKeyStore([this.storage = secureStorage]);

  final FlutterSecureStorage storage;

  String _name(String serverId) => 'ssh.hostKey.$serverId';

  @override
  Future<HostKey?> read(String serverId) async =>
      HostKey.decode(await storage.read(key: _name(serverId)));

  @override
  Future<void> write(String serverId, HostKey key) =>
      storage.write(key: _name(serverId), value: key.encode());

  @override
  Future<void> delete(String serverId) => storage.delete(key: _name(serverId));
}
