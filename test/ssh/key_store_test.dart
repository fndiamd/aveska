import 'dart:convert';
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
      for (final (text, error) in [
        (_read('ed25519.pub'), KeyImportError.publicKey),
        ('bukan key', KeyImportError.unreadable),
        ('', KeyImportError.unreadable),
        (
          '-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n'
              '-----END OPENSSH PRIVATE KEY-----',
          KeyImportError.unreadable,
        ),
      ]) {
        try {
          parsePrivateKey(text);
          fail('accepted: $text');
        } on KeyImportFailure catch (f) {
          expect(f.error, error);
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

  group('generateEd25519', () {
    // RFC 8032, section 7.1, test 1.
    const seedHex =
        '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60';
    const pubHex =
        'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
    List<int> hex(String h) => [
      for (var i = 0; i < h.length; i += 2)
        int.parse(h.substring(i, i + 2), radix: 16),
    ];

    test('derives the public key of the RFC 8032 test vector', () {
      final k = generateEd25519(seed: hex(seedHex), comment: 'tes');
      final parts = k.key.publicKey.split(' ');
      expect(parts[0], 'ssh-ed25519');
      expect(parts[2], 'tes');
      final blob = base64.decode(parts[1]);
      // string "ssh-ed25519", then string <32-byte key>.
      expect(blob.sublist(blob.length - 32), hex(pubHex));
      expect(k.key.fingerprint, fingerprintOf(blob));
      expect(k.key.origin, KeyOrigin.app);
    });

    test('writes an OpenSSH private key that reads back the same', () {
      final k = generateEd25519();
      expect(k.pem, startsWith('-----BEGIN OPENSSH PRIVATE KEY-----'));
      final again = parsePrivateKey(k.pem);
      expect(again.key.publicKey, k.key.publicKey);
      expect(k.key.publicKey, endsWith(' $generatedKeyComment'));
    });

    test('every key is different', () {
      final a = generateEd25519().key.fingerprint;
      final b = generateEd25519().key.fingerprint;
      expect(a, isNot(b));
    });

    test('toString never shows the private key', () {
      final k = generateEd25519();
      expect('$k', isNot(contains('PRIVATE')));
      expect('$k', contains(k.key.fingerprint));
    });
  });

  group('key change', () {
    test('the first key is used at once, the next one waits', () async {
      final store = MemoryKeyStore();
      final first = await store.generate();
      expect((await store.current())!.fingerprint, first.fingerprint);
      expect(await store.pending(), isNull);

      final next = await store.import(_read('ed25519'));
      expect(next.origin, KeyOrigin.imported);
      // The old key stays in use until the switch.
      expect((await store.current())!.fingerprint, first.fingerprint);
      expect((await store.pending())!.fingerprint, next.fingerprint);
      expect(await store.pendingPem(), contains('OPENSSH PRIVATE KEY'));

      final old = await store.usePending();
      expect(old!.fingerprint, first.fingerprint);
      expect((await store.current())!.fingerprint, next.fingerprint);
      expect((await store.current())!.origin, KeyOrigin.imported);
      expect(await store.pending(), isNull);
    });

    test('cancelling keeps the key in use', () async {
      final store = MemoryKeyStore();
      final first = await store.generate();
      await store.generate();
      await store.discardPending();
      expect(await store.pending(), isNull);
      expect((await store.current())!.fingerprint, first.fingerprint);
      await expectLater(store.usePending(), throwsStateError);
    });

    test('delete forgets both keys', () async {
      final store = MemoryKeyStore();
      await store.generate();
      await store.generate();
      await store.delete();
      expect(await store.current(), isNull);
      expect(await store.pending(), isNull);
    });

    test('a bare PEM stored by Tahap 6 reads as an imported key', () async {
      final store = MemoryKeyStore(parsePrivateKey(_read('ed25519')).pem);
      final k = (await store.current())!;
      expect(k.fingerprint, _fingerprints['ed25519']);
      expect(k.origin, KeyOrigin.imported);
    });

    test('the stored value holds the PEM, never a passphrase', () async {
      final vault = MemoryVault();
      final store = KeyStore(vault);
      await store.import(_read('ed25519_pass'), passphrase: _pass);
      expect(vault.values.values.join(), isNot(contains(_pass)));
      expect(jsonDecode(vault.values.values.single), {
        'origin': 'imported',
        'pem': await store.pem(),
      });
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
