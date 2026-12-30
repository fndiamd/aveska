@Tags(['sshd'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/providers.dart';
import 'package:aveska/data/ssh/dartssh2_connector.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/data/terminal/terminal_keyring.dart';
import 'package:aveska/data/terminal/terminal_keys.dart';
import 'package:aveska/data/terminal/terminal_models.dart';
import 'package:aveska/data/terminal/terminal_store.dart';
import 'package:aveska/features/terminal/terminal_sessions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Terminal tabs against a real OpenSSH server, started by
/// test/integration/start_sshd.sh. Skipped without it.
final _env = Platform.environment;
final _host = _env['AVESKA_SSHD_HOST'];
final _skip = _host == null ? 'Butuh container sshd (start_sshd.sh)' : false;
final _port = int.parse(_env['AVESKA_SSHD_PORT'] ?? '2222');
final _altPort = int.parse(_env['AVESKA_SSHD_ALT_PORT'] ?? '2223');
final _user = _env['AVESKA_SSHD_TERMINAL_USER'] ?? 'plain';

/// Where the server reads the login keys of [_user], as its shell sees it.
final _authorizedKeys =
    _env['AVESKA_SSHD_AUTHORIZED_KEYS'] ?? r'$HOME/.ssh/authorized_keys';

/// A sign-in without a terminal: the restricted monitoring user.
final _noPtyUser = _env['AVESKA_SSHD_NOPTY_USER'] ?? 'aveska';
final _noPtyPort = int.parse(_env['AVESKA_SSHD_NOPTY_PORT'] ?? '$_port');

void main() {
  late MemoryTerminalStore store;
  late TerminalKeyring keyring;
  late TerminalKeys keys;
  late ProviderContainer container;
  late SshKeyInfo key;

  TerminalSessions sessions() =>
      container.read(terminalSessionsProvider.notifier);
  TerminalSessionsState state() => container.read(terminalSessionsProvider);

  Future<void> allow(
    String serverId,
    String keyId, {
    int? port,
    String? user,
  }) => store.saveAccess(
    TerminalAccess(
      serverId: serverId,
      keyId: keyId,
      host: _host!,
      port: port ?? _port,
      username: user ?? _user,
    ),
  );

  setUp(() async {
    store = MemoryTerminalStore();
    keyring = TerminalKeyring(MemoryTerminalKeyVault());
    container = ProviderContainer(
      overrides: [
        terminalStoreProvider.overrideWithValue(store),
        terminalKeyringProvider.overrideWithValue(keyring),
        terminalConnectorProvider.overrideWithValue(const DartSsh2Connector()),
      ],
    );
    addTearDown(container.dispose);
    var id = 0;
    keys = TerminalKeys(
      store: store,
      keyring: keyring,
      monitoring: MemoryKeyStore(),
      newId: () => 'k${++id}',
      now: DateTime.now,
    );
    key = await keys.import(
      'fixture',
      File('test/fixtures/keys/ed25519').readAsStringSync(),
    );
  });

  Future<void> until(bool Function() done, String what) async {
    final limit = DateTime.now().add(const Duration(seconds: 15));
    while (!done()) {
      if (DateTime.now().isAfter(limit)) fail('timeout: $what');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  TerminalTab tab(int id) => state().tab(id)!;
  String screen(int id) => tab(id).session.terminal.buffer.getText();
  void type(int id, String text) =>
      tab(id).session.terminal.textInput('$text\r');

  /// Opens a tab and waits until it is past "connecting".
  Future<int> open(String serverId) async {
    expect(
      await sessions().open(serverId: serverId, serverName: serverId),
      isTrue,
    );
    final id = state().tabs.last.id;
    await until(() => tab(id).status != TabStatus.connecting, 'connect');
    return id;
  }

  /// Opens a tab, approves the first host key, and waits for a prompt that
  /// answers. The marker is split so that its echo does not match.
  Future<int> openShell(String serverId) async {
    final id = await open(serverId);
    if (tab(id).failure?.issue == TerminalIssue.hostKeyUnknown) {
      await sessions().trustHost(id);
    }
    expect(tab(id).status, TabStatus.connected, reason: '${tab(id).failure}');
    type(id, "exec sh");
    type(id, "echo si''ap");
    await until(() => screen(id).contains('siap'), 'prompt');
    return id;
  }

  test('host key, login, PTY size, and resize', () async {
    await allow('a', key.id);
    final id = await open('a');
    final failure = tab(id).failure!;
    expect(failure.issue, TerminalIssue.hostKeyUnknown);
    expect(failure.hostKey!.presented.fingerprint, _env['AVESKA_SSHD_FP']);
    sessions().close(id);

    final shell = await openShell('a');
    type(shell, r'echo "T=$TERM"; stty size');
    await until(() => screen(shell).contains('T=xterm-256color'), 'TERM');
    // stty prints rows, then columns.
    await until(() => screen(shell).contains('24 80'), 'first size');
    tab(shell).session.terminal.resize(61, 17);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    type(shell, 'stty size');
    await until(() => screen(shell).contains('17 61'), 'new size');
  }, skip: _skip);

  test('tail -f goes on while another tab is typed in', () async {
    await allow('a', key.id);
    final a = await openShell('a');
    type(a, r'f=$(mktemp); echo "F=$f."; tail -f "$f"');
    await until(() => RegExp(r'F=(/\S+)\.').hasMatch(screen(a)), 'file');
    final file = RegExp(r'F=(/\S+)\.').firstMatch(screen(a))!.group(1);
    final b = await openShell('a');
    expect(state().activeId, b);
    type(b, "echo dari-tab-d''ua >> $file");
    await until(() => screen(a).contains('dari-tab-dua'), 'tail');

    // Ctrl+C from the key row ends tail; rm leaves nothing behind.
    tab(a).session.ctrl.value = true;
    tab(a).session.terminal.textInput('c');
    type(a, 'rm "$file"; exit');
    await until(() => tab(a).status == TabStatus.disconnected, 'exit');
    expect(tab(b).status, TabStatus.connected);
    type(b, "echo masih-hid''up");
    await until(() => screen(b).contains('masih-hidup'), 'other tab');
  }, skip: _skip);

  test('full-screen programs use the alternate screen and leave it', () async {
    await allow('a', key.id);
    final id = await openShell('a');
    final terminal = tab(id).session.terminal;
    // What vim, nano, and htop send first and last.
    type(
      id,
      r"printf '\033[?1049h\033[2J\033[Hpenuh'; sleep 1; printf '\033[?1049l'",
    );
    await until(() => terminal.isUsingAltBuffer, 'alternate screen');
    await until(() => !terminal.isUsingAltBuffer, 'back');
    expect(screen(id), contains('siap'));
  }, skip: _skip);

  test('a key made by the app signs in to OpenSSH', () async {
    await allow('a', key.id);
    final made = await keys.generate('HP');
    await allow('b', made.id);
    final before = await open('b');
    await sessions().trustHost(before);
    expect(tab(before).failure!.issue, TerminalIssue.auth);
    sessions().close(before);

    final admin = await openShell('a');
    type(admin, 'echo ${made.publicKey} >> "$_authorizedKeys"; echo tamb""ah');
    await until(() => screen(admin).contains('tambah'), 'authorized_keys');
    await openShell('b');
  }, skip: _skip);

  test('a protected key signs in with its passphrase', () async {
    // The fixture key again, encrypted by OpenSSH itself.
    final dir = await Directory.systemTemp.createTemp('aveska-pass');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/key')
      ..writeAsStringSync(
        File('test/fixtures/keys/ed25519')
            .readAsStringSync()
            .replaceAll('\r', ''),
      );
    if (!Platform.isWindows) await Process.run('chmod', ['600', file.path]);
    final r = await Process.run('ssh-keygen', [
      '-q', '-p', '-P', '', '-N', 'rahasia uji', '-f', file.path, //
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    await keys.delete(key.id);
    final info = await keys.import(
      'terkunci',
      file.readAsStringSync(),
      passphrase: 'rahasia uji',
    );
    await allow('a', info.id);
    final id = await open('a');
    expect(tab(id).failure!.issue, TerminalIssue.needsPassphrase);
    await sessions().connect(id, passphrase: 'salah');
    expect(tab(id).failure!.issue, TerminalIssue.wrongPassphrase);
    await sessions().connect(id, passphrase: 'rahasia uji');
    await sessions().trustHost(id);
    expect(tab(id).status, TabStatus.connected, reason: '${tab(id).failure}');
  }, skip: _skip);

  test('a changed host key blocks', () async {
    await allow('a', key.id);
    final id = await open('a');
    await sessions().trustHost(id);
    sessions().close(id);
    final pinned = (await store.access('a'))!.hostKey;
    await allow('a', key.id, port: _altPort);
    await store.saveAccess((await store.access('a'))!.withHostKey(pinned));
    final failure = tab(await open('a')).failure!;
    expect(failure.issue, TerminalIssue.hostKeyChanged);
    expect(failure.hostKey!.pinned!.fingerprint, _env['AVESKA_SSHD_FP']);
    expect(failure.hostKey!.presented.fingerprint, _env['AVESKA_SSHD_ALT_FP']);
  }, skip: _skip);

  test('a user without a terminal, and a closed port', () async {
    await allow('a', key.id, user: _noPtyUser, port: _noPtyPort);
    final id = await open('a');
    await sessions().trustHost(id);
    expect(tab(id).failure!.issue, TerminalIssue.shellRefused);
    await allow('b', key.id, port: 1);
    expect(tab(await open('b')).failure!.issue, TerminalIssue.unreachable);
  }, skip: _skip);

  test('UTF-8 split across packets stays whole', () async {
    await allow('a', key.id);
    final id = await openShell('a');
    type(
      id,
      r"printf '\303'; sleep 0.3; printf '\251 \342\202'; sleep 0.3; printf '\254.\n'",
    );
    await until(() => screen(id).contains('é €.'), 'utf-8');
    expect(utf8.encode('é €').length, 6);
  }, skip: _skip);
}
