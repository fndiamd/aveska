import 'dart:io';

import 'package:aveska/data/ssh/host_keys.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:flutter_test/flutter_test.dart';

const _dir = 'test/fixtures/keys';
const _pass = 'rahasia-tes';

String _read(String name) => File('$_dir/$name').readAsStringSync();

/// `ssh-keygen -l -E sha256` output saved with the fixtures.
final _fingerprints = {
  for (final line in File('$_dir/fingerprints.txt').readAsLinesSync())
    if (line.isNotEmpty) line.split(' ')[0]: line.split(' ')[1],
};

Matcher _fails(KeyImportError e) =>
    throwsA(isA<KeyImportFailure>().having((f) => f.error, 'error', e));

void main() {
  group('parsePrivateKey', () {
    test('Ed25519 without passphrase matches ssh-keygen', () {
      final p = parsePrivateKey(_read('ed25519'));
      expect(p.key.type, 'ssh-ed25519');
      expect(p.key.fingerprint, _fingerprints['ed25519']);
      // Same line ssh-keygen wrote to the .pub file.
      expect(p.key.publicKey, _read('ed25519.pub').trim());
    });

    test('encrypted Ed25519 with the right passphrase', () {
      final p = parsePrivateKey(_read('ed25519_pass'), passphrase: _pass);
      expect(p.key.fingerprint, _fingerprints['ed25519_pass']);
      expect(p.key.publicKey, _read('ed25519_pass.pub').trim());
    });

    test('the stored copy has no passphrase and reads back the same', () {
      final p = parsePrivateKey(_read('ed25519_pass'), passphrase: _pass);
      expect(p.pem, contains('BEGIN OPENSSH PRIVATE KEY'));
      final again = parsePrivateKey(p.pem);
      expect(again.key.fingerprint, p.key.fingerprint);
    });

    test('ECDSA and PKCS#1 RSA with passphrase', () {
      expect(
        parsePrivateKey(_read('ecdsa')).key.fingerprint,
        _fingerprints['ecdsa'],
      );
      expect(
        parsePrivateKey(
          _read('rsa_pem_pass'),
          passphrase: _pass,
        ).key.fingerprint,
        _fingerprints['rsa_pem_pass'],
      );
    });

    test('pasted with extra whitespace around it', () {
      final p = parsePrivateKey('\n  ${_read('ed25519')}\n\n');
      expect(p.key.fingerprint, _fingerprints['ed25519']);
    });

    test('asks for a missing passphrase', () {
      expect(
        () => parsePrivateKey(_read('ed25519_pass')),
        _fails(KeyImportError.needsPassphrase),
      );
      expect(
        () => parsePrivateKey(_read('rsa_pem_pass'), passphrase: ''),
        _fails(KeyImportError.needsPassphrase),
      );
    });

    test('a wrong passphrase', () {
      expect(
        () => parsePrivateKey(_read('ed25519_pass'), passphrase: 'salah'),
        _fails(KeyImportError.wrongPassphrase),
      );
      expect(
        () => parsePrivateKey(_read('rsa_pem_pass'), passphrase: 'salah'),
        _fails(KeyImportError.wrongPassphrase),
      );
    });

    test('a public key or text is refused without echoing it', () {
      for (final text in [
        _read('ed25519.pub'),
        'bukan key',
        '',
        '-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n'
            '-----END OPENSSH PRIVATE KEY-----',
      ]) {
        try {
          parsePrivateKey(text);
          fail('accepted: $text');
        } on KeyImportFailure catch (f) {
          expect(f.error, KeyImportError.unreadable);
          expect(f.toString(), isNot(contains('AAAA')));
        }
      }
    });
  });

  test('fingerprintOf matches OpenSSH formatting', () {
    expect(fingerprintOf(const []), startsWith('SHA256:'));
    expect(fingerprintOf(const []), isNot(contains('=')));
  });

  group('MemoryKeyStore', () {
    test('import, read back, delete', () async {
      final store = MemoryKeyStore();
      expect(await store.current(), isNull);
      final k = await store.import(_read('ed25519_pass'), passphrase: _pass);
      expect((await store.current())!.fingerprint, k.fingerprint);
      expect(await store.pem(), isNot(contains(_pass)));
      await store.delete();
      expect(await store.pem(), isNull);
    });

    test('a failed import keeps the stored key', () async {
      final store = MemoryKeyStore();
      await store.import(_read('ed25519'));
      await expectLater(
        store.import(_read('ed25519_pass')),
        throwsA(isA<KeyImportFailure>()),
      );
      expect((await store.current())!.fingerprint, _fingerprints['ed25519']);
    });
  });

  group('HostKey', () {
    test('encode and decode', () {
      const k = HostKey(type: 'ssh-ed25519', fingerprint: 'SHA256:abc+/x');
      expect(HostKey.decode(k.encode()), k);
      expect(HostKey.decode(null), isNull);
      expect(HostKey.decode('ssh-ed25519'), isNull);
      expect(HostKey.decode('ssh-ed25519 MD5:aa'), isNull);
    });
  });
}
