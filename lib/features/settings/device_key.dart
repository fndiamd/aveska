import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/config.dart';
import '../../data/models/health.dart';
import '../../data/platform/secure_screen.dart';
import '../../data/providers.dart';
import '../../data/repos/repos.dart';
import '../../data/ssh/key_store.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/status_label.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';

/// The key in use and, during a key change, the new one.
class KeyState {
  const KeyState({this.current, this.pending, this.passed = const {}});

  final DeviceKey? current;
  final DeviceKey? pending;

  /// Servers where [pending] passed its test.
  final Set<String> passed;
}

final keyStateProvider = FutureProvider<KeyState>((ref) async {
  final store = ref.watch(keyStoreProvider);
  final pending = await store.pending();
  return KeyState(
    current: await store.current(),
    pending: pending,
    passed: pending == null
        ? const {}
        : await ref.watch(keyCheckStoreProvider).passed(pending.fingerprint),
  );
}, retry: (_, _) => null);

/// The phone's public key in use, or null before one is made or imported.
final deviceKeyProvider = Provider<AsyncValue<DeviceKey?>>(
  (ref) => ref.watch(keyStateProvider).whenData((s) => s.current),
);

/// Settings row text for the key.
String keySummary(AsyncValue<KeyState> state) => switch (state) {
  AsyncData(value: KeyState(current: null)) => 'Belum ada, buat atau impor',
  AsyncData(value: KeyState(pending: _?)) => 'Penggantian key berjalan',
  AsyncData(value: KeyState(current: final k?)) =>
    k.origin == KeyOrigin.app ? 'Dibuat di HP ini' : 'Diimpor dari PC',
  AsyncError() => 'Tidak bisa dibaca',
  _ => 'Memuat…',
};

/// `sudo aveska key add` for [key], as the user runs it on a server.
String keyAddCommand(DeviceKey key) => 'sudo aveska key add "${key.publicKey}"';

void _share(String text) => SharePlus.instance.share(ShareParams(text: text));

/// Makes the first key, or the new key of a key change, on the phone.
/// Returns the new key's public parts.
Future<DeviceKey> generateDeviceKey(WidgetRef ref) async {
  final key = await ref.read(keyStoreProvider).generate();
  ref.invalidate(keyStateProvider);
  // Servers that failed for lack of a key can be read now.
  ref.read(monitorProvider.notifier).refresh().ignore();
  return key;
}

