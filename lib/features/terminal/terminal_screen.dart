import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm2/flutter.dart' show TerminalStyle, TerminalView;
import 'package:xterm2/xterm.dart' show Terminal, TerminalKey;

import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/platform/secure_screen.dart';
import '../../data/terminal/terminal_keyring.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_label.dart';
import '../monitor/monitor_controller.dart';
import '../server_detail/host_key_panel.dart';
import '../settings/device_settings.dart';
import 'passphrase_field.dart';
import 'terminal_access_sheet.dart';
import 'terminal_data.dart';
import 'terminal_section.dart';
import 'terminal_sessions.dart';

/// Text size steps from the default, 10 to 24.
const _minTextStep = -2;
const _maxTextStep = 5;

double terminalTextSize(int step) =>
    AppText.caption +
    step.clamp(_minTextStep, _maxTextStep) * (AppSpace.s1 / 2);

/// `/terminal`: the open tabs. Leaving the screen keeps them running.
class TerminalScreen extends ConsumerStatefulWidget {
  const TerminalScreen({super.key});

  @override
  ConsumerState<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends ConsumerState<TerminalScreen> {
  late final AppLifecycleListener _listener;

  /// iOS has no FLAG_SECURE; the content is covered while the app switcher
  /// takes its picture.
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    SecureScreen.set(secure: true).ignore();
    _listener = AppLifecycleListener(
      onStateChange: (s) {
        if (defaultTargetPlatform != TargetPlatform.iOS) return;
        setState(() => _covered = s != AppLifecycleState.resumed);
      },
    );
  }

  @override
  void dispose() {
    SecureScreen.set(secure: false).ignore();
    _listener.dispose();
    super.dispose();
  }

  TerminalSessions get _sessions => ref.read(terminalSessionsProvider.notifier);

