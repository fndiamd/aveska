@Tags(['golden'])
library;

import 'dart:io';

import 'package:aveska/data/collector_update.dart';
import 'package:aveska/data/providers.dart';
import 'package:aveska/data/repos/fake/fake_backend.dart';
import 'package:aveska/main.dart';
import 'package:aveska/widgets/app_sheet.dart';
import 'package:aveska/widgets/metric_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';
import '../ssh/fake_connector.dart' show keyB;
import '../terminal/helpers.dart';

/// Golden images are rendered on Windows, where they are reviewed and
/// updated (`flutter test --update-goldens --tags golden`). Font
/// rasterisation differs on Linux CI, so they are skipped there.
final _skip = Platform.isWindows ? null : 'golden dibuat di Windows';

class _Release implements ReleaseSource {
  const _Release();

  @override
  Future<CollectorRelease?> latest() async =>
      CollectorRelease.tryParse('0.4.0');
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> assets) async {
    final loader = FontLoader(family);
    for (final a in assets) {
      loader.addFont(rootBundle.load(a));
    }
    await loader.load();
  }

  await load('Figtree', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/Figtree-$w.ttf',
  ]);
  await load('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);

  // Stand-in for the phone's system "monospace" font, which tests lack.
  // Test-only file, SIL OFL 1.1 (test/fonts/JetBrainsMono-OFL.txt).
  final mono = FontLoader('monospace')
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('test/fonts/JetBrainsMono-Regular.ttf').readAsBytesSync(),
        ),
      ),
    );
  await mono.load();
}

Future<void> _shot(WidgetTester tester, String name) =>
    expectLater(find.byType(AveskaApp), matchesGoldenFile('images/$name.png'));