/// "SSH key" sheet: the key in use, a choice to make one, or a key change
/// in progress.
class KeySheet extends ConsumerWidget {
  const KeySheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(keyStateProvider)) {
      AsyncData(value: KeyState(current: null)) => const NewKeySheet(),
      AsyncData(value: KeyState(pending: _?)) => const KeyRotationSheet(),
      AsyncData(value: KeyState(current: final k?)) => _KeyView(deviceKey: k),
      AsyncError() => AppSheet(
        title: 'SSH key',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Key tidak bisa dibaca',
              text:
                  'Penyimpanan aman HP menolak dibaca. Hapus key, lalu buat '
                  'atau impor lagi dan daftarkan di setiap VPS.',
            ),
            OutlinedButton(
              onPressed: () async {
                await ref.read(keyStoreProvider).delete();
                ref.invalidate(keyStateProvider);
              },
              child: const Text('Hapus key'),
            ),
          ],
        ),
      ),
      _ => const AppSheet(
        title: 'SSH key',
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

class _KeyView extends ConsumerWidget {
  const _KeyView({required this.deviceKey});

  final DeviceKey deviceKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = deviceKey.publicKey;
    return AppSheet(
      title: 'SSH key',
      footer: SheetFooter(
        backLabel: 'Hapus key',
        onBack: () => _confirmDelete(context, ref),
        actionLabel: 'Ganti key',
        onAction: () =>
            showSheet<void>(context, (_) => const NewKeySheet(replacing: true)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Public key HP ini',
            text: 'Aman dibagikan. Daftarkan di server yang mau dipantau.',
          ),
          CodeBlock(text: text, onShare: () => _share(text)),
          const SizedBox(height: AppSpace.s4),
          MergeSemantics(
            child: ListTile(
              leading: const Icon(Icons.fingerprint),
              title: const Text('Sidik jari'),
              subtitle: Text(deviceKey.fingerprint),
            ),
          ),
          MergeSemantics(
            child: ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Private key tersimpan di HP'),
              subtitle: Text(
                deviceKey.origin == KeyOrigin.app
                    ? 'Dibuat di HP ini, tidak ikut backup'
                    : 'Diimpor dari PC, tidak ikut backup',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus key HP ini?'),
        content: const Text(
          'Semua VPS tidak bisa dibaca sampai key baru dibuat dan didaftarkan '
          'lagi. Key di server tidak ikut terhapus.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(keyStoreProvider).delete();
    await ref.read(keyCheckStoreProvider).clear();
    ref.invalidate(keyStateProvider);
  }
}

/// Where a key comes from: made on the phone (the default) or imported.
/// With [replacing] it starts a key change instead of making the first key.
class NewKeySheet extends ConsumerStatefulWidget {
  const NewKeySheet({super.key, this.replacing = false});

  final bool replacing;

  @override
  ConsumerState<NewKeySheet> createState() => _NewKeySheetState();
}

class _NewKeySheetState extends ConsumerState<NewKeySheet> {
  bool _busy = false;

  Future<void> _generate() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await generateDeviceKey(ref);
    if (!mounted) return;
    if (widget.replacing) {
      // The "SSH key" sheet underneath now shows the key change.
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Key baru siap, daftarkan di setiap VPS')),
      );
    } else {
      setState(() => _busy = false);
      messenger.showSnackBar(const SnackBar(content: Text('Key dibuat')));
    }
  }

  Future<void> _import() async {
    final navigator = Navigator.of(context);
    final done = await showSheet<bool>(context, (_) => const KeyImportSheet());
    // A key change goes on in the "SSH key" sheet underneath.
    if (done == true && widget.replacing && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final servers = ref.watch(monitorProvider).value?.config.servers.length;
    return AppSheet(
      title: widget.replacing ? 'Ganti SSH key' : 'SSH key',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.replacing)
            SheetQuestion(
              title: 'Dari mana key barunya?',
              text:
                  'Key lama tetap dipakai sampai key baru terdaftar dan lolos '
                  'tes di ${servers ?? 'semua'} VPS.',
            )
          else
            const SheetQuestion(
              title: 'HP ini belum punya SSH key',
              text:
                  'Key dipakai untuk membaca VPS. Public key-nya yang '
                  'didaftarkan di server.',
            ),
          ChoiceTile(
            title: _busy ? 'Membuat key…' : 'Buat di HP ini',
            description:
                'Disarankan. Private key tidak pernah berpindah perangkat.',
            icon: Icons.add,
            onTap: _busy ? null : _generate,
          ),
          const SizedBox(height: AppSpace.s3),
          ChoiceTile(
            title: 'Impor dari PC',
            description: 'Untuk key khusus HP yang sudah kamu buat',
            icon: Icons.key_outlined,
            onTap: _busy ? null : _import,
          ),
        ],
      ),
    );
  }
}

/// Paste a private key made on the PC, with its passphrase if it has one.
/// With a key already in use, the pasted key starts a key change.
class KeyImportSheet extends ConsumerStatefulWidget {
  const KeyImportSheet({super.key});

  @override
  ConsumerState<KeyImportSheet> createState() => _KeyImportSheetState();
}

class _KeyImportSheetState extends ConsumerState<KeyImportSheet> {
  final _pem = TextEditingController();
  final _passphrase = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // The pasted private key must not end up in a screenshot or the
    // recent-apps preview.
    SecureScreen.set(secure: true).ignore();
  }

  @override
  void dispose() {
    SecureScreen.set(secure: false).ignore();
    _pem.clear();
    _passphrase.clear();
    _pem.dispose();
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final hadKey = await ref.read(keyStoreProvider).current() != null;
      await ref
          .read(keyStoreProvider)
          .import(_pem.text, passphrase: _passphrase.text);
      ref.invalidate(keyStateProvider);
      ref.read(monitorProvider.notifier).refresh().ignore();
      // Leave no copy behind: the fields and, if it was pasted, the
      // clipboard. Clearing the clipboard is best effort.
      _pem.clear();
      _passphrase.clear();
      Clipboard.setData(const ClipboardData(text: '')).ignore();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            hadKey ? 'Key diimpor, daftarkan di setiap VPS' : 'Key diimpor',
          ),
        ),
      );
      if (mounted) navigator.pop(true);
    } on KeyImportFailure catch (f) {
      if (mounted) setState(() => _error = f.error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AppSheet(
      title: 'Impor SSH key',
      footer: SheetFooter(
        actionLabel: _busy ? 'Membaca…' : 'Impor',
        onAction: _busy ? null : _import,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Buat key khusus HP ini',
            text: 'Jalankan di PC, jangan pakai key utama laptop.',
          ),
          const CodeBlock(
            text: 'ssh-keygen -t ed25519 -f aveska-hp -C hp-saya',
          ),
          const SizedBox(height: AppSpace.s4),
          Text(
            'Salin isi file aveska-hp (tanpa .pub) ke sini. Hapus file itu '
            'di PC setelah berhasil.',
            style: context.text.bodyMedium?.copyWith(color: c.muted),
          ),
          const SizedBox(height: AppSpace.s4),
          TextField(
            controller: _pem,
            minLines: 4,
            maxLines: 8,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.multiline,
            style: context.text.bodySmall?.copyWith(fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: 'Private key',
              hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
            ),
          ),
          const SizedBox(height: AppSpace.s3),
          TextField(
            controller: _passphrase,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Passphrase',
              hintText: 'Kosongkan kalau tidak ada',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.s3),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: context.text.bodyLarge?.copyWith(color: c.down),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.s4),
          const NoticeBanner(
            icon: Icons.lock_outline,
            text:
                'Private key disimpan di penyimpanan aman HP dan tidak ikut '
                'backup. Passphrase tidak disimpan.',
          ),
        ],
      ),
    );
  }
}

