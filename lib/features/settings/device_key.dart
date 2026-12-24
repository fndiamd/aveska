import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/providers.dart';
import '../../data/ssh/key_store.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/detail_parts.dart';
import '../../widgets/empty_state.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';
import 'device_settings.dart';

final storedKeyProvider = FutureProvider<DeviceKey?>(
  (ref) => ref.watch(keyStoreProvider)!.current(),
  retry: (_, _) => null,
);

/// The phone's public key. On sample data it is the placeholder from
/// [DeviceSettings]; otherwise the key in secure storage, or null before
/// one is imported.
final deviceKeyProvider = Provider<AsyncValue<DeviceKey?>>((ref) {
  if (ref.watch(keyStoreProvider) == null) {
    final s = ref.watch(deviceSettingsProvider);
    return AsyncData(
      DeviceKey(
        type: 'ssh-ed25519',
        publicKey: s.publicKey,
        fingerprint: 'SHA256:CONTOH-SIDIK-JARI-KEY',
      ),
    );
  }
  return ref.watch(storedKeyProvider);
});

/// "SSH key" sheet with a real key store: shows the stored public key, or
/// takes a pasted private key. Replacing a key that is in use, keeping the
/// old one until the new one works everywhere, comes in Tahap 7.
class StoredKeySheet extends ConsumerWidget {
  const StoredKeySheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = ref.watch(deviceKeyProvider);
    return switch (key) {
      AsyncData(value: final k?) => _KeyView(deviceKey: k),
      AsyncData() => const KeyImportSheet(),
      AsyncError() => AppSheet(
        title: 'SSH key',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Key tidak bisa dibaca',
              text:
                  'Penyimpanan aman HP menolak dibaca. Hapus key lalu impor '
                  'lagi dari PC.',
            ),
            OutlinedButton(
              onPressed: () async {
                await ref.read(keyStoreProvider)!.delete();
                ref.invalidate(storedKeyProvider);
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
        actionLabel: 'Hapus key',
        dark: false,
        onAction: () => _confirmDelete(context, ref),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Public key HP ini',
            text: 'Aman dibagikan. Daftarkan di server yang mau dipantau.',
          ),
          CodeBlock(
            text: text,
            onShare: () => SharePlus.instance.share(ShareParams(text: text)),
          ),
          const SizedBox(height: AppSpace.s4),
          MergeSemantics(
            child: ListTile(
              leading: const Icon(Icons.fingerprint),
              title: const Text('Sidik jari'),
              subtitle: Text(deviceKey.fingerprint),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Private key tersimpan di HP'),
            subtitle: Text('Diimpor dari PC, tidak ikut backup'),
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
          'Semua VPS tidak bisa dibaca sampai key diimpor lagi. Key di '
          'server tidak ikut terhapus.',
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
    await ref.read(keyStoreProvider)!.delete();
    ref.invalidate(storedKeyProvider);
  }
}

/// Paste a private key made on the PC, with its passphrase if it has one.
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
  void dispose() {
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
    try {
      await ref
          .read(keyStoreProvider)!
          .import(_pem.text, passphrase: _passphrase.text);
      ref.invalidate(storedKeyProvider);
      messenger.showSnackBar(const SnackBar(content: Text('Key diimpor')));
      // Servers that failed for lack of a key can be read now.
      ref.read(monitorProvider.notifier).refresh().ignore();
      // Leave no copy behind: the fields and, if it was pasted, the
      // clipboard. Clearing the clipboard is best effort.
      _pem.clear();
      _passphrase.clear();
      Clipboard.setData(const ClipboardData(text: '')).ignore();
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
