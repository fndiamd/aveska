import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/platform/key_file.dart';
import '../../data/platform/secure_screen.dart';
import '../../data/providers.dart';
import '../../data/ssh/key_store.dart';
import '../../data/terminal/terminal_keyring.dart';
import '../../data/terminal/terminal_keys.dart';
import '../../data/terminal/terminal_models.dart';
import '../../data/terminal/terminal_store.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../manage/forms.dart';
import 'terminal_data.dart';

/// Reads a private key file the user picks; tests replace it.
final keyFilePickerProvider = Provider<Future<String?> Function()>(
  (ref) => pickKeyFile,
);

/// Adds a terminal key and returns its id, or null when cancelled.
Future<String?> openAddTerminalKey(BuildContext context) async {
  final import = await showAppSheet<bool>(
    context,
    title: 'Tambah key terminal',
    builder: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetQuestion(
          title: 'Dari mana key-nya?',
          text:
              'Key terminal terpisah dari key monitoring dan bisa dipakai di '
              'beberapa server.',
        ),
        ChoiceTile(
          title: 'Buat di HP ini',
          description: 'Disarankan. Private key tidak berpindah perangkat.',
          icon: Icons.add,
          onTap: () => Navigator.of(sheet).pop(false),
        ),
        const SizedBox(height: AppSpace.s3),
        ChoiceTile(
          title: 'Impor',
          description: 'Tempel atau pilih file private key OpenSSH',
          icon: Icons.key_outlined,
          onTap: () => Navigator.of(sheet).pop(true),
        ),
      ],
    ),
  );
  if (import == null || !context.mounted) return null;
  return showSheet<String>(
    context,
    (_) => import ? const _ImportSheet() : const _GenerateSheet(),
  );
}

/// The public key and what to do with it on the server.
class PublicKeyHelp extends StatelessWidget {
  const PublicKeyHelp({super.key, required this.publicKey});

  final String publicKey;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CodeBlock(
        text: publicKey,
        onShare: () => SharePlus.instance.share(ShareParams(text: publicKey)),
      ),
      const SizedBox(height: AppSpace.s4),
      const NoticeBanner(
        icon: Icons.info_outline,
        text:
            'Tambahkan sebagai satu baris di ~/.ssh/authorized_keys milik '
            'user yang dipakai login. Pakai user biasa, bukan aveska.',
      ),
    ],
  );
}

class _GenerateSheet extends ConsumerStatefulWidget {
  const _GenerateSheet();

  @override
  ConsumerState<_GenerateSheet> createState() => _GenerateSheetState();
}

class _GenerateSheetState extends ConsumerState<_GenerateSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(text: 'Key terminal');
  SshKeyInfo? _made;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final key = await ref
          .read(terminalKeysProvider)
          .generate(_name.text.trim());
      if (!mounted) return;
      refreshTerminalData(ref);
      setState(() => _made = key);
    } on KeyVaultFailure catch (f) {
      if (mounted) setState(() => _error = f.error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final made = _made;
    if (made != null) {
      return AppSheet(
        title: 'Key terminal',
        footer: SheetFooter(
          actionLabel: 'Selesai',
          onAction: () => Navigator.of(context).pop(made.id),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Daftarkan public key di server',
              text: 'Aman dibagikan. Bisa dilihat lagi di Setelan.',
            ),
            PublicKeyHelp(publicKey: made.publicKey),
          ],
        ),
      );
    }
    return AppSheet(
      title: 'Buat key terminal',
      footer: SheetFooter(
        actionLabel: _busy ? 'Membuat…' : 'Buat key',
        onAction: _busy ? null : _create,
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Beri nama key',
              text: 'HP meminta sidik jari atau kunci layar untuk menyimpan.',
            ),
            LabeledField(
              label: 'Nama key',
              controller: _name,
              validator: (v) => requiredText(v, 'Isi nama key.'),
            ),
            if (_error case final e?) ErrorLine(e),
          ],
        ),
      ),
    );
  }
}

class _ImportSheet extends ConsumerStatefulWidget {
  const _ImportSheet();