/// A key change in progress: register the new key on every server, test
/// it there, and only then switch to it. The old key keeps working the
/// whole time, so no server becomes unreadable halfway.
class KeyRotationSheet extends ConsumerStatefulWidget {
  const KeyRotationSheet({super.key});

  @override
  ConsumerState<KeyRotationSheet> createState() => _KeyRotationSheetState();
}

class _KeyRotationSheetState extends ConsumerState<KeyRotationSheet> {
  final _testing = <String>{};
  final _errors = <String, String>{};

  /// The old key after the switch, for the removal command.
  DeviceKey? _retired;
  bool _switched = false;

  Future<void> _test(ServerConfig server, DeviceKey pending) async {
    setState(() {
      _testing.add(server.id);
      _errors.remove(server.id);
    });
    final checks = ref.read(keyCheckStoreProvider);
    try {
      await ref.read(serverRepoProvider).checkPendingKey(server);
      await checks.record(
        server.id,
        pending.fingerprint,
        ref.read(clockProvider).now(),
      );
    } on ServerFailure catch (f) {
      await checks.forget(server.id);
      _errors[server.id] = f.kind == ServerFailureKind.auth
          ? 'Key baru belum terdaftar di server ini.'
          : f.kind.message;
    } on OfflineFailure {
      _errors[server.id] = 'HP ini sedang offline.';
    }
    ref.invalidate(keyStateProvider);
    if (mounted) setState(() => _testing.remove(server.id));
  }

  Future<void> _testAll(List<ServerConfig> servers, DeviceKey pending) =>
      Future.wait([for (final s in servers) _test(s, pending)]);

