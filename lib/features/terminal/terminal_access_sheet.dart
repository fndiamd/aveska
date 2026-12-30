import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/providers.dart';
import '../../data/ssh/host_keys.dart';
import '../../data/ssh/ssh_link.dart';
import '../../data/terminal/terminal_models.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_label.dart';
import '../manage/forms.dart';
import '../manage/server_sheet.dart';
import '../server_detail/host_key_panel.dart';
import 'passphrase_field.dart';
import 'terminal_data.dart';
import 'terminal_key_sheets.dart';
import 'terminal_sessions.dart';

String? _validUsername(String? v) {
  if (requiredText(v, '') != null) return 'Isi username untuk login.';
  final name = v!.trim();
  if (name == monitoringUser) {
    return 'User aveska khusus monitoring. Pakai user login lain.';
  }
  return name.contains(RegExp(r'\s'))
      ? 'Username tidak boleh memuat spasi.'
      : null;
}

/// Sets up or changes how the terminal signs in to [server]. A host key is
/// approved here only after the user compared it, and this form is the only
/// place where a changed one can be replaced.
class TerminalAccessSheet extends ConsumerStatefulWidget {
  const TerminalAccessSheet({super.key, required this.server});

  final ServerConfig server;

  @override
  ConsumerState<TerminalAccessSheet> createState() => _AccessSheetState();
}

class _AccessSheetState extends ConsumerState<TerminalAccessSheet> {
  final _form = GlobalKey<FormState>();
  late final _host = TextEditingController(text: widget.server.host);
  late final _port = TextEditingController(text: '${widget.server.port}');
  final _user = TextEditingController();
  String? _keyId;
  bool _loaded = false;

  /// The approved host key and the address it was approved for. Changing
  /// host or port makes it void.
  HostKey? _pinned;
  String? _pinnedAddress;

