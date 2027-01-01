import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm2/xterm.dart'
    show Terminal, TerminalController, TerminalKey;

import '../../data/providers.dart';
import '../../data/ssh/host_keys.dart';
import '../../data/ssh/key_store.dart';
import '../../data/ssh/ssh_link.dart';
import '../../data/terminal/terminal_keyring.dart';
import '../../data/terminal/terminal_models.dart';

/// Tabs open at once in the whole app.
const maxTerminalTabs = 3;

/// Lines kept per tab, in memory only.
const terminalScrollback = 5000;

const terminalConnectTimeout = Duration(seconds: 15);

/// How long a server may take to answer after the app comes back.
const _answerTimeout = Duration(seconds: 5);

/// The keyboard sliding in changes the height many times; the shell hears
/// only the last size.
const _resizeDelay = Duration(milliseconds: 80);

/// Leaves full-screen programs, mouse reporting, and bracketed paste behind
/// when a new shell starts on a kept buffer.
const _freshShell =
    '\x1b[?1049l\x1b[?1000l\x1b[?1002l\x1b[?1003l\x1b[?1006l\x1b[?2004l'
    '\x1b[!p\x1b[?25h\x1b[0m\r\n';

enum TerminalIssue {
  unreachable(
    'Server tidak terjangkau',
    'Periksa jaringan, host, dan port. Kalau server memakai Tailscale, '
        'pastikan Tailscale aktif di HP.',
  ),
  auth(
    'Login ditolak',
    'Periksa username dan pastikan public key ini ada di '
        '~/.ssh/authorized_keys milik user itu.',
  ),
  needsPassphrase('Key memakai passphrase', 'Isi passphrase untuk membukanya.'),
  wrongPassphrase(
    'Passphrase salah',
    'Coba lagi. Key tetap tersimpan di HP ini.',
  ),
  hostKeyUnknown(
    'Cocokkan identitas server',
    'Ini koneksi pertama. Pastikan sidik jari di bawah sama dengan yang ada '
        'di server sebelum melanjutkan.',
  ),
  hostKeyChanged(
    'Identitas server berubah',
    'Koneksi diblokir. Bisa jadi server dipasang ulang, atau ada pihak lain '
        'di tengah koneksi. Identitas baru hanya bisa disetujui lewat form '
        'akses terminal.',
  ),
  shellRefused(
    'Terminal ditolak server',
    'User ini tidak diizinkan membuka terminal di server.',
  ),
  noAccess(
    'Akses terminal sudah dihapus',
    'Atur lagi akses terminal untuk server ini.',
  ),
  noKey('Key belum dipilih', 'Pilih key di form akses terminal.'),
  keyLocked('Key terkunci', 'Buka kunci HP, lalu coba lagi.'),
  keyUnavailable('Kunci layar HP belum aktif', ''),
  keyUnreadable('Key tidak bisa dibaca', ''),
  unexpected('Terminal gagal dibuka', 'Coba lagi sebentar lagi.');

  const TerminalIssue(this.title, this.message);

  final String title;
  final String message;
}

class TerminalFailure implements Exception {
  const TerminalFailure(this.issue, {this.hostKey, this.target, this.detail});

  final TerminalIssue issue;

  /// For [TerminalIssue.hostKeyUnknown] and [TerminalIssue.hostKeyChanged].
  final HostKeyChange? hostKey;

  /// The address that showed [hostKey].
  final SshTarget? target;

  /// Raw error for the details line. Never holds key material.
  final String? detail;

  String get message => switch (issue) {
    TerminalIssue.keyUnavailable => KeyVaultError.unavailable.message,
    TerminalIssue.keyUnreadable => KeyVaultError.unreadable.message,
    _ => issue.message,
  };

  @override
  String toString() => 'TerminalFailure(${issue.name})';
}

/// Any error from opening a terminal as something to tell the user.
TerminalFailure terminalFailure(Object error) => switch (error) {
  TerminalFailure() => error,
  SshConnectError(:final kind, :final detail) => TerminalFailure(switch (kind) {
    SshErrorKind.unreachable => TerminalIssue.unreachable,
    SshErrorKind.auth => TerminalIssue.auth,
    SshErrorKind.shellRefused => TerminalIssue.shellRefused,
    SshErrorKind.hostKeyRejected => TerminalIssue.hostKeyChanged,
  }, detail: detail),
  KeyVaultFailure(:final error, :final detail) => TerminalFailure(
    switch (error) {
      KeyVaultError.cancelled => TerminalIssue.keyLocked,
      KeyVaultError.unavailable => TerminalIssue.keyUnavailable,
      KeyVaultError.unreadable => TerminalIssue.keyUnreadable,
    },
    detail: detail,
  ),
  KeyImportFailure(error: KeyImportError.needsPassphrase) =>
    const TerminalFailure(TerminalIssue.needsPassphrase),
  KeyImportFailure(error: KeyImportError.wrongPassphrase) =>
    const TerminalFailure(TerminalIssue.wrongPassphrase),
  KeyImportFailure() => const TerminalFailure(TerminalIssue.keyUnreadable),
  _ => TerminalFailure(
    TerminalIssue.unexpected,
    detail: error.runtimeType.toString(),
  ),
};