Future<void> _pickWorkspace(WidgetTester tester, String name) async {
  await tester.tap(find.text('Kerjaan utama'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  for (final b in Brightness.values) {
    final mode = b.name;
    group(mode, () {
      testWidgets('monitor', skip: _skip != null, (tester) async {
        await pumpApp(tester, brightness: b, pixelRatio: 2);
        await _shot(tester, 'monitor_$mode');
      });

      testWidgets('monitor with a down VPS', skip: _skip != null, (
        tester,
      ) async {
        await pumpApp(tester, brightness: b, pixelRatio: 2);
        await _pickWorkspace(tester, 'Client A');
        await _shot(tester, 'monitor_down_$mode');
      });

      testWidgets('workspace sheet', skip: _skip != null, (tester) async {
        await pumpApp(tester, brightness: b, pixelRatio: 2);
        await tester.tap(find.text('Kerjaan utama'));
        await tester.pumpAndSettle();
        await _shot(tester, 'workspace_sheet_$mode');
      });
    });
  }

  testWidgets('loading', skip: _skip != null, (tester) async {
    await pumpApp(tester, settle: false, pixelRatio: 2);
    await _shot(tester, 'monitor_loading');
  });

  testWidgets('empty', skip: _skip != null, (tester) async {
    await pumpApp(tester, scenario: FakeScenario.empty, pixelRatio: 2);
    await _shot(tester, 'monitor_empty');
  });

  testWidgets('offline without data', skip: _skip != null, (tester) async {
    await pumpApp(tester, scenario: FakeScenario.offline, pixelRatio: 2);
    await _shot(tester, 'monitor_error');
  });

  testWidgets('offline with last data', skip: _skip != null, (tester) async {
    final backend = await pumpApp(tester, pixelRatio: 2);
    backend.scenario = FakeScenario.offline;
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'monitor_offline');
  });

  testWidgets('360 wide, 200% text', skip: _skip != null, (tester) async {
    await pumpApp(tester, size: narrowPhone, textScale: 2, pixelRatio: 2);
    await _shot(tester, 'monitor_360_text200');
  });

  testWidgets('360 wide, 200% text, card', skip: _skip != null, (tester) async {
    await pumpApp(tester, size: narrowPhone, textScale: 2, pixelRatio: 2);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -560));
    await tester.pumpAndSettle();
    await _shot(tester, 'monitor_360_text200_card');
  });

  for (final b in Brightness.values) {
    final mode = b.name;
    group('$mode screens', () {
      for (final (name, location) in [
        ('server_detail', '/server/s1'),
        ('server_down', '/server/s4'),
        ('app_detail', '/app/a1'),
        ('app_down', '/app/a3'),
        ('alerts', '/alerts'),
        ('settings', '/settings'),
      ]) {
        testWidgets(name, skip: _skip != null, (tester) async {
          await pumpApp(
            tester,
            location: location,
            brightness: b,
            pixelRatio: 2,
          );
          await _shot(tester, '${name}_$mode');
        });
      }
    });
  }

  testWidgets('server detail, usage', skip: _skip != null, (tester) async {
    await pumpApp(tester, location: '/server/s1', pixelRatio: 2);
    await tester.drag(vertical.first, const Offset(0, -620));
    await tester.pumpAndSettle();
    await _shot(tester, 'server_detail_usage');
  });

  group('chart', () {
    /// Leaves room above for the number that follows the chart.
    Future<void> showChart(WidgetTester tester, double above) async {
      await scrollTo(tester, find.byType(MetricChart));
      await tester.ensureVisible(find.byType(MetricChart));
      await tester.pumpAndSettle();
      await tester.drag(vertical.first, Offset(0, above));
      await tester.pumpAndSettle();
    }

    Future<TestGesture> inspect(WidgetTester tester) async {
      final box = tester.getRect(find.byType(MetricChart));
      final g = await tester.startGesture(box.center);
      await tester.pump(const Duration(seconds: 1));
      return g;
    }

    for (final b in Brightness.values) {
      testWidgets(b.name, skip: _skip != null, (tester) async {
        await pumpApp(
          tester,
          location: '/server/s1',
          brightness: b,
          pixelRatio: 2,
        );
        await tapOn(tester, find.text('Tampilkan puncak'));
        await showChart(tester, 260);
        await _shot(tester, 'chart_idle_${b.name}');

        final g = await inspect(tester);
        await _shot(tester, 'chart_drag_${b.name}');
        await g.up();
        await tester.pump();

        final center = tester.getCenter(find.byType(MetricChart));
        final left = await tester.startGesture(center - const Offset(30, 0));
        final right = await tester.startGesture(center + const Offset(30, 0));
        await left.moveBy(const Offset(-50, 0));
        await right.moveBy(const Offset(50, 0));
        await left.up();
        await right.up();
        await tester.pumpAndSettle();
        await _shot(tester, 'chart_zoom_${b.name}');
      });
    }

    testWidgets('360 wide, 200% text', skip: _skip != null, (tester) async {
      await pumpApp(
        tester,
        location: '/server/s1',
        size: narrowPhone,
        textScale: 2,
        pixelRatio: 2,
      );
      await showChart(tester, 190);
      final g = await inspect(tester);
      await _shot(tester, 'chart_360_text200');
      await g.up();
      await tester.pump();
    });
  });

  testWidgets('server detail, traffic', skip: _skip != null, (tester) async {
    await pumpApp(tester, location: '/server/s1', pixelRatio: 2);
    await tester.drag(vertical.first, const Offset(0, -1480));
    await tester.pumpAndSettle();
    await _shot(tester, 'server_detail_traffic');
  });

  testWidgets('collector update', skip: _skip != null, (tester) async {
    final phone = TerminalPhone();
    await phone.addKey();
    await phone.addAccess('s1', '203.0.113.10');
    await pumpApp(
      tester,
      location: '/server/s1',
      pixelRatio: 2,
      overrides: [
        ...phone.overrides,
        releaseSourceProvider.overrideWithValue(const _Release()),
      ],
    );
    await tapOn(tester, find.text('Collector 0.4.0 tersedia'));
    await _shot(tester, 'collector_update');
  });

  testWidgets('updates sheet', skip: _skip != null, (tester) async {
    await pumpApp(tester, location: '/server/s1', pixelRatio: 2);
    await tester.drag(vertical.first, const Offset(0, -1250));
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('3 update keamanan, 12 total'));
    await _shot(tester, 'updates_sheet');
  });

  testWidgets('alert sheet', skip: _skip != null, (tester) async {
    await pumpApp(tester, location: '/alerts', pixelRatio: 2);
    await tapOn(tester, find.text('Disk db-prod-1 mencapai 91%'));
    await _shot(tester, 'alert_sheet');
  });

  group('add VPS', () {
    Future<void> open(WidgetTester tester) async {
      await pumpApp(tester, pixelRatio: 2);
      await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
      await _shot(tester, 'add_sheet');
      await tapOn(tester, find.widgetWithText(ChoiceTile, 'VPS'));
    }

    testWidgets('steps', skip: _skip != null, (tester) async {
      await open(tester);
      await _shot(tester, 'add_vps_1');
      await tapOn(tester, find.text('Lanjut'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama'),
        'web-prod-2',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'IP atau domain'),
        '203.0.113.30',
      );
      await tester.pumpAndSettle();
      await _shot(tester, 'add_vps_2');
      await tapOn(tester, find.text('Lanjut'));
      await _shot(tester, 'add_vps_3');
      await tapOn(tester, find.text('Lanjut'));
      await _shot(tester, 'add_vps_4');
      await tapOn(tester, find.text('Tes koneksi'));
      await _shot(tester, 'add_vps_5');
    });
  });

  testWidgets('add app', skip: _skip != null, (tester) async {
    await pumpApp(tester, pixelRatio: 2);
    await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
    await tapOn(tester, find.widgetWithText(ChoiceTile, 'App atau website'));
    await _shot(tester, 'add_app');
  });

  for (final (name, label) in [
    ('limits_sheet', 'Batas resource'),
    ('quiet_sheet', 'Jam tenang'),
    ('key_sheet', 'SSH key HP ini'),
  ]) {
    testWidgets(name, skip: _skip != null, (tester) async {
      await pumpApp(tester, location: '/settings', pixelRatio: 2);
      await tapOn(tester, find.text(label));
      if (name == 'quiet_sheet') {
        await tapOn(tester, find.text('Aktifkan jam tenang'));
      }
      await _shot(tester, name);
    });
  }

  group('terminal', () {
    Future<TerminalPhone> phoneWithAccess() async {
      final phone = TerminalPhone();
      await phone.addKey();
      await phone.addAccess('s1', '203.0.113.10');
      await phone.addAccess('s2', '203.0.113.11');
      return phone;
    }

    for (final b in Brightness.values) {
      testWidgets('tabs ${b.name}', skip: _skip != null, (tester) async {
        final phone = await phoneWithAccess();
        await pumpApp(
          tester,
          location: '/server/s1',
          brightness: b,
          pixelRatio: 2,
          overrides: phone.overrides,
        );
        await tapOn(tester, find.text('Buka terminal'));
        await tester.tap(find.byTooltip('Tab baru'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'web-prod-1'));
        await tester.pumpAndSettle();
        phone.connector.links.last.shells.single.say(
          'deploy@web-prod-1:~\$ ls\r\n'
          '\x1b[34mlogs\x1b[0m  \x1b[32mdeploy.sh\x1b[0m  '
          '\x1b[31mcore\x1b[0m  \x1b[33mpipe\x1b[0m\r\n'
          '\x1b[35mfoto.png\x1b[0m  \x1b[36mlink\x1b[0m  '
          '\x1b[7mterbalik\x1b[0m  \x1b[90mredup\x1b[0m\r\n'
          'deploy@web-prod-1:~\$ ',
        );
        await tester.pumpAndSettle();
        await _shot(tester, 'terminal_${b.name}');
      });
    }

    testWidgets('changed host key', skip: _skip != null, (tester) async {
      final phone = await phoneWithAccess();
      phone.connector.servers['203.0.113.10']!.hostKey = keyB;
      await pumpApp(
        tester,
        location: '/server/s1',
        pixelRatio: 2,
        overrides: phone.overrides,
      );
      await tapOn(tester, find.text('Buka terminal'));
      await _shot(tester, 'terminal_host_key');
    });

    testWidgets('access form', skip: _skip != null, (tester) async {
      final phone = await phoneWithAccess();
      await phone.store.deleteAccess('s1');
      await pumpApp(
        tester,
        location: '/server/s1',
        pixelRatio: 2,
        overrides: phone.overrides,
      );
      await tapOn(tester, find.text('Atur akses terminal'));
      await _shot(tester, 'terminal_access');
    });

    testWidgets('server detail and session bar', skip: _skip != null, (
      tester,
    ) async {
      final phone = await phoneWithAccess();
      await pumpApp(
        tester,
        location: '/server/s1',
        pixelRatio: 2,
        overrides: phone.overrides,
      );
      await tapOn(tester, find.text('Buka terminal'));
      await tester.tap(find.byTooltip('Kembali, tab tetap terbuka'));
      await tester.pumpAndSettle();
      await _shot(tester, 'terminal_section');
    });

    testWidgets('keys', skip: _skip != null, (tester) async {
      final phone = await phoneWithAccess();
      await pumpApp(
        tester,
        location: '/terminal/keys',
        pixelRatio: 2,
        overrides: phone.overrides,
      );
      await _shot(tester, 'terminal_keys');
    });
  });

  testWidgets('server detail, 360 wide, 200% text', skip: _skip != null, (
    tester,
  ) async {
    await pumpApp(
      tester,
      location: '/server/s1',
      size: narrowPhone,
      textScale: 2,
      pixelRatio: 2,
    );
    await _shot(tester, 'server_detail_360_text200');
  });
}