  /// The sign-in that passed the last test.
  String? _tested;
  TerminalFailure? _failure;
  bool _busy = false;
  bool _compared = false;
  String? _keyError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await ref
        .read(terminalStoreProvider)
        .access(widget.server.id);
    if (!mounted) return;
    setState(() {
      _loaded = true;
      if (saved == null) return;
      _host.text = saved.host;
      _port.text = '${saved.port}';
      _user.text = saved.username;
      _keyId = saved.keyId;
      _pinned = saved.hostKey;
      _pinnedAddress = _address;
    });
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _user.dispose();
    super.dispose();
  }

  String get _address => '${_host.text.trim()}:${_port.text.trim()}';

  String get _signIn => '${_user.text.trim()}@$_address#$_keyId';

  HostKey? get _validPin => _pinnedAddress == _address ? _pinned : null;

  bool _validate() {
    final ok = _form.currentState!.validate();
    setState(() => _keyError = _keyId == null ? 'Pilih key dulu.' : null);
    return ok && _keyId != null;
  }

  TerminalAccess _draft() => TerminalAccess(
    serverId: widget.server.id,
    keyId: _keyId,
    host: _host.text.trim(),
    port: int.parse(_port.text.trim()),
    username: _user.text.trim(),
    hostKey: _validPin,
  );

  /// Signs in, opens a shell, and closes it again.
  Future<void> _test({String? passphrase}) async {
    if (!_validate()) return;
    final signIn = _signIn;
    setState(() {
      _busy = true;
      _failure = null;
      _tested = null;
      _compared = false;
    });
    final sessions = ref.read(terminalSessionsProvider.notifier);
    final keyring = ref.read(terminalKeyringProvider);
    final connector = ref.read(terminalConnectorProvider);
    final draft = _draft();
    SshLink? link;
    TerminalFailure? failure;
    try {
      await keyring.unlock();
      final pem = await keyring.privateKey(
        draft.keyId!,
        passphrase: passphrase,
      );
      link = await connectTerminal(connector, draft, pem);
      await link.shell(columns: 80, rows: 24, timeout: terminalConnectTimeout);
    } on Object catch (e) {
      failure = terminalFailure(e);
    } finally {
      link?.close();
      // While a passphrase or host key is still being settled the key stays
      // open, so the user is not asked to unlock again for the next try.
      if (!_settling(failure) || !mounted) sessions.releaseIdleKeys();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failure = failure;
      _tested = failure == null ? signIn : null;
    });
  }

  static bool _settling(TerminalFailure? f) => switch (f?.issue) {
    TerminalIssue.needsPassphrase ||
    TerminalIssue.wrongPassphrase ||
    TerminalIssue.hostKeyUnknown ||
    TerminalIssue.hostKeyChanged => true,
    _ => false,
  };

  void _trust(TerminalFailure f) {
    final target = f.target!;
    _pinned = f.hostKey!.presented;
    _pinnedAddress = '${target.host}:${target.port}';
    _test();
  }

  Future<void> _addKey() async {
    final id = await openAddTerminalKey(context);
    if (id == null || !mounted) return;
    setState(() {
      _keyId = id;
      _keyError = null;
    });
  }

  Future<void> _save() async {
    if (!_validate()) return;
    if (_tested != _signIn) {
      final ok = await confirmDialog(
        context,
        title: 'Simpan tanpa tes yang lolos?',
        text:
            'Login dengan data ini belum terbukti berhasil. Kamu tetap bisa '
            'menyimpannya dan memperbaikinya nanti.',
        action: 'Simpan',
      );
      if (!ok || !mounted) return;
    }
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(terminalStoreProvider).saveAccess(_draft());
    if (!mounted) return;
    refreshTerminalData(ref);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      const SnackBar(content: Text('Akses terminal disimpan')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keys = ref.watch(terminalKeyListProvider).value;
    if (!_loaded || keys == null) {
      return const AppSheet(
        title: 'Akses terminal',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ref.read(terminalSessionsProvider.notifier).releaseIdleKeys();
        }
      },
      child: AppSheet(
        title: 'Akses terminal',
        footer: SheetFooter(
          backLabel: _busy ? 'Mengetes…' : 'Tes koneksi',
          onBack: _busy ? null : _test,
          actionLabel: 'Simpan',
          onAction: _busy ? null : _save,
        ),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetQuestion(
                title: 'Login ke ${widget.server.name}',
                text:
                    'Pakai user dan key sendiri. Key monitoring tidak pernah '
                    'dipakai untuk terminal.',
              ),
              LabeledField(
                label: 'Host',
                controller: _host,
                validator: (v) => requiredText(v, 'Isi IP atau domain.'),
                onChanged: (_) => setState(() {}),
              ),
              LabeledField(
                label: 'Port',
                controller: _port,
                keyboardType: TextInputType.number,
                validator: validPort,
                onChanged: (_) => setState(() {}),
              ),
              LabeledField(
                label: 'Username',
                hint: 'deploy',
                controller: _user,
                validator: _validUsername,
                onChanged: (_) => setState(() {}),
              ),
              if (_user.text.trim() == 'root')
                const Padding(
                  padding: EdgeInsets.only(bottom: AppSpace.s3),
                  child: NoticeBanner(
                    icon: Icons.warning_amber_rounded,
                    text:
                        'root bisa mengubah apa saja di server. Lebih aman '
                        'pakai user biasa dengan sudo.',
                  ),
                ),
              if (keys.isNotEmpty)
                LabeledDropdown<String?>(
                  label: 'Key',
                  // A key deleted meanwhile is no longer in the list.
                  value: keys.any((k) => k.id == _keyId) ? _keyId : null,
                  items: [
                    if (!keys.any((k) => k.id == _keyId)) (null, 'Pilih key'),
                    for (final k in keys) (k.id, '${k.name} (${k.typeLabel})'),
                  ],
                  onChanged: (id) => setState(() {
                    _keyId = id;
                    _keyError = null;
                  }),
                ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _addKey,
                icon: const Icon(Icons.add),
                label: Text(keys.isEmpty ? 'Buat atau impor key' : 'Key lain'),
              ),
              if (_keyError case final e?) ...[
                const SizedBox(height: AppSpace.s2),
                ErrorLine(e),
              ],
              ..._result(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _result() {
    final failure = _failure;
    if (_busy) {
      return const [SizedBox(height: AppSpace.s5), LinearProgressIndicator()];
    }
    if (failure == null) {
      if (_tested != _signIn) return const [];
      return const [
        SizedBox(height: AppSpace.s4),
        StatusLabel(Health.ok, label: 'Tes berhasil'),
      ];
    }
    final change = failure.hostKey;
    return [
      const SizedBox(height: AppSpace.s5),
      Semantics(
        liveRegion: true,
        header: true,
        child: Text(failure.issue.title, style: context.text.titleMedium),
      ),
      const SizedBox(height: AppSpace.s1),
      Text(
        failure.issue == TerminalIssue.hostKeyChanged
            ? 'Bisa jadi server dipasang ulang, atau ada pihak lain di '
                  'tengah koneksi. Cocokkan lewat jalur lain, misalnya konsol '
                  'provider VPS.'
            : failure.message,
        style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
      ),
      const SizedBox(height: AppSpace.s4),
      ...switch (failure.issue) {
        TerminalIssue.needsPassphrase || TerminalIssue.wrongPassphrase => [
          PassphraseField(onSubmit: (p) => _test(passphrase: p)),
        ],
        TerminalIssue.hostKeyUnknown => [
          HostKeyProof(presented: change!.presented),
          const SizedBox(height: AppSpace.s4),
          OutlinedButton(
            onPressed: () => _trust(failure),
            child: const Text('Percayai dan tes lagi'),
          ),
        ],
        TerminalIssue.hostKeyChanged when change != null => [
          CodeBlock(
            text: 'ssh-keygen -lf ${hostKeyFile(change.presented.type)}',
          ),
          const SizedBox(height: AppSpace.s4),
          HostKeyCompare(change: change),
          CheckboxListTile(
            value: _compared,
            onChanged: (v) => setState(() => _compared = v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Sidik jari di server sama dengan yang ditunjukkan sekarang',
            ),
          ),
          OutlinedButton(
            onPressed: _compared ? () => _trust(failure) : null,
            child: const Text('Ganti identitas dan tes lagi'),
          ),
        ],
        TerminalIssue.auth => [_publicKey()],
        _ => const <Widget>[],
      },
      if (failure.detail case final d?)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.s2),
          child: Text(
            'Detail: $d',
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.muted,
            ),
          ),
        ),
    ];
  }

  Widget _publicKey() {
    final key = ref
        .watch(terminalKeyListProvider)
        .value
        ?.where((k) => k.id == _keyId)
        .firstOrNull;
    return key == null
        ? const SizedBox.shrink()
        : CodeBlock(text: key.publicKey);
  }
}

/// A host key seen for the first time, with the command that prints it on
/// the server.
class HostKeyProof extends StatelessWidget {
  const HostKeyProof({super.key, required this.presented});

  final HostKey presented;

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodyMedium?.copyWith(
      color: context.colors.muted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Ditunjukkan server sekarang', style: muted),
        const SizedBox(height: AppSpace.s2),
        CodeBlock(text: '${presented.type}\n${presented.fingerprint}'),
        const SizedBox(height: AppSpace.s4),
        Text('Jalankan di server untuk mencocokkan', style: muted),
        const SizedBox(height: AppSpace.s2),
        CodeBlock(text: 'ssh-keygen -lf ${hostKeyFile(presented.type)}'),
      ],
    );
  }
}