/// Signs in with [access] and [pem]. Without an approved host key, or with
/// another one, it stops before signing in and throws [TerminalFailure]
/// with both keys; nothing is trusted here.
Future<SshLink> connectTerminal(
  SshConnector connector,
  TerminalAccess access,
  String pem,
) async {
  final pinned = access.hostKey;
  HostKeyChange? change;
  try {
    return await connector.connect(
      access.target,
      privateKeyPem: pem,
      timeout: terminalConnectTimeout,
      hostKeyTypes: [if (pinned != null) pinned.type],
      verifyHostKey: (presented) {
        if (pinned != null && pinned.matches(presented)) return true;
        change = HostKeyChange(pinned: pinned, presented: presented);
        return false;
      },
    );
  } on SshConnectError catch (e) {
    final c = change;
    if (e.kind != SshErrorKind.hostKeyRejected || c == null) rethrow;
    throw TerminalFailure(
      c.pinned == null
          ? TerminalIssue.hostKeyUnknown
          : TerminalIssue.hostKeyChanged,
      hostKey: c,
      target: access.target,
    );
  }
}

/// [data] as if typed with Ctrl or Alt held, for keyboards without them.
/// Only a single character changes.
String applyModifiers(String data, {required bool ctrl, required bool alt}) {
  if (data.length != 1) return data;
  var code = data.codeUnitAt(0);
  if (ctrl) {
    code = switch (code) {
      >= 0x40 && <= 0x5f => code - 0x40,
      >= 0x61 && <= 0x7a => code - 0x60,
      0x20 => 0,
      0x3f => 0x7f,
      _ => code,
    };
  }
  final out = String.fromCharCode(code);
  return alt ? '\x1b$out' : out;
}

/// Silence after which a new shell counts as waiting at its prompt.
const prefillQuiet = Duration(milliseconds: 800);

/// The live part of a tab: its terminal buffer, connection, and one-tap
/// modifier keys. Kept while the terminal screen is closed.
class TerminalSession {
  TerminalSession({String? prefill})
    : assert(prefill == null || !prefill.contains(_lineBreak)),
      _prefill = prefill {
    terminal.onOutput = _typed;
    terminal.onResize = (columns, rows, _, _) {
      _resize?.cancel();
      _resize = Timer(_resizeDelay, () => _shell?.resize(columns, rows));
    };
  }

  /// A remote program may not write to the phone's clipboard.
  final terminal = Terminal(
    maxLines: terminalScrollback,
    onClipboardStore: (_, _) {},
    allowITerm2ClipboardCapture: false,
    allowKittyClipboard: false,
  );
  final selection = TerminalController();
  final ctrl = ValueNotifier(false);
  final alt = ValueNotifier(false);

  SshLink? _link;
  ShellChannel? _shell;
  StreamSubscription<String>? _output;
  Timer? _resize;
  bool _used = false;

  static final _lineBreak = RegExp(r'[\r\n]');

  /// Typed once at the first prompt, never with Enter.
  String? _prefill;
  Timer? _prefillTimer;

  /// Waits until the shell is quiet, so the text lands on the prompt and not
  /// in the middle of the login messages.
  void _schedulePrefill() {
    if (_prefill == null) return;
    _prefillTimer?.cancel();
    _prefillTimer = Timer(prefillQuiet, () {
      final text = _prefill;
      _prefill = null;
      if (text != null) terminal.paste(text);
    });
  }

  /// Bumped for every connection attempt; a finished older one is dropped.
  int _attempt = 0;

  void _typed(String data) {
    var out = data;
    if ((ctrl.value || alt.value) && data.length == 1) {
      out = applyModifiers(data, ctrl: ctrl.value, alt: alt.value);
      _clearModifiers();
    }
    _shell?.write(Uint8List.fromList(utf8.encode(out)));
  }

  void _clearModifiers() {
    ctrl.value = false;
    alt.value = false;
  }

