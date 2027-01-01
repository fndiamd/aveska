import 'package:aveska/data/providers.dart';
import 'package:aveska/data/repos/fake/fake_backend.dart';
import 'package:aveska/features/settings/device_key.dart';
import 'package:aveska/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

void main() {
  group('alerts', () {
    testWidgets('list, filter and open', (tester) async {
      await pumpApp(tester, location: '/alerts');
      expect(find.text('VPS toko-client tidak merespons'), findsOneWidget);
      expect(find.text('Disk db-prod-1 mencapai 91%'), findsOneWidget);
      expect(find.textContaining('selesai'), findsWidgets);

      await tapOn(tester, find.widgetWithText(ChoiceChip, 'Client A'));
      expect(find.text('Disk db-prod-1 mencapai 91%'), findsNothing);
      expect(find.text('Toko online tidak bisa diakses'), findsOneWidget);

      await tapOn(tester, find.text('Toko online tidak bisa diakses'));
      expect(find.text('Detail alert'), findsOneWidget);
      await tapOn(tester, find.text('Buka detail'));
      expect(find.text('Kemungkinan VPS mati'), findsOneWidget);
    });

    testWidgets('mute and unmute', (tester) async {
      await pumpApp(tester, location: '/alerts');
      await tapOn(tester, find.text('Disk db-prod-1 mencapai 91%'));
      await tapOn(tester, find.text('Bisukan 30 menit'));
      expect(find.text('Dibisukan 30 menit'), findsOneWidget);
      expect(find.textContaining('dibisukan'), findsOneWidget);
      await waitForSnackBar(tester);

      await tapOn(tester, find.text('Disk db-prod-1 mencapai 91%'));
      await tapOn(tester, find.text('Bunyikan lagi'));
      expect(find.textContaining(', dibisukan'), findsNothing);
    });

    testWidgets('resolved alerts cannot be muted', (tester) async {
      await pumpApp(tester, location: '/alerts');
      await tapOn(tester, find.text('Portal data kembali normal'));
      expect(find.text('Bisukan 30 menit'), findsNothing);
      expect(find.textContaining('Pulih pukul'), findsOneWidget);
    });

    testWidgets('without a watcher', (tester) async {
      await pumpApp(tester, location: '/alerts', paired: false);
      expect(find.text('Belum ada watcher'), findsOneWidget);
      await tapOn(tester, find.text('Pasang watcher'));
      expect(find.text('Batas resource'), findsOneWidget);
    });

    testWidgets('offline without data', (tester) async {
      await pumpApp(
        tester,
        location: '/alerts',
        scenario: FakeScenario.offline,
      );
      expect(find.text('Tidak ada koneksi'), findsOneWidget);
    });
  });

  group('settings', () {
    testWidgets('limits change what the monitor flags', (tester) async {
      await pumpApp(tester, location: '/settings');
      expect(find.text('Disk 80%, RAM 90%'), findsOneWidget);
      await tapOn(tester, find.text('Batas resource'));
      for (var i = 0; i < 3; i++) {
        await tapOn(tester, find.byTooltip('Tambah Disk'));
      }
      expect(find.text('95%'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.add).first,
            )
            .onPressed,
        isNull,
        reason: '95% is the maximum',
      );
      await tapOn(tester, find.text('Selesai'));
      expect(find.text('Disk 95%, RAM 90%'), findsOneWidget);

      await tapOn(tester, find.text('Pantau'));
      expect(find.text('laravel-worker mati'), findsOneWidget);
    });

    testWidgets('quiet hours are off by default', (tester) async {
      await pumpApp(tester, location: '/settings');
      expect(find.text('Mati'), findsOneWidget);
      await tapOn(tester, find.text('Jam tenang'));
      await tapOn(tester, find.text('Aktifkan jam tenang'));
      expect(find.text('Mulai 22.00'), findsOneWidget);
      expect(find.text('Hanya yang kritis'), findsNWidgets(3));
      await tapOn(tester, find.text('Pribadi'));
      expect(find.text('Selalu kirim'), findsOneWidget);
      await tapOn(tester, find.text('Selesai'));
      expect(find.text('22.00–07.00, 2 workspace'), findsOneWidget);
    });

    testWidgets('key change keeps the old key until every VPS passed', (
      tester,
    ) async {
      final backend = await pumpApp(tester, location: '/settings');
      final keys = ProviderScope.containerOf(
        tester.element(find.byType(AveskaApp)),
      ).read(keyStoreProvider);
      final old = (await tester.runAsync(keys.current))!;
      await tapOn(tester, find.text('SSH key HP ini'));
      expect(find.text(old.publicKey), findsOneWidget);

      await tapOn(tester, find.text('Ganti key'));
      await tapOn(tester, find.text('Buat di HP ini'));
      expect(find.text('Daftarkan key baru di setiap VPS'), findsOneWidget);
      final next = (await tester.runAsync(keys.pending))!;
      expect(next.fingerprint, isNot(old.fingerprint));
      expect(find.text(keyAddCommand(next)), findsOneWidget);
      // Still reading the servers with the old key.
      expect(
        (await tester.runAsync(keys.current))!.fingerprint,
        old.fingerprint,
      );
      expect(find.text('5 dari 5 VPS belum lolos'), findsOneWidget);
      Finder use() => find.widgetWithText(FilledButton, 'Pakai key baru');
      expect(tester.widget<FilledButton>(use()).onPressed, isNull);

      // One server does not know the new key yet.
      final first = (await backend.config()).servers.first;
      backend.newKeyMissing.add(first.id);
      await tapOn(tester, find.text('Tes semua'));
      expect(
        find.text('Key baru belum terdaftar di server ini.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(use()).onPressed, isNull);

      // Registered now: test that one again.
      backend.newKeyMissing.clear();
      await tapOn(tester, find.widgetWithText(OutlinedButton, 'Tes').first);
      expect(find.text('Semua VPS lolos'), findsOneWidget);
      await tapOn(tester, use());
      expect(find.text('Key baru dipakai'), findsOneWidget);
      expect(
        find.text('sudo aveska key remove ${old.fingerprint}'),
        findsOneWidget,
      );
      expect(
        (await tester.runAsync(keys.current))!.fingerprint,
        next.fingerprint,
      );
    });

    testWidgets('pairs a watcher with a code', (tester) async {
      final backend = await pumpApp(
        tester,
        location: '/settings',
        paired: false,
      );
      expect(find.text('Pasang watcher'), findsOneWidget);
      await tapOn(tester, find.text('Pasang watcher'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat'),
        'watcher',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Kode pairing'),
        '12',
      );
      await tapOn(tester, find.text('Hubungkan'));
      expect(
        find.text('Alamat harus diawali https:// dan tanpa nama pengguna.'),
        findsOneWidget,
      );
      expect(find.text('Kode terdiri dari 6 angka.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat'),
        'https://watcher.example.com/',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Kode pairing'),
        '000000',
      );
      await tapOn(tester, find.text('Hubungkan'));
      expect(find.textContaining('Kode salah'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Kode pairing'),
        FakeWatcherRepo.sampleCode,
      );
      await tapOn(tester, find.text('Hubungkan'));
      expect(find.text('Terhubung. Konfigurasi dikirim.'), findsOneWidget);
      expect(backend.watcherLink?.url, 'https://watcher.example.com');
      await waitForSnackBar(tester);
      expect(find.text('Watcher terpasang'), findsOneWidget);
    });

    testWidgets('watcher status: test notification and unpair', (tester) async {
      final backend = await pumpApp(tester, location: '/settings');
      await tapOn(tester, find.text('Watcher terpasang'));
      expect(find.text('https://watcher.example.com'), findsOneWidget);
      await tapOn(tester, find.text('Kirim notifikasi uji'));
      expect(backend.testNotifications, 1);
      await waitForSnackBar(tester);
      await tapOn(tester, find.text('Putuskan watcher'));
      expect(backend.watcherLink, isNull);
      await waitForSnackBar(tester);
      expect(find.text('Pasang watcher'), findsOneWidget);
    });

    testWidgets('telegram switch is synced config', (tester) async {
      final backend = await pumpApp(tester, location: '/settings');
      expect(find.text('Setiap alert juga ke Telegram'), findsOneWidget);
      await tapOn(tester, find.text('Telegram'));
      expect((await backend.config()).telegram, isFalse);
      expect(find.text('Hanya saat push tidak sampai'), findsOneWidget);
    });

    testWidgets('telegram switch needs a watcher', (tester) async {
      await pumpApp(tester, location: '/settings', paired: false);
      expect(find.text('Dikirim watcher; pasang watcher dulu'), findsOneWidget);
    });

    testWidgets('daily reminder is synced config', (tester) async {
      final backend = await pumpApp(tester, location: '/settings');
      await scrollTo(tester, find.text('Jam pengingat'));
      expect(find.text('09.00'), findsOneWidget);
      expect(find.textContaining('tiap 30 menit'), findsOneWidget);

      await tapOn(tester, find.text('Jam pengingat'));
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tapOn(tester, find.text('OK'));
      expect((await backend.config()).remind.at, '09:00');

      await tapOn(tester, find.text('Pengingat harian'));
      expect((await backend.config()).remind.daily, isFalse);
      final time = find.ancestor(
        of: find.text('Jam pengingat'),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(time).enabled, isFalse);
    });

    testWidgets('daily reminder is hidden without a watcher', (tester) async {
      await pumpApp(tester, location: '/settings', paired: false);
      await scrollTo(tester, find.text('Pembaruan otomatis'));
      expect(find.text('Pengingat harian'), findsNothing);
      expect(find.text('Jam pengingat'), findsNothing);
    });

    testWidgets('refresh interval', (tester) async {
      await pumpApp(tester, location: '/settings');
      await tapOn(tester, find.text('Pembaruan otomatis'));
      await tapOn(tester, find.text('Tiap 60 detik'));
      await tapOn(tester, find.text('Selesai'));
      expect(find.text('Tiap 60 detik'), findsOneWidget);
    });
  });

  for (final location in ['/alerts', '/settings']) {
    testWidgets('$location at 360 wide and 200% text', (tester) async {
      await pumpApp(
        tester,
        location: location,
        size: narrowPhone,
        textScale: 2,
      );
      for (var i = 0; i < 8; i++) {
        await tester.drag(vertical.first, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('$location meets guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, location: location);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }

  testWidgets('alert sheet at 360 wide and 200% text', (tester) async {
    await pumpApp(tester, location: '/alerts', size: narrowPhone, textScale: 2);
    await tapOn(tester, find.text('Disk db-prod-1 mencapai 91%'));
    expect(find.text('Buka detail'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
