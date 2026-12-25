import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/format.dart';
import '../../data/models/health.dart';
import '../../data/providers.dart';
import '../../data/watcher/watcher_client.dart';
import '../../data/watcher/watcher_link.dart';
import '../../theme/app_theme.dart';
import '../../theme/aveska_tokens.dart';
import '../../widgets/app_sheet.dart';
import '../manage/forms.dart';
import '../monitor/monitor_controller.dart';
import 'device_settings.dart';

/// One line about the watcher for the settings card.
(String, String, Health) watcherSummary(WatcherLink? l, DateTime now) {
  if (l == null) {
    return (
      'Pasang watcher',
      'Tanpa watcher, alert hanya muncul saat aplikasi dibuka.',
      Health.warn,
    );
  }
  if (l.revoked) {
    return (
      'Watcher memutus HP ini',
      'Pasang ulang dengan kode baru dari sudo aveska-watcher pair.',
      Health.down,
    );
  }
  if (l.needsChoice) {
    return (
      'Pilih konfigurasi',
      'Konfigurasi di HP ini dan di watcher berbeda.',
      Health.warn,
    );
  }
  if (l.dirty) {
    return (
      'Watcher terpasang',
      'Perubahan belum terkirim ke watcher. Dicoba lagi otomatis.',
      Health.warn,
    );
  }
  return (
    'Watcher terpasang',
    l.syncedAt == null
        ? 'Alert tetap masuk saat VPS mati atau aplikasi ditutup.'
        : 'Alert tetap masuk saat VPS mati atau aplikasi ditutup. '
              'Sinkron ${formatAgo(l.syncedAt!, now)}.',
    Health.ok,
  );
}

/// Opens pairing, or the status of the paired watcher.
Future<void> openWatcher(BuildContext context, WidgetRef ref) async {
  final link = await ref.read(watcherLinkProvider.future);
  if (!context.mounted) return;
  if (link == null || link.revoked) {
    await showSheet<void>(context, (_) => const PairSheet());
  } else if (link.needsChoice) {
    await showSheet<void>(context, (_) => const ConfigChoiceSheet());
  } else {
    await showSheet<void>(context, (_) => const WatcherStatusSheet());
  }
}

void _reload(WidgetRef ref) {
  ref.invalidate(watcherLinkProvider);
  ref.read(monitorProvider.notifier).refresh(manual: false);
}

/// Pairing with the code from `sudo aveska-watcher pair`.
class PairSheet extends ConsumerStatefulWidget {
  const PairSheet({super.key});

  @override
  ConsumerState<PairSheet> createState() => _PairSheetState();
}

class _PairSheetState extends ConsumerState<PairSheet> {
  final _form = GlobalKey<FormState>();
  final _url = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController(text: 'HP Aveska');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final outcome = await ref
          .read(watcherRepoProvider)
          .pair(
            base: WatcherClient.parseBase(_url.text)!,
            code: _code.text.trim(),
            deviceName: _name.text.trim(),
          );
      if (!mounted) return;
      _reload(ref);
      navigator.pop();
      switch (outcome) {
        case PairOutcome.sent:
          messenger.showSnackBar(
            const SnackBar(content: Text('Terhubung. Konfigurasi dikirim.')),
          );
        case PairOutcome.restored:
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Konfigurasi dipulihkan. Buka setiap VPS untuk mendaftarkan '
                'key HP ini.',
              ),
            ),
          );
        case PairOutcome.needsChoice:
          if (context.mounted) {
            await showSheet<void>(context, (_) => const ConfigChoiceSheet());
          }
      }
    } on WatcherFailure catch (f) {
      if (mounted) setState(() => _error = f.text);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Jawaban watcher tidak dikenal. Cek alamatnya.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Pasang watcher',
      footer: SheetFooter(
        actionLabel: _busy ? 'Menghubungkan…' : 'Hubungkan',
        onAction: _busy ? null : _pair,
      ),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetQuestion(
              title: 'Hubungkan watcher kamu',
              text:
                  'Watcher berjalan di VPS lain dan mengirim alert saat server '
                  'mati. Di VPS watcher, jalankan sudo aveska-watcher pair '
                  'untuk mendapat kode.',
            ),
            LabeledField(
              label: 'Alamat',
              hint: 'https://watcher.example.com',
              controller: _url,
              keyboardType: TextInputType.url,
              validator: (v) => WatcherClient.parseBase(v ?? '') == null
                  ? 'Alamat harus diawali https:// dan tanpa nama pengguna.'
                  : null,
            ),
            LabeledField(
              label: 'Kode pairing',
              hint: '6 angka',
              controller: _code,
              keyboardType: TextInputType.number,
              validator: (v) => RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
                  ? null
                  : 'Kode terdiri dari 6 angka.',
            ),
            LabeledField(
              label: 'Nama HP ini',
              controller: _name,
              validator: (v) {
                final t = v?.trim() ?? '';
                return t.isEmpty || t.length > 60 || t.contains('\n')
                    ? 'Isi 1-60 karakter.'
                    : null;
              },
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.s2),
                child: Text(
                  _error!,
                  style: context.text.bodyMedium?.copyWith(
                    color: context.colors.down,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The phone and the watcher hold different configs.
class ConfigChoiceSheet extends ConsumerStatefulWidget {
  const ConfigChoiceSheet({super.key});

  @override
  ConsumerState<ConfigChoiceSheet> createState() => _ConfigChoiceSheetState();
}

class _ConfigChoiceSheetState extends ConsumerState<ConfigChoiceSheet> {
  bool _busy = false;

  Future<void> _choose(bool useWatcher) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = ref.read(watcherRepoProvider);
    try {
      await (useWatcher ? repo.useWatcherConfig() : repo.usePhoneConfig());
      _reload(ref);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            useWatcher
                ? 'Konfigurasi watcher dipakai di HP ini.'
                : 'Konfigurasi HP ini dikirim ke watcher.',
          ),
        ),
      );
    } on WatcherFailure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.text)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: 'Pilih konfigurasi',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetQuestion(
            title: 'Konfigurasi mana yang dipakai?',
            text:
                'Daftar VPS, app, batas, dan jam tenang di HP ini berbeda '
                'dengan yang tersimpan di watcher, misalnya karena diubah dari '
                'HP lain. Yang tidak dipilih akan diganti.',
          ),
          ChoiceTile(
            icon: Icons.cloud_download_outlined,
            title: 'Pakai konfigurasi watcher',
            description:
                'Cocok untuk HP baru. Host key setiap VPS diminta lagi.',
            onTap: _busy ? null : () => _choose(true),
          ),
          const SizedBox(height: AppSpace.s3),
          ChoiceTile(
            icon: Icons.cloud_upload_outlined,
            title: 'Kirim konfigurasi HP ini',
            description: 'Menimpa konfigurasi yang tersimpan di watcher.',
            onTap: _busy ? null : () => _choose(false),
          ),
        ],
      ),
    );
  }
}