  Future<void> _close(TerminalTab tab) async {
    if (tab.status == TabStatus.connected) {
      final ok = await confirmDialog(
        context,
        title: 'Tutup ${tab.title}?',
        text: 'Koneksi diputus dan proses yang berjalan di tab ini berhenti.',
        action: 'Tutup tab',
      );
      if (!ok) return;
    }
    _sessions.close(tab.id);
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/monitor');

  /// Lists the servers with terminal access, the current one first.
  Future<void> _add() async {
    final state = ref.read(terminalSessionsProvider);
    final accesses = await ref.read(terminalAccessesProvider.future);
    if (!mounted) return;
    final current = state.activeId == null
        ? null
        : state.tab(state.activeId!)?.serverId;
    final servers = [
      for (final s
          in ref.read(monitorProvider).value?.config.servers ??
              const <ServerConfig>[])
        if (accesses.containsKey(s.id)) s,
    ];
    final sorted = [
      ...servers.where((s) => s.id == current),
      ...servers.where((s) => s.id != current),
    ];
    final picked = await showAppSheet<ServerConfig>(
      context,
      title: 'Tab baru',
      builder: (sheet) => sorted.isEmpty
          ? const Text('Belum ada server dengan akses terminal.')
          : Column(
              children: [
                for (final s in sorted)
                  ListTile(
                    leading: const Icon(Icons.dns_outlined),
                    title: Text(s.name),
                    subtitle: Text(
                      '${accesses[s.id]!.username}@${accesses[s.id]!.host}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(sheet).pop(s),
                  ),
              ],
            ),
    );
    if (picked == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final opened = await _sessions.open(
        serverId: picked.id,
        serverName: picked.name,
      );
      if (!opened) {
        messenger.showSnackBar(const SnackBar(content: Text(tabLimitMessage)));
      }
    } on KeyVaultFailure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(terminalSessionsProvider.select((s) => s.tabs.isEmpty), (
      _,
      empty,
    ) {
      if (empty) _leave();
    });
    final state = ref.watch(terminalSessionsProvider);
    final c = context.colors;
    if (state.tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: SingleChildScrollView(
            child: EmptyState(
              icon: Icons.terminal,
              title: 'Tidak ada terminal terbuka',
              message: 'Buka terminal dari detail server.',
              actionLabel: 'Ke daftar',
              onAction: () => context.go('/monitor'),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TabRow(
              state: state,
              onBack: _leave,
              onSelect: (t) => _sessions.activate(t.id),
              onClose: _close,
              onAdd: _add,
            ),
            Divider(color: c.line),
            Expanded(
              child: state.locked || _covered
                  ? const _LockedPanel()
                  : IndexedStack(
                      index: state.activeIndex,
                      sizing: StackFit.expand,
                      children: [
                        for (final t in state.tabs)
                          _TabBody(
                            key: ValueKey(t.id),
                            tab: t,
                            active: t.id == state.activeId,
                            onClose: () => _close(t),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabRow extends StatefulWidget {
  const _TabRow({
    required this.state,
    required this.onBack,
    required this.onSelect,
    required this.onClose,
    required this.onAdd,
  });

  final TerminalSessionsState state;
  final VoidCallback onBack;
  final ValueChanged<TerminalTab> onSelect;
  final ValueChanged<TerminalTab> onClose;
  final VoidCallback onAdd;

  @override
  State<_TabRow> createState() => _TabRowState();
}

class _TabRowState extends State<_TabRow> {
  final _activeKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _showActive();
  }

  @override
  void didUpdateWidget(_TabRow old) {
    super.didUpdateWidget(old);
    if (old.state.activeId != widget.state.activeId) _showActive();
  }

  /// Scrolls the active tab into view, such as a new one on the far right.
  void _showActive() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = _activeKey.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(target, duration: AppMotion.fast);
    }
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final state = widget.state;
    return Row(
      children: [
        IconButton(
          tooltip: 'Kembali, tab tetap terbuka',
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in state.tabs)
                  _tab(context, t, active: t.id == state.activeId),
              ],
            ),
          ),
        ),
        Tooltip(
          message: state.full ? tabLimitMessage : 'Tab baru',
          child: Semantics(
            button: true,
            enabled: !state.full && !state.locked,
            child: InkWell(
              canRequestFocus: false,
              onTap: state.full || state.locked ? null : widget.onAdd,
              child: Container(
                constraints: const BoxConstraints(
                  minWidth: AppSize.touch,
                  minHeight: AppSize.touch,
                ),
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.s2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add, color: state.full ? c.muted : c.ink),
                    Text(
                      '${state.tabs.length}/$maxTerminalTabs',
                      style: context.text.labelMedium?.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tab(BuildContext context, TerminalTab t, {required bool active}) {
    final c = context.colors;
    final health = switch (t.status) {
      TabStatus.connected => Health.ok,
      TabStatus.connecting => Health.warn,
      TabStatus.disconnected || TabStatus.failed => Health.down,
    };
    return DecoratedBox(
      key: active ? _activeKey : null,
      decoration: BoxDecoration(
        color: active ? c.surface : c.bg,
        border: Border(
          bottom: BorderSide(
            color: active ? c.ink : c.bg,
            width: AppSpace.s1 / 2,
          ),
        ),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            selected: active,
            child: InkWell(
              canRequestFocus: false,
              onTap: () => widget.onSelect(t),
              child: Container(
                constraints: const BoxConstraints(minHeight: AppSize.touch),
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s3,
                  AppSpace.s1,
                  0,
                  AppSpace.s1,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: AppSize.touch * 4,
                      ),
                      child: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.labelMedium,
                      ),
                    ),
                    StatusLabel(health, label: t.status.label),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Tutup ${t.title}',
            onPressed: () => widget.onClose(t),
            icon: Icon(Icons.close, color: c.muted),
          ),
        ],
      ),
    );
  }
}

/// Hides the tabs until the user unlocks. It waits for a tap, so it never
/// competes with the app lock's own prompt.
class _LockedPanel extends ConsumerStatefulWidget {
  const _LockedPanel();

  @override
  ConsumerState<_LockedPanel> createState() => _LockedPanelState();
}

class _LockedPanelState extends ConsumerState<_LockedPanel> {
  bool _busy = false;
  String? _error;

  Future<void> _unlock() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(terminalSessionsProvider.notifier).unlock();
    } on KeyVaultFailure catch (f) {
      if (mounted) setState(() => _error = f.error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmptyState(
            icon: Icons.lock_outline,
            title: 'Terminal terkunci',
            message:
                'Tab tetap terbuka. Pakai sidik jari, wajah, atau kunci '
                'layar HP untuk melihatnya lagi.',
            actionLabel: 'Buka kunci',
            onAction: _busy ? null : _unlock,
          ),
          if (_error case final e?)
            Padding(
              padding: const EdgeInsets.all(AppSpace.s5),
              child: ErrorLine(e),
            ),
        ],
      ),
    ),
  );
}

class _TabBody extends ConsumerStatefulWidget {
  const _TabBody({
    super.key,
    required this.tab,
    required this.active,
    required this.onClose,
  });

  final TerminalTab tab;
  final bool active;
  final VoidCallback onClose;

  @override
  ConsumerState<_TabBody> createState() => _TabBodyState();
}

class _TabBodyState extends ConsumerState<_TabBody> {
  final _focus = FocusNode();

  TerminalSession get _session => widget.tab.session;

  @override
  void didUpdateWidget(_TabBody old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _focus.requestFocus();
    if (!widget.active && old.active) _focus.unfocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.isEmpty || !mounted) return;
    if (!Terminal.isPasteSafe(text)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => _PasteDialog(text: text),
      );
      if (ok != true) return;
    }
    if (mounted) _session.terminal.paste(text);
  }

  Future<void> _copy() async {
    final range = _session.selection.selection;
    if (range == null) return;
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(
      ClipboardData(text: _session.terminal.buffer.getText(range)),
    );
    if (!mounted) return;
    _session.selection.clearSelection();
    messenger.showSnackBar(const SnackBar(content: Text('Disalin')));
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    if (tab.failure case final f?) {
      return _FailurePanel(tab: tab, failure: f, onClose: widget.onClose);
    }
    final connected = tab.status == TabStatus.connected;
    final step = ref.watch(
      deviceSettingsProvider.select((s) => s.terminalTextStep),
    );
    return Column(
      children: [
        if (tab.status == TabStatus.connecting)
          const LinearProgressIndicator(semanticsLabel: 'Menghubungkan'),
        Expanded(
          child: TerminalView(
            _session.terminal,
            controller: _session.selection,
            focusNode: _focus,
            autofocus: widget.active,
            theme: terminalTheme(context.colors),
            textStyle: TerminalStyle(fontSize: terminalTextSize(step)),
            padding: const EdgeInsets.all(AppSpace.s1),
            keyboardAppearance: Theme.of(context).brightness,
            // Phone keyboards send no key event for backspace.
            deleteDetection: true,
            readOnly: !connected,
            onPaste: _paste,
          ),
        ),
        if (connected)
          _KeyRow(session: _session, onPaste: _paste, onCopy: _copy)
        else if (tab.status == TabStatus.disconnected)
          Dock(
            title: 'Sambungan terputus',
            detail: 'Sambungan baru memulai shell baru',
            actionLabel: 'Sambungkan lagi',
            onAction: () =>
                ref.read(terminalSessionsProvider.notifier).connect(tab.id),
          ),
      ],
    );
  }
}

class _PasteDialog extends StatelessWidget {
  const _PasteDialog({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tempel teks ini?'),
    content: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Setiap baris baru bisa langsung menjalankan perintah.'),
          const SizedBox(height: AppSpace.s3),
          Text(
            text,
            style: context.text.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Batal'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Tempel'),
      ),
    ],
  );
}

/// Keys a phone keyboard lacks. They never take the focus, so the keyboard
/// stays up.
class _KeyRow extends ConsumerWidget {
  const _KeyRow({
    required this.session,
    required this.onPaste,
    required this.onCopy,
  });

  final TerminalSession session;
  final VoidCallback onPaste;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    Widget key(Widget face, VoidCallback onTap, {String? label, bool? on}) =>
        Semantics(
          button: true,
          toggled: on,
          label: label,
          excludeSemantics: label != null,
          onTap: label == null ? null : onTap,
          child: Material(
            color: on ?? false ? c.ink : c.surface,
            child: InkWell(
              canRequestFocus: false,
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(
                  minWidth: AppSize.touch,
                  minHeight: AppSize.touch,
                ),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.s2),
                child: face,
              ),
            ),
          ),
        );
    Widget text(String t, {bool on = false}) => Text(
      t,
      style: context.text.labelMedium?.copyWith(color: on ? c.bg : c.ink),
    );
    Widget modifier(String name, ValueNotifier<bool> held) =>
        ValueListenableBuilder(
          valueListenable: held,
          builder: (_, on, _) =>
              key(text(name, on: on), () => held.value = !on, on: on),
        );
    Widget arrow(IconData icon, String label, TerminalKey k) =>
        key(Icon(icon), () => session.key(k), label: label);
    Widget symbol(String s) =>
        key(text(s), () => session.terminal.textInput(s));