  @override
  ConsumerState<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends ConsumerState<_ImportSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(text: 'Key terminal');
  final _pem = TextEditingController();
  final _passphrase = TextEditingController();
  bool _savePassphrase = false;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Keeps the pasted private key out of screenshots and recent apps.
    SecureScreen.set(secure: true).ignore();
  }

  @override
  void dispose() {
    SecureScreen.set(secure: false).ignore();
    _name.dispose();
    _pem.dispose();
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => _error = null);
    try {
      final text = await ref.read(keyFilePickerProvider)();
      if (text != null && mounted) setState(() => _pem.text = text);
    } on KeyImportFailure catch (f) {
      if (mounted) setState(() => _error = f.error.message);
    } on Exception {
      if (mounted) setState(() => _error = 'File tidak bisa dibaca.');
    }
  }

  Future<void> _import() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final key = await ref
          .read(terminalKeysProvider)
          .import(
            _name.text.trim(),
            _pem.text,
            passphrase: _passphrase.text,
            savePassphrase: _savePassphrase,
          );
      // Leave no copy behind: the fields and, if it was pasted, the
      // clipboard. Clearing the clipboard is best effort.
      _pem.clear();
      _passphrase.clear();
      Clipboard.setData(const ClipboardData(text: '')).ignore();
      if (!mounted) return;
      refreshTerminalData(ref);
      messenger.showSnackBar(const SnackBar(content: Text('Key diimpor')));
      Navigator.of(context).pop(key.id);
    } on KeyImportFailure catch (f) {
      if (mounted) setState(() => _error = f.error.message);
    } on KeyRejected catch (r) {
      if (mounted) setState(() => _error = r.message);
    } on KeyVaultFailure catch (f) {
      if (mounted) setState(() => _error = f.error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Impor key terminal',
      footer: SheetFooter(
        actionLabel: _busy ? 'Membaca…' : 'Impor',
        onAction: _busy ? null : _import,
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LabeledField(
              label: 'Nama key',
              controller: _name,
              validator: (v) => requiredText(v, 'Isi nama key.'),
            ),
            TextField(
              controller: _pem,
              minLines: 4,
              maxLines: 8,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.multiline,
              style: context.text.bodyMedium?.copyWith(fontFamily: 'monospace'),
              decoration: const InputDecoration(
                labelText: 'Private key',
                hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
              ),
            ),
            const SizedBox(height: AppSpace.s3),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text('Pilih file'),
            ),
            const SizedBox(height: AppSpace.s4),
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
            CheckboxListTile(
              value: _savePassphrase,
              onChanged: (v) => setState(() => _savePassphrase = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Simpan passphrase di HP'),
              subtitle: const Text(
                'Kalau tidak, ditanya saat membuka terminal.',
              ),
            ),
            if (_error case final e?) ...[
              ErrorLine(e),
              const SizedBox(height: AppSpace.s3),
            ],
            const NoticeBanner(
              icon: Icons.lock_outline,
              text:
                  'Key disimpan di penyimpanan aman HP, tidak ikut backup, '
                  'dan tidak bisa dilihat lagi setelah disimpan.',
            ),
          ],
        ),
      ),
    );
  }
}

/// One key: its public part, where it is used, and delete.
class TerminalKeySheet extends ConsumerWidget {
  const TerminalKeySheet({super.key, required this.info});

  final SshKeyInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = serversUsingKey(ref, info.id);
    return AppSheet(
      title: info.name,
      footer: SheetFooter(
        backLabel: 'Hapus key',
        onBack: () => _delete(context, ref, users),
        actionLabel: 'Selesai',
        onAction: () => Navigator.of(context).pop(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PublicKeyHelp(publicKey: info.publicKey),
          const SizedBox(height: AppSpace.s4),
          MergeSemantics(
            child: ListTile(
              leading: const Icon(Icons.fingerprint),
              title: Text('Sidik jari ${info.typeLabel}'),
              subtitle: Text(info.fingerprint),
            ),
          ),
          MergeSemantics(
            child: ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Dipakai di'),
              subtitle: Text(
                users.isEmpty ? 'Belum ada server' : users.join(', '),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    List<String> users,
  ) async {
    if (users.isNotEmpty) return _refuse(context, users);
    final ok = await confirmDialog(
      context,
      title: 'Hapus key ini?',
      text:
          'Private key dihapus dari HP dan tidak bisa dikembalikan. Public '
          'key di server harus dihapus sendiri dari ~/.ssh/authorized_keys.',
      action: 'Hapus',
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(terminalKeysProvider).delete(info.id);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Key dihapus. Hapus juga public key di server.'),
        ),
      );
      if (context.mounted) Navigator.of(context).pop();
    } on KeyInUse catch (e) {
      if (context.mounted) await _refuse(context, e.serverIds);
    } on KeyVaultFailure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.error.message)));
    }
    if (context.mounted) refreshTerminalData(ref);
  }

  Future<void> _refuse(BuildContext context, List<String> users) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Key masih dipakai'),
          content: Text(
            'Ganti key atau hapus akses terminal di server ini dulu: '
            '${users.join(', ')}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Mengerti'),
            ),
          ],
        ),
      );
}
