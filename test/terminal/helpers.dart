import 'dart:io';

import 'package:aveska/data/clock.dart';
import 'package:aveska/data/providers.dart';
import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/terminal/terminal_keyring.dart';
import 'package:aveska/data/terminal/terminal_models.dart';
import 'package:aveska/data/terminal/terminal_store.dart';
import 'package:flutter_riverpod/misc.dart';

import '../ssh/fake_connector.dart';

/// Passphrase of the encrypted keys in test/fixtures/keys.
const fixturePassphrase = 'rahasia-tes';

String fixtureKey(String name) =>
    File('test/fixtures/keys/$name').readAsStringSync();

/// Without the background isolate, which never finishes in a fake clock.
Future<String> openKeyHere(String pem, String? passphrase) async =>
    parsePrivateKey(pem, passphrase: passphrase).pem;

class MovingClock extends Clock {
  MovingClock(this.value);

  DateTime value;

  @override
  DateTime now() => value;
}

/// The terminal's parts of the app with nothing real behind them.
class TerminalPhone {
  final store = MemoryTerminalStore();
  final vault = MemoryTerminalKeyVault();
  late final keyring = TerminalKeyring(vault, opener: openKeyHere);
  final connector = FakeConnector();

  List<Override> get overrides => [
    terminalStoreProvider.overrideWithValue(store),
    terminalKeyringProvider.overrideWithValue(keyring),
    terminalConnectorProvider.overrideWithValue(connector),
  ];

  Future<SshKeyInfo> addKey({
    String id = 'k1',
    String fixture = 'ed25519',
    String? savedPassphrase,
  }) async {
    final pem = fixtureKey(fixture);
    final parsed = parsePrivateKey(
      pem,
      passphrase: fixture.endsWith('_pass') ? fixturePassphrase : null,
    );
    vault.values[id] = StoredKey(pem: pem, passphrase: savedPassphrase);
    final info = SshKeyInfo(
      id: id,
      name: 'Laptop',
      type: parsed.key.type,
      publicKey: parsed.key.publicKey,
      fingerprint: parsed.key.fingerprint,
      createdAt: DateTime.utc(2026),
    );
    await store.addKey(info);
    return info;
  }

  /// Terminal access to [serverId], with its server listening on [host].
  Future<FakeServer> addAccess(
    String serverId,
    String host, {
    String? keyId = 'k1',
    HostKey? hostKey = keyA,
  }) async {
    await store.saveAccess(
      TerminalAccess(
        serverId: serverId,
        keyId: keyId,
        host: host,
        port: 22,
        username: 'deploy',
        hostKey: hostKey,
      ),
    );
    return connector.servers[host] ?? connector.add(host);
  }
}