    void resize(int by) => ref
        .read(deviceSettingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            terminalTextStep: (s.terminalTextStep + by).clamp(
              _minTextStep,
              _maxTextStep,
            ),
          ),
        );

    return Material(
      color: c.surface,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  key(text('Esc'), () => session.key(TerminalKey.escape)),
                  key(text('Tab'), () => session.key(TerminalKey.tab)),
                  modifier('Ctrl', session.ctrl),
                  modifier('Alt', session.alt),
                  arrow(
                    Icons.keyboard_arrow_left,
                    'Panah kiri',
                    TerminalKey.arrowLeft,
                  ),
                  arrow(
                    Icons.keyboard_arrow_up,
                    'Panah atas',
                    TerminalKey.arrowUp,
                  ),
                  arrow(
                    Icons.keyboard_arrow_down,
                    'Panah bawah',
                    TerminalKey.arrowDown,
                  ),
                  arrow(
                    Icons.keyboard_arrow_right,
                    'Panah kanan',
                    TerminalKey.arrowRight,
                  ),
                  for (final s in ['|', '/', '-', '~']) symbol(s),
                  key(
                    const Icon(Icons.text_decrease),
                    () => resize(-1),
                    label: 'Perkecil teks',
                  ),
                  key(
                    const Icon(Icons.text_increase),
                    () => resize(1),
                    label: 'Perbesar teks',
                  ),
                ],
              ),
            ),
          ),
          // Always in reach, and the cut-off keys show that more follow.
          ListenableBuilder(
            listenable: session.selection,
            builder: (_, _) => session.selection.selection == null
                ? const SizedBox.shrink()
                : key(text('Salin', on: true), onCopy, on: true),
          ),
          key(text('Tempel'), onPaste),
        ],
      ),
    );
  }
}