/// Status of the paired watcher, with test and unpair.
class WatcherStatusSheet extends ConsumerStatefulWidget {
  const WatcherStatusSheet({super.key});

  @override
  ConsumerState<WatcherStatusSheet> createState() => _WatcherStatusSheetState();
}

class _WatcherStatusSheetState extends ConsumerState<WatcherStatusSheet> {
  bool _busy = false;

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final text = await action();
      messenger.showSnackBar(SnackBar(content: Text(text)));
    } on WatcherFailure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.text)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.watch(watcherLinkProvider).value;
    final now = ref.watch(clockProvider).now();
    final repo = ref.read(watcherRepoProvider);
    if (link == null) return const PairSheet();
    final (_, detail, _) = watcherSummary(link, now);
    return AppSheet(
      title: 'Watcher',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.link),
            title: Text(link.url),
            subtitle: Text('${link.deviceName} (${link.deviceId})'),
          ),
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('Konfigurasi'),
            subtitle: Text(detail),
          ),
          const SizedBox(height: AppSpace.s3),
          OutlinedButton.icon(
            icon: const Icon(Icons.sync),
            label: const Text('Sinkronkan sekarang'),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    final r = await repo.sync();
                    _reload(ref);
                    return switch (r) {
                      SyncResult.synced => 'Konfigurasi sudah sama.',
                      SyncResult.needsChoice =>
                        'Konfigurasi berbeda. Buka lagi untuk memilih.',
                      SyncResult.revoked => const WatcherFailure(
                        WatcherFailureKind.unauthorized,
                      ).text,
                      _ => const WatcherFailure(
                        WatcherFailureKind.unreachable,
                      ).text,
                    };
                  }),
          ),
          const SizedBox(height: AppSpace.s3),
          OutlinedButton.icon(
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Kirim notifikasi uji'),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    await repo.testNotification();
                    return 'Notifikasi uji dikirim. Cek HP dan Telegram.';
                  }),
          ),
          const SizedBox(height: AppSpace.s3),
          TextButton.icon(
            icon: const Icon(Icons.link_off),
            label: const Text('Putuskan watcher'),
            onPressed: _busy ? null : () => _unpair(context),
          ),
          Text(
            'Memutus hanya menghapus watcher dari HP ini. Data VPS tetap '
            'tampil lewat SSH. Cabut HP di watcher dengan '
            'sudo aveska-watcher revoke ${link.deviceId}.',
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.muted,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _unpair(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(watcherRepoProvider).unpair();
    ref
        .read(deviceSettingsProvider.notifier)
        .update((s) => s.copyWith(push: false));
    _reload(ref);
    navigator.pop();
    messenger.showSnackBar(
      const SnackBar(content: Text('Watcher diputus dari HP ini.')),
    );
  }
}
