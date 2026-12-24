import 'package:aveska/data/repos/fake/fake_backend.dart';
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

    testWidgets('key change keeps the old key until done', (tester) async {
      await pumpApp(tester, location: '/settings');
      await tapOn(tester, find.text('SSH key HP ini'));
      expect(find.textContaining('ssh-ed25519 AAAAC3'), findsOneWidget);
      await tapOn(tester, find.text('Ganti key'));
      await tapOn(tester, find.text('Buat di HP ini'));
      await tapOn(tester, find.text('SSH key HP ini'));
      expect(find.textContaining('Key lama tetap'), findsOneWidget);
    });

    testWidgets('watcher address is validated', (tester) async {
      await pumpApp(tester, location: '/settings');
      await tapOn(tester, find.text('Watcher terpasang'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat'),
        'watcher',
      );
      await tapOn(tester, find.text('Simpan'));
      expect(
        find.text('Alamat harus diawali http:// atau https://.'),
        findsOneWidget,
      );
      await tester.enterText(find.widgetWithText(TextFormField, 'Alamat'), '');
      await tapOn(tester, find.text('Simpan'));
      expect(find.text('Pasang watcher'), findsOneWidget);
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