  /// Sends a named key such as Esc or an arrow, with the modifiers held.
  void key(TerminalKey key) {
    final (c, a) = (ctrl.value, alt.value);
    _clearModifiers();
    terminal.keyInput(key, ctrl: c, alt: a);
  }

  void _attach(SshLink link, ShellChannel shell) {
    if (_used) terminal.write(_freshShell);
    _used = true;
    _link = link;
    _shell = shell;
    _output = shell.output
        .cast<List<int>>()
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen((text) {
          terminal.write(text);
          _schedulePrefill();
        }, onError: (_) {});
  }

  /// Ends the connection; output already received still reaches the buffer.
  void _end() {
    _resize?.cancel();
    _prefillTimer?.cancel();
    _shell = null;
    _link?.close();
    _link = null;
    _clearModifiers();
  }

  void _drop() {
    _end();
    _output?.cancel().ignore();
    _output = null;
  }

  void _dispose() {
    _attempt++;
    _drop();
    selection.dispose();
    ctrl.dispose();
    alt.dispose();
    terminal.dispose();
  }
}

enum TabStatus {
  connecting('Menghubungkan'),
  connected('Terhubung'),
  disconnected('Terputus'),
  failed('Gagal');

  const TabStatus(this.label);

  final String label;
}

@immutable
class TerminalTab {
  const TerminalTab({
    required this.id,
    required this.serverId,
    required this.serverName,
    required this.number,
    required this.session,
    this.status = TabStatus.connecting,
    this.failure,
  });

  final int id;
  final String serverId;
  final String serverName;

  /// 1 for the first tab of a server, 2 for the second, ...
  final int number;
  final TerminalSession session;
  final TabStatus status;

  /// Set when [status] is [TabStatus.failed].
  final TerminalFailure? failure;

  String get title => number == 1 ? serverName : '$serverName ($number)';

  TerminalTab _with(TabStatus status, [TerminalFailure? failure]) =>
      TerminalTab(
        id: id,
        serverId: serverId,
        serverName: serverName,
        number: number,
        session: session,
        status: status,
        failure: failure,
      );
}

@immutable
class TerminalSessionsState {
  const TerminalSessionsState({
    this.tabs = const [],
    this.activeId,
    this.locked = false,
  });

  final List<TerminalTab> tabs;
  final int? activeId;

  /// Tabs stay connected, but their content is hidden until the next unlock.
  final bool locked;

  bool get full => tabs.length >= maxTerminalTabs;

  int get activeIndex => tabs.indexWhere((t) => t.id == activeId);

  TerminalTab? tab(int id) => tabs.where((t) => t.id == id).firstOrNull;
}

/// Every terminal tab of the app. Apart from the monitoring connections: it
/// has its own keys and connections, and its failures stay in the tab.
class TerminalSessions extends Notifier<TerminalSessionsState> {
  int _nextId = 1;

  TerminalKeyring get _keyring => ref.read(terminalKeyringProvider);

  @override
  TerminalSessionsState build() {
    var open = const <TerminalTab>[];
    listenSelf((_, next) => open = next.tabs);
    ref.onDispose(() {
      for (final t in open) {
        t.session._dispose();
      }
    });
    return const TerminalSessionsState();
  }

  void _set({List<TerminalTab>? tabs, int? activeId, bool? locked}) =>
      state = TerminalSessionsState(
        tabs: tabs ?? state.tabs,
        activeId: activeId ?? state.activeId,
        locked: locked ?? state.locked,
      );

  void _update(int id, TabStatus status, [TerminalFailure? failure]) => _set(
    tabs: [
      for (final t in state.tabs)
        if (t.id == id) t._with(status, failure) else t,
    ],
  );

  /// Asks for biometrics or the screen lock and shows the tabs again.
  /// Throws [KeyVaultFailure].
  Future<void> unlock() async {
    await _keyring.unlock();
    _set(locked: false);
  }

  /// Opens a new tab and starts connecting. Asks for the unlock first unless
  /// the terminal is already unlocked. Returns false at the tab limit.
  /// Throws [KeyVaultFailure] and then opens nothing. [prefill] is typed at
  /// the first prompt and left there for the user to run.
  Future<bool> open({
    required String serverId,
    required String serverName,
    String? prefill,
  }) async {
    if (state.full) return false;
    await unlock();
    if (state.full) return false;
    final used = {
      for (final t in state.tabs)
        if (t.serverId == serverId) t.number,
    };
    var number = 1;
    while (used.contains(number)) {
      number++;
    }
    final tab = TerminalTab(
      id: _nextId++,
      serverId: serverId,
      serverName: serverName,
      number: number,
      session: TerminalSession(prefill: prefill),
    );
    _set(tabs: [...state.tabs, tab], activeId: tab.id);
    unawaited(connect(tab.id));
    return true;
  }

