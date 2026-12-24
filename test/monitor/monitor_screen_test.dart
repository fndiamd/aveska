import 'package:aveska/data/repos/fake/fake_backend.dart';
import 'package:aveska/features/monitor/monitor_controller.dart';
import 'package:aveska/widgets/category_tabs.dart';
import 'package:aveska/widgets/resource_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

Iterable<String> _cardNames(WidgetTester tester) => tester
    .widgetList<ResourceCard>(find.byType(ResourceCard, skipOffstage: false))
    .map((c) => c.item.name);

Finder _tab(String label) => find.descendant(
  of: find.byType(CategoryTabs<MonitorTab>),
  matching: find.text(label),
);

final _vertical = find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

void main() {
  testWidgets('shows problems first, then the rest', (tester) async {
    await pumpApp(tester);
    expect(find.text('Kerjaan utama'), findsOneWidget);
    expect(find.text('3 VPS, 2 app'), findsOneWidget);
    expect(find.text('3 hal perlu dicek'), findsOneWidget);
    expect(find.textContaining('Data contoh'), findsOneWidget);
    expect(_cardNames(tester).take(3), [
      'db-prod-1',
      'Portal data',
      'API rekomendasi',
    ]);
    expect(find.text('Queue berhenti'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Berjalan normal'),
      200,
      scrollable: _vertical,
    );
    expect(find.text('Berjalan normal'), findsOneWidget);
  });

  testWidgets('loading shows placeholders', (tester) async {
    await pumpApp(tester, settle: false);
    expect(find.byType(ResourceCardSkeleton), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.byType(ResourceCardSkeleton), findsNothing);
  });

  testWidgets('category tabs filter the list', (tester) async {
    await pumpApp(tester);
    await tester.tap(_tab('App'));
    await tester.pumpAndSettle();
    expect(_cardNames(tester), ['Portal data', 'API rekomendasi']);

    await tester.tap(_tab('VPS'));
    await tester.pumpAndSettle();
    expect(_cardNames(tester), ['db-prod-1', 'web-prod-1', 'queue-1']);

    await tester.tap(_tab('Dicek'));
    await tester.pumpAndSettle();
    expect(_cardNames(tester), ['db-prod-1', 'Portal data', 'API rekomendasi']);
  });

  testWidgets('switching workspace shows a down VPS', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Kerjaan utama'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Client A'));
    await tester.pumpAndSettle();
    expect(find.text('2 hal perlu dicek'), findsOneWidget);
    expect(_cardNames(tester).take(2), ['toko-client', 'Toko online']);
    expect(find.textContaining('Kontak terakhir'), findsOneWidget);
    expect(find.text('Mati'), findsNWidgets(2));
  });

  testWidgets('all-normal workspace', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Kerjaan utama'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pribadi'));
    await tester.pumpAndSettle();
    expect(find.text('Semua berjalan normal'), findsOneWidget);
    expect(find.text('Berjalan normal'), findsNothing);
  });

  testWidgets('empty workspace offers to add', (tester) async {
    await pumpApp(tester, scenario: FakeScenario.empty);
    expect(find.text('Workspace masih kosong'), findsOneWidget);
    await tester.tap(find.text('Tambah sekarang'));
    await tester.pumpAndSettle();
    expect(find.text('Apa yang mau dipantau?'), findsOneWidget);
  });

  testWidgets('offline without data shows an error with retry', (tester) async {
    final backend = await pumpApp(tester, scenario: FakeScenario.offline);
    expect(find.text('Tidak ada koneksi'), findsOneWidget);

    backend.scenario = FakeScenario.normal;
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();
    expect(find.text('3 hal perlu dicek'), findsOneWidget);
  });

  testWidgets('offline after loading keeps the last data', (tester) async {
    final backend = await pumpApp(tester);
    backend.scenario = FakeScenario.offline;
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Offline. Menampilkan data pukul'),
      findsOneWidget,
    );
    expect(find.text('3 hal perlu dicek'), findsOneWidget);
  });

  testWidgets('tapping a card opens its detail screen', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('db-prod-1'));
    await tester.pumpAndSettle();
    expect(find.text('Ringkasan'), findsOneWidget);
    expect(find.text('Data langsung'), findsOneWidget);
  });

  testWidgets('bottom navigation switches tabs', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Setelan'));
    await tester.pumpAndSettle();
    expect(find.text('Batas resource'), findsOneWidget);
    await tester.tap(find.text('Alert').last);
    await tester.pumpAndSettle();
    expect(find.text('Disk db-prod-1 mencapai 91%'), findsOneWidget);
    await tester.tap(find.text('Pantau'));
    await tester.pumpAndSettle();
    expect(find.text('3 hal perlu dicek'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets(
      '360 wide, 200% text, ${dark ? 'dark' : 'light'}: no overflow',
      (tester) async {
        await pumpApp(
          tester,
          size: narrowPhone,
          textScale: 2,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Portal data'),
          300,
          scrollable: _vertical,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('meets tap target and contrast guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
