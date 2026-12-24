import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ssh/host_keys.dart';
import '../ssh/key_store.dart';

/// Android Keystore or iOS Keychain. Android backup is switched off in the
/// manifest, so neither the key nor the host keys leave the phone.
const secureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);

const _privateKey = 'ssh.privateKey';

class SecureKeyStore implements KeyStore {
  const SecureKeyStore([this.storage = secureStorage]);

  final FlutterSecureStorage storage;

  @override
  Future<String?> pem() => storage.read(key: _privateKey);

  @override
  Future<DeviceKey?> current() async {
    final p = await pem();
    if (p == null) return null;
    return parsePrivateKey(p).key;
  }

  @override
  Future<DeviceKey> import(String text, {String? passphrase}) async {
    final parsed = parsePrivateKey(text, passphrase: passphrase);
    await storage.write(key: _privateKey, value: parsed.pem);
    return parsed.key;
  }

  @override
  Future<void> delete() => storage.delete(key: _privateKey);
}

class SecureHostKeyStore implements HostKeyStore {
  const SecureHostKeyStore([this.storage = secureStorage]);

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