/// Why a tab could not connect and what to do next. A changed host key can
/// only be reviewed in the access form, never continued from here.
class _FailurePanel extends ConsumerWidget {
  const _FailurePanel({
    required this.tab,
    required this.failure,
    required this.onClose,
  });

  final TerminalTab tab;
  final TerminalFailure failure;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final sessions = ref.read(terminalSessionsProvider.notifier);
    final server = ref
        .watch(monitorProvider)
        .value
        ?.config
        .server(tab.serverId);
    final change = failure.hostKey;

    final retry = FilledButton(
      onPressed: () => sessions.connect(tab.id),
      child: const Text('Coba lagi'),
    );
    final edit = server == null
        ? null
        : OutlinedButton(
            onPressed: () => showSheet<void>(
              context,
              (_) => TerminalAccessSheet(server: server),
            ),
            child: const Text('Buka akses terminal'),
          );

    final actions = switch (failure.issue) {
      TerminalIssue.needsPassphrase || TerminalIssue.wrongPassphrase => [
        PassphraseField(
          onSubmit: (p) => sessions.connect(tab.id, passphrase: p),
        ),
      ],
      TerminalIssue.hostKeyUnknown when change != null => [
        HostKeyProof(presented: change.presented),
        FilledButton(
          onPressed: () async {
            await sessions.trustHost(tab.id);
            ref.invalidate(terminalAccessesProvider);
          },
          child: const Text('Percayai dan sambungkan'),
        ),
      ],
      TerminalIssue.hostKeyChanged => [
        if (change != null) HostKeyCompare(change: change),
        ?edit,
      ],
      TerminalIssue.auth => [
        if (_publicKey(ref) case final k?) CodeBlock(text: k),
        retry,
        ?edit,
      ],
      TerminalIssue.keyUnreadable => [
        FilledButton(
          onPressed: () => context.push('/terminal/keys'),
          child: const Text('Kelola key terminal'),
        ),
        ?edit,
      ],
      TerminalIssue.keyUnavailable || TerminalIssue.keyLocked => [retry],
      _ => [retry, ?edit],
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpace.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: Text(failure.issue.title, style: context.text.titleLarge),
          ),
          const SizedBox(height: AppSpace.s2),
          Text(
            failure.message,
            style: context.text.bodyLarge?.copyWith(color: c.muted),
          ),
          if (failure.detail case final d?) ...[
            const SizedBox(height: AppSpace.s2),
            Text(
              'Detail: $d',
              style: context.text.bodyMedium?.copyWith(color: c.muted),
            ),
          ],
          const SizedBox(height: AppSpace.s5),
          for (final a in actions) ...[a, const SizedBox(height: AppSpace.s3)],
          TextButton(onPressed: onClose, child: const Text('Tutup tab')),
        ],
      ),
    );
  }

  String? _publicKey(WidgetRef ref) {
    final id = ref.watch(terminalAccessesProvider).value?[tab.serverId]?.keyId;
    return ref
        .watch(terminalKeyListProvider)
        .value
        ?.where((k) => k.id == id)
        .firstOrNull
        ?.publicKey;
  }
}