  void activate(int id) => _set(activeId: id);

  /// Connects a tab, again if it was connected before. The buffer stays; the
  /// shell is a new one. Never throws: failures show in the tab.
  Future<void> connect(int id, {String? passphrase}) async {
    final tab = state.tab(id);
    if (tab == null) return;
    final session = tab.session;
    final attempt = ++session._attempt;
    bool stale() => session._attempt != attempt;

    session._drop();
    _update(id, TabStatus.connecting);
    SshLink? link;
    try {
      final access = await ref.read(terminalStoreProvider).access(tab.serverId);
      if (access == null) throw const TerminalFailure(TerminalIssue.noAccess);
      final keyId = access.keyId;
      if (keyId == null) throw const TerminalFailure(TerminalIssue.noKey);
      // Asks only if the keys were locked under an open tab.
      await _keyring.unlock();
      if (stale()) return;
      final pem = await _keyring.privateKey(keyId, passphrase: passphrase);
      if (stale()) return;
      link = await connectTerminal(
        ref.read(terminalConnectorProvider),
        access,
        pem,
      );
      if (stale()) return link.close();
      final (columns, rows) = (
        session.terminal.viewWidth,
        session.terminal.viewHeight,
      );
      final shell = await link.shell(
        columns: columns,
        rows: rows,
        timeout: terminalConnectTimeout,
      );
      if (stale()) return link.close();
      session._attach(link, shell);
      // The view may have been laid out while the shell was opening.
      if (session.terminal.viewWidth != columns ||
          session.terminal.viewHeight != rows) {
        shell.resize(session.terminal.viewWidth, session.terminal.viewHeight);
      }
      _update(id, TabStatus.connected);
      unawaited(
        shell.done.then((_) {
          if (!stale()) _ended(id);
        }),
      );
    } on Object catch (e) {
      link?.close();
      if (!stale()) _update(id, TabStatus.failed, terminalFailure(e));
    }
  }

  void _ended(int id) {
    final tab = state.tab(id);
    if (tab == null || tab.status != TabStatus.connected) return;
    tab.session._end();
    _update(id, TabStatus.disconnected);
  }

  /// Approves the host key a first connection showed, then connects. Does
  /// nothing for a changed host key.
  Future<void> trustHost(int id) async {
    final tab = state.tab(id);
    final failure = tab?.failure;
    if (tab == null || failure?.issue != TerminalIssue.hostKeyUnknown) return;
    final store = ref.read(terminalStoreProvider);
    final access = await store.access(tab.serverId);
    // The address may have been edited since; then the key is asked again.
    if (access != null &&
        access.hostKey == null &&
        '${access.target}' == '${failure!.target}') {
      await store.saveAccess(access.withHostKey(failure.hostKey!.presented));
    }
    await connect(id);
  }

  /// Closes a tab and its connection. The last one also locks the keys.
  void close(int id) {
    final i = state.tabs.indexWhere((t) => t.id == id);
    if (i < 0) return;
    final session = state.tabs[i].session;
    final rest = [...state.tabs]..removeAt(i);
    state = TerminalSessionsState(
      tabs: rest,
      activeId: rest.isEmpty
          ? null
          : state.activeId == id
          ? rest[i < rest.length ? i : rest.length - 1].id
          : state.activeId,
      locked: rest.isNotEmpty && state.locked,
    );
    session._dispose();
    releaseIdleKeys();
  }

  /// Forgets the unlocked keys and hides the tabs. Connections stay.
  void lock() {
    _keyring.lock();
    if (state.tabs.isNotEmpty) _set(locked: true);
  }

  /// Forgets unlocked keys when no tab needs them, as after a test
  /// connection.
  void releaseIdleKeys() {
    if (state.tabs.isEmpty) _keyring.lock();
  }

  /// Marks tabs whose connection died while the app was in the background.
  /// They are not connected again on their own: a new shell would not
  /// continue what was running.
  Future<void> checkConnections() => Future.wait([
    for (final t in state.tabs)
      if (t.status == TabStatus.connected) _check(t),
  ]);

  Future<void> _check(TerminalTab tab) async {
    final link = tab.session._link;
    if (link == null || await link.answers(timeout: _answerTimeout)) return;
    if (identical(tab.session._link, link)) _ended(tab.id);
  }
}

final terminalSessionsProvider =
    NotifierProvider<TerminalSessions, TerminalSessionsState>(
      TerminalSessions.new,
    );
