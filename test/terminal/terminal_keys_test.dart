import 'dart:io';

import 'package:aveska/data/platform/key_file.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/terminal/secure_key_vault.dart';
import 'package:aveska/data/terminal/terminal_keyring.dart';
import 'package:aveska/data/terminal/terminal_keys.dart';
import 'package:aveska/data/terminal/terminal_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Matcher _failsWith(KeyImportError error) =>
    throwsA(isA<KeyImportFailure>().having((f) => f.error, 'error', error));

Matcher _vaultFails(KeyVaultError error) =>
    throwsA(isA<KeyVaultFailure>().having((f) => f.error, 'error', error));

void main() {
  late TerminalPhone phone;
  late MemoryKeyStore monitoring;
  late TerminalKeys keys;

  setUp(() {
    phone = TerminalPhone();
    monitoring = MemoryKeyStore();
    var id = 0;
    keys = TerminalKeys(
      store: phone.store,
      keyring: phone.keyring,
      monitoring: monitoring,
      newId: () => 'k${++id}',
      now: () => DateTime.utc(2026, 12, 30),
    );
  });

  group('import', () {
    test('a protected key is stored encrypted, without passphrase', () async {
      final pem = fixtureKey('ed25519_pass');
      final info = await keys.import(
        'Laptop',
        pem,
        passphrase: fixturePassphrase,
      );
      final stored = phone.vault.values[info.id]!;
      expect(stored.pem.trim(), pem.trim());
      expect(stored.passphrase, isNull);
      expect(stored.encode(), isNot(contains(fixturePassphrase)));

      await phone.keyring.unlock();
      await expectLater(
        phone.keyring.privateKey(info.id),
        _failsWith(KeyImportError.needsPassphrase),
      );
      await expectLater(
        phone.keyring.privateKey(info.id, passphrase: 'salah'),
        _failsWith(KeyImportError.wrongPassphrase),
      );
      await phone.keyring.privateKey(info.id, passphrase: fixturePassphrase);
      // Not asked again until the lock.
      await phone.keyring.privateKey(info.id);
      phone.keyring.lock();
      await phone.keyring.unlock();
      await expectLater(
        phone.keyring.privateKey(info.id),
        _failsWith(KeyImportError.needsPassphrase),
      );
    });

    test('the passphrase is kept only when asked', () async {
      final info = await keys.import(
        'Laptop',
        fixtureKey('ed25519_pass'),
        passphrase: fixturePassphrase,
        savePassphrase: true,
      );
      expect(phone.vault.values[info.id]!.passphrase, fixturePassphrase);
      await phone.keyring.unlock();
      await phone.keyring.privateKey(info.id);
    });

    test('nothing is stored for a bad key', () async {
      await expectLater(
        keys.import('x', fixtureKey('ed25519.pub')),
        _failsWith(KeyImportError.publicKey),
      );
      await expectLater(
        keys.import('x', fixtureKey('ed25519_pass')),
        _failsWith(KeyImportError.needsPassphrase),
      );
      await expectLater(
        keys.import('x', fixtureKey('ed25519_pass'), passphrase: 'salah'),
        _failsWith(KeyImportError.wrongPassphrase),
      );
      expect(phone.vault.values, isEmpty);
      expect(await phone.store.keys(), isEmpty);
    });

    test('the monitoring key and duplicates are refused', () async {
      await monitoring.import(fixtureKey('ed25519'));
      await expectLater(
        keys.import('x', fixtureKey('ed25519')),
        throwsA(isA<KeyRejected>()),
      );
      await keys.import('Laptop', fixtureKey('ecdsa'));
      await expectLater(
        keys.import('Lagi', fixtureKey('ecdsa')),
        throwsA(isA<KeyRejected>()),
      );
      expect(phone.vault.values, hasLength(1));
    });
  });

  test('a generated key opens again and has its own comment', () async {
    final info = await keys.generate('HP');
    expect(info.publicKey, endsWith(' $terminalKeyComment'));
    await phone.keyring.unlock();
    final pem = await phone.keyring.privateKey(info.id);
    expect(parsePrivateKey(pem).key.fingerprint, info.fingerprint);
  });

  test('a phone without screen lock stores nothing', () async {
    phone.vault.failure = const KeyVaultFailure(KeyVaultError.unavailable);
    await expectLater(
      keys.generate('HP'),
      _vaultFails(KeyVaultError.unavailable),
    );
    expect(await phone.store.keys(), isEmpty);
  });

  test('an unusable vault starts over only when no key is lost', () async {
    phone.vault.failure = const KeyVaultFailure(KeyVaultError.unreadable);
    final info = await keys.generate('HP');
    expect(phone.vault.values, contains(info.id));

    phone.vault.failure = const KeyVaultFailure(KeyVaultError.unreadable);
    await expectLater(
      keys.generate('Lagi'),
      _vaultFails(KeyVaultError.unreadable),
    );
    expect(phone.vault.values, contains(info.id));
    await keys.reset();
    expect(phone.vault.values, isEmpty);
    expect(await phone.store.keys(), isEmpty);
    await keys.generate('Baru');
  });

  test('delete is refused while used, then removes both parts', () async {
    final info = await keys.generate('HP');
    await phone.addAccess('s1', 'vps', keyId: info.id);
    await expectLater(keys.delete(info.id), throwsA(isA<KeyInUse>()));
    expect(phone.vault.values, contains(info.id));
    await phone.store.deleteAccess('s1');
    await keys.delete(info.id);
    expect(phone.vault.values, isEmpty);
  });

  test('locked: no key can be read', () async {
    final info = await keys.generate('HP');
    await expectLater(
      phone.keyring.privateKey(info.id),
      _vaultFails(KeyVaultError.cancelled),
    );
  });

  test('plugin errors become reasons the user can act on', () {
    KeyVaultError of(String message, [Object? details]) => classifyVaultError(
      PlatformException(code: 'x', message: message, details: details),
    );
    expect(
      of('BIOMETRIC_UNAVAILABLE: Device has no PIN'),
      KeyVaultError.unavailable,
    );
    expect(
      of('Biometric authentication error [10]: Cancelled'),
      KeyVaultError.cancelled,
    );
    expect(
      of('Biometric authentication error [14]: No screen lock'),
      KeyVaultError.unavailable,
    );
    expect(of('Key permanently invalidated'), KeyVaultError.unreadable);
    expect(of('Code: -128', -128), KeyVaultError.cancelled);
    expect(of('Code: -26275', -26275), KeyVaultError.unreadable);
  });

  test('only the temporary copy of a picked file is deleted', () async {
    final root = await Directory.systemTemp.createTemp('aveska-pick');
    addTearDown(() => root.delete(recursive: true));
    final cache = await Directory('${root.path}/cache').create();
    final copy = await File('${cache.path}/id').writeAsString('x');
    final original = await File('${root.path}/id').writeAsString('x');
    await deleteTemporaryCopy(copy, temporary: cache);
    await deleteTemporaryCopy(original, temporary: cache);
    expect(copy.existsSync(), isFalse);
    expect(original.existsSync(), isTrue);
  });
}