  Future<void> _switch() async {
    final old = await ref.read(keyStoreProvider).usePending();
    await ref.read(keyCheckStoreProvider).clear();
    // Open connections still use the old key; the next read reconnects.
    final control = ref.read(connectionControlProvider);
    await control?.closeAll();
    control?.retryNow();
    ref.read(monitorProvider.notifier).refresh().ignore();
    if (!mounted) return;
    setState(() {
      _retired = old;
      _switched = true;
    });
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Batalkan penggantian key?'),
        content: const Text(
          'Key baru dihapus dari HP ini dan key lama tetap dipakai. Kalau key '
          'baru sudah didaftarkan di server, hapus juga di sana.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Kembali'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Batalkan'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(keyStoreProvider).discardPending();
    await ref.read(keyCheckStoreProvider).clear();
    ref.invalidate(keyStateProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (_switched) return _done(context);
    final state = ref.watch(keyStateProvider).value;
    final pending = state?.pending;
    final servers =
        ref.watch(monitorProvider).value?.config.servers ??
        const <ServerConfig>[];
    if (state == null || pending == null) {
      return const AppSheet(
        title: 'Ganti SSH key',
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final passed = state.passed;
    final waiting = servers.where((s) => !passed.contains(s.id)).length;
    final cmd = keyAddCommand(pending);
    return AppSheet(
      title: 'Ganti SSH key',
      footer: SheetFooter(
        backLabel: 'Batalkan',
        onBack: _cancel,
        actionLabel: 'Pakai key baru',
        dark: false,
        onAction: waiting == 0 && _testing.isEmpty ? _switch : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Daftarkan key baru di setiap VPS',
            text:
                'Key lama tetap dipakai sampai key baru lolos tes di semua '
                'VPS. Jalankan perintah ini di setiap server.',
          ),
          CodeBlock(text: cmd, onShare: () => _share(cmd)),
          const SizedBox(height: AppSpace.s4),
          MergeSemantics(
            child: ListTile(
              leading: const Icon(Icons.fingerprint),
              title: const Text('Sidik jari key baru'),
              subtitle: Text(pending.fingerprint),
            ),
          ),
          const SizedBox(height: AppSpace.s4),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    waiting == 0
                        ? 'Semua VPS lolos'
                        : '$waiting dari ${servers.length} VPS belum lolos',
                    style: context.text.titleMedium,
                  ),
                ),
              ),
              if (servers.isNotEmpty)
                TextButton(
                  onPressed: _testing.isEmpty
                      ? () => _testAll(servers, pending)
                      : null,
                  child: const Text('Tes semua'),
                ),
            ],
          ),
          if (servers.isEmpty)
            Text(
              'Belum ada VPS. Key baru bisa langsung dipakai.',
              style: context.text.bodyMedium?.copyWith(
                color: context.colors.muted,
              ),
            ),
          for (final s in servers)
            _ServerKeyRow(
              server: s,
              testing: _testing.contains(s.id),
              passed: passed.contains(s.id),
              error: _errors[s.id],
              onTest: () => _test(s, pending),
            ),
        ],
      ),
    );
  }

  Widget _done(BuildContext context) {
    final old = _retired;
    final cmd = old == null
        ? null
        : 'sudo aveska key remove ${old.fingerprint}';
    return AppSheet(
      title: 'Ganti SSH key',
      footer: SheetFooter(
        actionLabel: 'Selesai',
        onAction: () => Navigator.of(context).pop(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Key baru dipakai',
            text:
                'HP ini sudah memakai key baru. Hapus key lama dari setiap '
                'VPS supaya tidak bisa dipakai lagi.',
          ),
          if (cmd != null) CodeBlock(text: cmd, onShare: () => _share(cmd)),
        ],
      ),
    );
  }
}

class _ServerKeyRow extends StatelessWidget {
  const _ServerKeyRow({
    required this.server,
    required this.testing,
    required this.passed,
    required this.error,
    required this.onTest,
  });

  final ServerConfig server;
  final bool testing;
  final bool passed;
  final String? error;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context) {
    final (health, label) = passed
        ? (Health.ok, 'Lolos tes')
        : error != null
        ? (Health.down, 'Gagal')
        : (Health.warn, 'Belum dites');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(server.name, style: context.text.bodyLarge),
                const SizedBox(height: AppSpace.s1),
                StatusLabel(health, label: label),
                if (error != null) ...[
                  const SizedBox(height: AppSpace.s1),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: context.text.bodyMedium?.copyWith(
                        color: context.colors.down,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.s3),
          if (testing)
            const SizedBox.square(
              dimension: AppSize.touch,
              child: Padding(
                padding: EdgeInsets.all(AppSpace.s3),
                child: CircularProgressIndicator(),
              ),
            )
          else
            OutlinedButton(
              onPressed: onTest,
              child: Text(passed ? 'Tes lagi' : 'Tes'),
            ),
        ],
      ),
    );
  }
}
