import 'dart:async';

import 'package:aveska/data/ssh/ssh_link.dart';
import 'package:aveska/data/terminal/terminal_keyring.dart';
import 'package:aveska/features/terminal/terminal_sessions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm2/xterm.dart' show TerminalKey;

import '../ssh/fake_connector.dart';
import 'helpers.dart';

void main() {
  late TerminalPhone phone;
  late ProviderContainer container;

  setUp(() async {
    phone = TerminalPhone();
    container = ProviderContainer(overrides: phone.overrides);
    addTearDown(container.dispose);
    await phone.addKey();
    await phone.addAccess('s1', 'web');
    await phone.addAccess('s2', 'db');
  });

  TerminalSessions sessions() =>
      container.read(terminalSessionsProvider.notifier);
  TerminalSessionsState state() => container.read(terminalSessionsProvider);
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<TerminalTab> open(String id, String name) async {
    expect(await sessions().open(serverId: id, serverName: name), isTrue);
    await settle();
    return state().tabs.last;
  }

  FakeShell shell(int link) => phone.connector.links[link].shells.single;
  String screen(TerminalTab t) => t.session.terminal.buffer.getText();

  test(
    'three tabs, two to one server, one unlock; a fourth is refused',
    () async {
      await open('s1', 'web-1');
      await open('s1', 'web-1');
      await open('s2', 'db-1');
      expect(
        [for (final t in state().tabs) t.title],
        ['web-1', 'web-1 (2)', 'db-1'],
      );
      expect([
        for (final t in state().tabs) t.status,
      ], everyElement(TabStatus.connected));
      expect(phone.connector.links, hasLength(3));
      expect(phone.vault.unlocks, 1);
      expect(
        await sessions().open(serverId: 's2', serverName: 'db-1'),
        isFalse,
      );
      expect(state().tabs, hasLength(3));
    },
  );

  test('a background tab keeps receiving while another is typed in', () async {
    final a = await open('s1', 'web-1');
    final b = await open('s2', 'db-1');
    expect(state().activeId, b.id);
    b.session.terminal.textInput('ls\r');
    shell(0).say('baris log baru');
    await settle();
    expect(screen(a), contains('baris log baru'));
    expect(screen(b), isNot(contains('baris log baru')));
    expect(shell(1).typed.toString(), 'ls\r');
    expect(shell(0).typed.toString(), isEmpty);
  });

  test('one dropped tab leaves the others, keeps its buffer', () async {
    final a = await open('s1', 'web-1');
    await open('s2', 'db-1');
    shell(0).say('sebelum putus');
    await settle();
    shell(0).end();
    await settle();
    expect(state().tab(a.id)!.status, TabStatus.disconnected);
    expect(state().tabs.last.status, TabStatus.connected);
    expect(screen(a), contains('sebelum putus'));
    // No automatic reconnect.
    expect(phone.connector.connects, 2);

    await sessions().connect(a.id);
    expect(state().tab(a.id)!.status, TabStatus.connected);
    expect(screen(a), contains('sebelum putus'));
  });

  test('a first host key waits for approval, then is stored', () async {
    await phone.addAccess('s1', 'web', hostKey: null);
    final t = await open('s1', 'web-1');
    expect(state().tab(t.id)!.failure!.issue, TerminalIssue.hostKeyUnknown);
    expect((await phone.store.access('s1'))!.hostKey, isNull);
    await sessions().trustHost(t.id);
    expect(state().tab(t.id)!.status, TabStatus.connected);
    expect((await phone.store.access('s1'))!.hostKey, keyA);
  });

  test('a changed host key blocks and cannot be approved in the tab', () async {
    phone.connector.servers['web']!.hostKey = keyB;
    final t = await open('s1', 'web-1');
    final failure = state().tab(t.id)!.failure!;
    expect(failure.issue, TerminalIssue.hostKeyChanged);
    expect(failure.hostKey!.pinned, keyA);
    expect(failure.hostKey!.presented, keyB);
    await sessions().trustHost(t.id);
    expect(state().tab(t.id)!.status, TabStatus.failed);
    expect((await phone.store.access('s1'))!.hostKey, keyA);
    expect(phone.connector.links, isEmpty);
  });

  test('server errors stay in the tab with their reason', () async {
    for (final (kind, issue) in [
      (SshErrorKind.unreachable, TerminalIssue.unreachable),
      (SshErrorKind.auth, TerminalIssue.auth),
      (SshErrorKind.shellRefused, TerminalIssue.shellRefused),
    ]) {
      phone.connector.servers['web']!.refuse = kind;
      final t = await open('s1', 'web-1');
      expect(state().tab(t.id)!.failure!.issue, issue);
      sessions().close(t.id);
    }
    // A signed-in connection without a shell is not left open.
    expect(phone.connector.links.every((l) => l.isClosed), isTrue);
  });

  test('a protected key asks for its passphrase, wrong ones again', () async {
    await phone.addKey(id: 'k2', fixture: 'ed25519_pass');
    await phone.addAccess('s1', 'web', keyId: 'k2');
    final t = await open('s1', 'web-1');
    TerminalIssue? issue() => state().tab(t.id)!.failure?.issue;
    expect(issue(), TerminalIssue.needsPassphrase);
    await sessions().connect(t.id, passphrase: 'salah');
    expect(issue(), TerminalIssue.wrongPassphrase);
    await sessions().connect(t.id, passphrase: fixturePassphrase);
    expect(state().tab(t.id)!.status, TabStatus.connected);
    expect(phone.vault.values, contains('k2'));
  });

  test('a cancelled unlock opens nothing', () async {
    phone.vault.failure = const KeyVaultFailure(KeyVaultError.cancelled);
    await expectLater(
      sessions().open(serverId: 's1', serverName: 'web-1'),
      throwsA(isA<KeyVaultFailure>()),
    );
    expect(state().tabs, isEmpty);
    expect(phone.connector.connects, 0);
  });

  test('keys are forgotten with the last tab and on lock', () async {
    final a = await open('s1', 'web-1');
    final b = await open('s2', 'db-1');
    sessions().close(a.id);
    expect(phone.keyring.isOpen, isTrue);
    expect(phone.connector.links.first.isClosed, isTrue);
    sessions().lock();
    expect(phone.keyring.isOpen, isFalse);
    expect(state().locked, isTrue);
    expect(state().tab(b.id)!.status, TabStatus.connected);
    await sessions().unlock();
    expect(state().locked, isFalse);
    sessions().close(b.id);
    expect(phone.keyring.isOpen, isFalse);
  });

  test('closing while connecting drops the late connection', () async {
    final gate = phone.connector.servers['web']!.gate = Completer<void>();
    final t = await open('s1', 'web-1');
    expect(state().tab(t.id)!.status, TabStatus.connecting);
    sessions().close(t.id);
    gate.complete();
    await settle();
    expect(state().tabs, isEmpty);
    expect(phone.connector.links.single.isClosed, isTrue);
  });

  test('a connection that died in the background is marked', () async {
    final a = await open('s1', 'web-1');
    final b = await open('s2', 'db-1');
    phone.connector.servers['web']!.reachable = false;
    await sessions().checkConnections();
    expect(state().tab(a.id)!.status, TabStatus.disconnected);
    expect(state().tab(b.id)!.status, TabStatus.connected);
  });

  test('Ctrl and Alt apply to the next key only', () async {
    final t = await open('s1', 'web-1');
    t.session.ctrl.value = true;
    t.session.terminal.textInput('c');
    t.session.terminal.textInput('c');
    expect(shell(0).typed.toString(), '\x03c');
    t.session.alt.value = true;
    t.session.terminal.textInput('b');
    expect(shell(0).typed.toString(), '\x03c\x1bb');
    t.session.ctrl.value = true;
    t.session.key(TerminalKey.arrowRight);
    expect(shell(0).typed.toString(), endsWith('\x1b[1;5C'));
    expect(t.session.ctrl.value, isFalse);
  });

  test('the shell hears the final size as columns by rows', () async {
    final t = await open('s1', 'web-1');
    t.session.terminal.resize(100, 40);
    t.session.terminal.resize(90, 20);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(shell(0).sizes.last, (90, 20));
    expect(shell(0).sizes, isNot(contains((100, 40))));
  });

  test('applyModifiers', () {
    expect(applyModifiers('C', ctrl: true, alt: false), '\x03');
    expect(applyModifiers('[', ctrl: true, alt: false), '\x1b');
    expect(applyModifiers(' ', ctrl: true, alt: false), '\x00');
    expect(applyModifiers('x', ctrl: false, alt: true), '\x1bx');
    expect(applyModifiers('halo', ctrl: true, alt: true), 'halo');
  });
}
