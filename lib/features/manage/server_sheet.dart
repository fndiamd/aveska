import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/config.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../data/ssh/host_keys.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../monitor/monitor_controller.dart';
import '../server_detail/server_token_sheet.dart';
import '../settings/device_key.dart';
import 'forms.dart';

const collectorRepo = 'github.com/fndiamd/aveska-collector';

Future<void> openServerSheet(
  BuildContext context, {
  ServerConfig? server,
  String? workspaceId,
}) => showSheet<void>(
  context,
  (_) => ServerSheet(server: server, workspaceId: workspaceId),
);

/// Five-step "Tambah VPS" wizard, or a single edit form for [server].
class ServerSheet extends ConsumerStatefulWidget {
  const ServerSheet({super.key, this.server, this.workspaceId});

  final ServerConfig? server;
  final String? workspaceId;

  @override
  ConsumerState<ServerSheet> createState() => _ServerSheetState();
}

enum _Test { idle, running, ok, failed }

class _ServerSheetState extends ConsumerState<ServerSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.server?.name);
  late final _host = TextEditingController(text: widget.server?.host);
  late final _port = TextEditingController(
    text: '${widget.server?.port ?? 22}',
  );
  late final _user = TextEditingController(
    text: widget.server?.user ?? 'aveska',
  );
  late ConnectionMode _mode = widget.server?.mode ?? ConnectionMode.ssh;
  String? _workspaceId;
  int _step = 1;
  bool _collectorExists = false;
  _Test _test = _Test.idle;
  HostKey? _hostKey;
  String? _error;
  String? _newId;
  bool _makingKey = false;

  bool get _editing => widget.server != null;

  /// Editing changed the address, so the host key is checked again.
  bool _retest = false;

  bool get _addressChanged =>
      widget.server != null &&
      (widget.server!.host != _host.text.trim() ||
          '${widget.server!.port}' != _port.text.trim());

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _port.dispose();
    _user.dispose();
    super.dispose();
  }

  ServerConfig _draft(String id, String workspaceId) => ServerConfig(
    id: id,
    workspaceId: workspaceId,
    name: _name.text.trim(),
    mode: _mode,
    host: _host.text.trim(),
    port: int.parse(_port.text.trim()),
    user: _user.text.trim(),
  );

  Future<void> _testConnection(String workspaceId) async {
    final id =
        widget.server?.id ??
        (_newId ??= ref.read(workspaceRepoProvider).newId('s'));
    setState(() {
      _step = 5;
      _test = _Test.running;
      _error = null;
    });
    try {
      final key = await ref
          .read(serverRepoProvider)
          .hostFingerprint(_draft(id, workspaceId));
      if (!mounted) return;
      setState(() {
        _hostKey = key;
        _test = _Test.ok;
      });
    } on ServerFailure catch (f) {
      if (!mounted) return;
      setState(() {
        _test = _Test.failed;
        _error =
            f.kind == ServerFailureKind.timeout &&
                _mode == ConnectionMode.tailscale
            ? '${f.kind.message} Pastikan Tailscale aktif di HP ini.'
            : f.kind.message;
      });
    } on OfflineFailure {
      if (!mounted) return;
      setState(() {
        _test = _Test.failed;
        _error = 'HP ini sedang offline.';
      });
    }
  }

  Future<void> _save(String workspaceId) async {
    final server = _draft(widget.server?.id ?? _newId!, workspaceId);
    final key = _hostKey;
    // The user compared this fingerprint on the last step.
    if (key != null) await ref.read(serverRepoProvider).trustHost(server, key);
    await ref.read(workspaceRepoProvider).saveServer(server);
    ref.invalidate(monitorProvider);
    ref.read(selectedWorkspaceProvider.notifier).select(workspaceId);
    final linked =
        !_editing && await ref.read(watcherLinkProvider.future) != null;
    if (!mounted) return;
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    if (!_editing) router.push('/server/${server.id}');
    messenger.showSnackBar(
      SnackBar(
        content: const Text('VPS disimpan'),
        // A new VPS reports to the watcher only after `aveska watcher add`.
        action: linked
            ? SnackBarAction(
                label: 'Hubungkan watcher',
                onPressed: () => showSheet<void>(
                  root,
                  (_) => ServerTokenSheet(server: server),
                ),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(monitorProvider).value?.config;
    final workspaces = config?.workspaces ?? const <Workspace>[];
    final selected = ref.watch(selectedWorkspaceProvider);
    final workspaceId =
        _workspaceId ??
        widget.server?.workspaceId ??
        widget.workspaceId ??
        selected ??
        (workspaces.isEmpty ? '' : workspaces.first.id);

    if (_editing && _retest) {
      return AppSheet(
        title: 'Ubah VPS',
        footer: _resultFooter(workspaceId),
        child: _result(),
      );
    }

    if (_editing) {
      return AppSheet(
        title: 'Ubah VPS',
        footer: SheetFooter(
          actionLabel: 'Simpan',
          onAction: () {
            if (!_form.currentState!.validate()) return;
            if (_addressChanged) {
              setState(() => _retest = true);
              _testConnection(workspaceId);
            } else {
              _save(workspaceId);
            }
          },
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _details(workspaces, workspaceId),
            const SizedBox(height: AppSpace.s3),
            ..._modes(),
          ],
        ),
      );
    }

    final (child, footer) = switch (_step) {
      1 => (
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Bagaimana HP ini terhubung?',
              text: 'Bisa diubah kapan saja.',
            ),
            ..._modes(),
          ],
        ),
        SheetFooter(
          actionLabel: 'Lanjut',
          onAction: () => setState(() => _step = 2),
        ),
      ),
      2 => (
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Di mana servernya?',
              text: 'Pakai user khusus monitoring, bukan root.',
            ),
            _details(workspaces, workspaceId),
          ],
        ),
        SheetFooter(
          backLabel: 'Kembali',
          onBack: () => setState(() => _step = 1),
          actionLabel: 'Lanjut',
          onAction: () {
            if (_form.currentState!.validate()) setState(() => _step = 3);
          },
        ),
      ),
      3 => (
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Collector sudah terpasang?',
              text:
                  'Collector adalah program kecil yang membaca kondisi '
                  'server.',
            ),
            ChoiceTile(
              title: 'Belum ada',
              description: 'Saya pasang di server ini',
              icon: Icons.add,
              selected: !_collectorExists,
              onTap: () => setState(() => _collectorExists = false),
            ),
            const SizedBox(height: AppSpace.s3),
            ChoiceTile(
              title: 'Sudah ada',
              description: 'Server ini sudah dipantau orang lain',
              icon: Icons.check_rounded,
              selected: _collectorExists,
              onTap: () => setState(() => _collectorExists = true),
            ),
          ],
        ),
        SheetFooter(
          backLabel: 'Kembali',
          onBack: () => setState(() => _step = 2),
          actionLabel: 'Lanjut',
          onAction: () => setState(() => _step = 4),
        ),
      ),
      4 => (
        _commands(),
        SheetFooter(
          backLabel: 'Kembali',
          onBack: () => setState(() => _step = 3),
          actionLabel: 'Tes koneksi',
          onAction: ref.watch(deviceKeyProvider).value == null
              ? null
              : () => _testConnection(workspaceId),
        ),
      ),
      _ => (_result(), _resultFooter(workspaceId)),
    };

    return AppSheet(
      title: 'Tambah VPS',
      progress: _step / 5,
      footer: footer,
      child: child,
    );
  }

  List<Widget> _modes() => [
    ChoiceTile(
      title: 'SSH key',
      description: 'Langsung ke IP publik, tanpa aplikasi tambahan',
      icon: Icons.key_outlined,
      selected: _mode == ConnectionMode.ssh,
      onTap: () => setState(() => _mode = ConnectionMode.ssh),
    ),
    const SizedBox(height: AppSpace.s3),
    ChoiceTile(
      title: 'Tailscale',
      description: 'Port SSH publik bisa ditutup, key tetap dipakai',
      icon: Icons.hub_outlined,
      selected: _mode == ConnectionMode.tailscale,
      onTap: () => setState(() => _mode = ConnectionMode.tailscale),
    ),
  ];

  Widget _details(List<Workspace> workspaces, String workspaceId) {
    final ssh = _mode == ConnectionMode.ssh;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: 'Nama',
            hint: 'web-prod-2',
            controller: _name,
            validator: (v) => requiredText(v, 'Isi nama VPS.'),
          ),
          if (workspaces.isNotEmpty)
            LabeledDropdown<String>(
              label: 'Workspace',
              value: workspaceId,
              items: [for (final w in workspaces) (w.id, w.name)],
              onChanged: (v) => setState(() => _workspaceId = v),
            ),
          LabeledField(
            label: ssh ? 'IP atau domain' : 'IP Tailscale',
            hint: ssh ? '203.0.113.30' : '100.64.0.30',
            controller: _host,
            keyboardType: TextInputType.url,
            validator: (v) => requiredText(v, 'Isi alamat server.'),
          ),
          LabeledField(
            label: 'Port',
            controller: _port,
            keyboardType: TextInputType.number,
            validator: validPort,
          ),
          LabeledField(
            label: 'User SSH',
            controller: _user,
            validator: (v) => requiredText(v, 'Isi user SSH.'),
          ),
        ],
      ),
    );
  }

  Widget _commands() {
    final deviceKey = ref.watch(deviceKeyProvider);
    final key = deviceKey.value?.publicKey;
    if (key == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'HP ini belum punya SSH key',
            text:
                'Perintah pemasangan memakai public key HP ini. Buat key '
                'dulu, private key-nya tetap di HP.',
          ),
          if (deviceKey.isLoading || _makingKey)
            const Center(child: CircularProgressIndicator())
          else ...[
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Buat key di HP ini'),
              onPressed: () async {
                setState(() => _makingKey = true);
                await generateDeviceKey(ref);
                if (mounted) setState(() => _makingKey = false);
              },
            ),
            const SizedBox(height: AppSpace.s3),
            OutlinedButton.icon(
              icon: const Icon(Icons.key_outlined),
              label: const Text('Impor dari PC'),
              onPressed: () =>
                  showSheet<void>(context, (_) => const KeyImportSheet()),
            ),
          ],
        ],
      );
    }
    void share(String text) =>
        SharePlus.instance.share(ShareParams(text: text));
    final caption = Text(
      'Key ini hanya bisa membaca data monitoring, tanpa akses shell.',
      style: context.text.bodyMedium?.copyWith(color: context.colors.muted),
    );

    if (_collectorExists) {
      final cmd = 'sudo aveska key add "$key"';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Daftarkan key HP ini',
            text: 'Jalankan di server. Collector tidak perlu dipasang lagi.',
          ),
          CodeBlock(text: cmd, onShare: () => share(cmd)),
          const SizedBox(height: AppSpace.s4),
          caption,
        ],
      );
    }

    const download =
        'curl -fsSL --remote-name-all https://$collectorRepo/releases/latest/'
        'download/{aveska-linux-amd64,SHA256SUMS} && '
        'sha256sum -c --ignore-missing SHA256SUMS';
    final install =
        'sudo install -m 755 aveska-linux-amd64 /usr/local/bin/aveska && '
        'sudo aveska install --key "$key"';
    Widget step(String title) => Padding(
      padding: const EdgeInsets.only(top: AppSpace.s5, bottom: AppSpace.s3),
      child: Text(title, style: context.text.titleMedium),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetQuestion(
          title: 'Pasang collector',
          text:
              'Jalankan dua perintah ini di server, biasanya dari PC. Untuk '
              'server ARM, ganti amd64 dengan arm64.',
        ),
        step('1. Unduh dan cek file'),
        CodeBlock(text: download, onShare: () => share(download)),
        step('2. Pasang dan daftarkan key HP ini'),
        CodeBlock(text: install, onShare: () => share(install)),
        const SizedBox(height: AppSpace.s4),
        caption,
      ],
    );
  }

  Widget _result() {
    final c = context.colors;
    return switch (_test) {
      _Test.ok => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Terhubung',
            text: 'Cocokkan sidik jari server sebelum menyimpan.',
          ),
          CodeBlock(text: _hostKey?.fingerprint ?? ''),
          const SizedBox(height: AppSpace.s4),
          Text(
            'Jenis key ${_hostKey?.type ?? '–'}. Cek di server dengan:',
            style: context.text.bodyMedium?.copyWith(color: c.muted),
          ),
          const SizedBox(height: AppSpace.s2),
          CodeBlock(text: 'ssh-keygen -lf ${hostKeyFile(_hostKey?.type)}'),
          const SizedBox(height: AppSpace.s4),
          Text(
            'Koneksi akan ditolak kalau sidik jari ini berubah.',
            style: context.text.bodyMedium?.copyWith(color: c.muted),
          ),
        ],
      ),
      _Test.failed => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Belum terhubung',
            text: 'Periksa perintah di langkah sebelumnya, lalu coba lagi.',
          ),
          Semantics(
            liveRegion: true,
            child: Text(
              _error ?? '',
              style: context.text.bodyLarge?.copyWith(color: c.down),
            ),
          ),
        ],
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetQuestion(
            title: 'Menghubungi server…',
            text: '${_host.text.trim()}:${_port.text.trim()}',
          ),
          const Center(child: CircularProgressIndicator()),
        ],
      ),
    };
  }

  void _back() => setState(() {
    if (_editing) {
      _retest = false;
    } else {
      _step = 4;
    }
  });

  Widget _resultFooter(String workspaceId) => switch (_test) {
    _Test.ok => SheetFooter(
      backLabel: 'Kembali',
      onBack: _back,
      actionLabel: 'Cocok, simpan',
      dark: false,
      onAction: () => _save(workspaceId),
    ),
    _Test.failed => SheetFooter(
      backLabel: 'Kembali',
      onBack: _back,
      actionLabel: 'Coba lagi',
      onAction: () => _testConnection(workspaceId),
    ),
    _ => const SheetFooter(actionLabel: 'Menunggu', onAction: null),
  };
}

/// The usual OpenSSH public host key file for a key type.
String hostKeyFile(String? type) {
  final t = type ?? '';
  final name = t.contains('ed25519')
      ? 'ed25519'
      : t.contains('ecdsa')
      ? 'ecdsa'
      : t.contains('rsa')
      ? 'rsa'
      : 'ed25519';
  return '/etc/ssh/ssh_host_${name}_key.pub';
}
