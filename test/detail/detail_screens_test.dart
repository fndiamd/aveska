import 'package:aveska/widgets/metric_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

void main() {
  group('server detail', () {
    testWidgets('reachable server explains its problems', (tester) async {
      await pumpApp(tester, location: '/server/s1');
      expect(find.text('db-prod-1'), findsOneWidget);
      expect(find.text('SSH key, 203.0.113.10'), findsOneWidget);
      expect(find.text('Disk 91% terpakai'), findsOneWidget);
      expect(find.text('laravel-worker berhenti'), findsOneWidget);
      expect(find.text('Data langsung'), findsOneWidget);

      await scrollTo(tester, find.byType(MetricChart));
      expect(find.text('48%'), findsWidgets);
      await tapOn(tester, find.widgetWithText(ChoiceChip, 'RAM'));
      expect(find.text('71%'), findsWidgets);
      await tapOn(tester, find.widgetWithText(ChoiceChip, '7 hari'));
      expect(find.text('7 hari lalu'), findsNothing, reason: 'drawn on canvas');
      expect(find.byType(MetricChart), findsOneWidget);

      await scrollTo(tester, find.text('Berhenti'));
      expect(find.text('Aktif'), findsOneWidget);
      await scrollTo(tester, find.text('Trafik 1 jam'));
      await scrollTo(tester, find.text('15.234'));
      expect(find.text('Error server (5xx)'), findsOneWidget);
      await scrollTo(tester, find.text('/api/sync'));
      expect(find.text('198.51.100.7'), findsOneWidget);
      expect(find.text('4.820'), findsOneWidget);
      await scrollTo(tester, find.text('Portal data'));
      await scrollTo(tester, find.text('aveska@203.0.113.10'));
      expect(find.text('Port 22'), findsOneWidget);
      expect(find.text('IP gagal terbanyak'), findsOneWidget);
      expect(find.text('192.0.2.44'), findsOneWidget);
    });

    testWidgets('dragging the chart changes the number above it', (
      tester,
    ) async {
      await pumpApp(tester, location: '/server/s1');
      await scrollTo(tester, find.text('Tampilkan puncak'));
      await tester.drag(vertical.first, const Offset(0, 400));
      await tester.pumpAndSettle();
      final chart = find.byType(MetricChart);
      final box = tester.getRect(chart);
      final g = await tester.startGesture(box.centerLeft + const Offset(4, 0));
      await g.moveBy(const Offset(60, 0));
      await tester.pump();
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      final label = tester
          .widgetList<Text>(
            find.descendant(of: chart, matching: find.byType(Text)),
          )
          .map((t) => t.data!)
          .toList();
      final value = label[1].replaceFirst('CPU ', '');
      expect(find.text(value), findsOneWidget, reason: 'big number');
      expect(find.text(label[0]), findsNWidgets(2), reason: 'time');
      expect(tester.getRect(chart), box);
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text(value), findsNothing);
    });

    testWidgets('chart options apply to every metric that has them', (
      tester,
    ) async {
      await pumpApp(tester, location: '/server/s1');
      await tapOn(tester, find.text('Tampilkan puncak'));
      await tapOn(tester, find.text('Skala otomatis'));
      MetricChart chart() => tester.widget(find.byType(MetricChart));
      expect(chart().showPeak, isTrue);
      expect(chart().autoScale, isTrue);
      await tapOn(tester, find.widgetWithText(ChoiceChip, 'Jaringan'));
      expect(chart().showPeak, isTrue);
      expect(find.text('Skala otomatis'), findsNothing);
    });

    testWidgets('server without an access log has no traffic section', (
      tester,
    ) async {
      await pumpApp(tester, location: '/server/s2');
      await scrollTo(tester, find.text('Akses SSH'));
      expect(find.text('Trafik 1 jam'), findsNothing);
    });

    testWidgets('pending updates and the command to install them', (
      tester,
    ) async {
      await pumpApp(tester, location: '/server/s1');
      await scrollTo(tester, find.text('3 update keamanan, 12 total'));
      expect(find.text('Dicek 2 jam lalu'), findsOneWidget);
      await scrollTo(tester, find.text('Perlu reboot'));
      await tapOn(tester, find.text('3 update keamanan, 12 total'));
      expect(find.text('openssl'), findsOneWidget);
      expect(find.text('linux-image-6.8.0-51-generic'), findsOneWidget);
      expect(find.text('sudo apt update && sudo apt upgrade'), findsOneWidget);
      expect(find.text('Salin'), findsOneWidget);
    });

    testWidgets('server with nothing to update', (tester) async {
      await pumpApp(tester, location: '/server/s2');
      await scrollTo(tester, find.text('Semua paket sudah terbaru'));
      expect(find.text('Perlu reboot'), findsNothing);
    });

    testWidgets('server without package data', (tester) async {
      await pumpApp(tester, location: '/server/s3');
      await scrollTo(tester, find.textContaining('Belum ada data.'));
    });

    testWidgets('collector from before package reports', (tester) async {
      await pumpApp(tester, location: '/server/s5');
      await scrollTo(
        tester,
        find.text('Perbarui collector untuk melihat update paket.'),
      );
    });

    testWidgets('down server shows last known state', (tester) async {
      await pumpApp(tester, location: '/server/s4');
      expect(find.text('Yang terjadi'), findsOneWidget);
      expect(find.text('Server tidak merespons'), findsOneWidget);
      expect(find.text('Belum terhubung'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
      await scrollTo(
        tester,
        find.text('Grafik tersedia saat server terjangkau.'),
      );
      expect(find.textContaining('kondisi terakhir'), findsWidgets);
    });

    testWidgets('removed server', (tester) async {
      await pumpApp(tester, location: '/server/nope');
      expect(find.text('Data sudah dihapus'), findsOneWidget);
      await tapOn(tester, find.text('Ke daftar'));
      expect(find.text('3 hal perlu dicek'), findsOneWidget);
    });

    testWidgets('delete from the menu, then undo', (tester) async {
      await pumpApp(tester, location: '/server/s2');
      await tapOn(tester, find.byTooltip('Menu'));
      await tapOn(tester, find.text('Hapus dari aplikasi'));
      expect(find.text('Dihapus dari aplikasi'), findsOneWidget);
      expect(find.text('2 VPS, 2 app'), findsOneWidget);

      await tapOn(tester, find.text('Urungkan'));
      expect(find.text('3 VPS, 2 app'), findsOneWidget);
    });

    testWidgets('edit from the menu', (tester) async {
      await pumpApp(tester, location: '/server/s2');
      await tapOn(tester, find.byTooltip('Menu'));
      await tapOn(tester, find.text('Ubah'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama'),
        'web-prod-baru',
      );
      await tapOn(tester, find.text('Simpan'));
      expect(find.text('web-prod-baru'), findsOneWidget);
      expect(find.text('VPS disimpan'), findsOneWidget);
    });
  });

  group('app detail', () {
    testWidgets('stopped queue and grouped errors', (tester) async {
      await pumpApp(tester, location: '/app/a1');
      expect(find.text('Portal data'), findsOneWidget);
      expect(find.text('https://data.example.com/up'), findsOneWidget);
      expect(find.text('Queue berhenti'), findsOneWidget);
      await scrollTo(tester, find.text('Scheduler'));
      expect(find.text('Berhenti'), findsOneWidget);
      await scrollTo(tester, find.text('MaxAttemptsExceededException'));
      expect(find.text('42×'), findsOneWidget);
      await scrollTo(tester, find.text('db-prod-1'));
    });

    testWidgets('down app on a down VPS', (tester) async {
      await pumpApp(tester, location: '/app/a3');
      expect(find.text('Timeout'), findsOneWidget);
      expect(find.text('Kemungkinan VPS mati'), findsOneWidget);
      await scrollTo(tester, find.text('Error tampil saat server terjangkau.'));
    });

    testWidgets('app without a VPS', (tester) async {
      await pumpApp(tester, location: '/app/a4');
      await scrollTo(tester, find.text('Tanpa VPS'));
      expect(find.text('Hanya dicek dari luar'), findsOneWidget);
    });
  });

  for (final location in ['/server/s1', '/server/s4', '/app/a1', '/app/a3']) {
    testWidgets('$location at 360 wide and 200% text', (tester) async {
      await pumpApp(
        tester,
        location: location,
        size: narrowPhone,
        textScale: 2,
      );
      for (var i = 0; i < 12; i++) {
        await tester.drag(vertical.first, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('detail meets tap target and contrast guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester, location: '/server/s1');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
