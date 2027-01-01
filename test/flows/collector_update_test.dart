import 'package:aveska/data/collector_update.dart';
import 'package:aveska/data/providers.dart';
import 'package:aveska/features/terminal/terminal_section.dart';
import 'package:aveska/features/terminal/terminal_sessions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm2/flutter.dart' show TerminalView;

import '../helpers/harness.dart';
import '../terminal/helpers.dart';

class _Releases implements ReleaseSource {
  const _Releases(this.version);

  final String? version;

  @override
  Future<CollectorRelease?> latest() async =>
      CollectorRelease.tryParse(version);
}

void main() {
  final command = collectorUpdateCommand(CollectorRelease.tryParse('0.4.0')!);
  late TerminalPhone phone;

  setUp(() => phone = TerminalPhone());

  /// The sample servers run collector 0.1.0.
  Future<void> pump(
    WidgetTester tester, {
    String? latest = '0.4.0',
    String server = 's1',
    Size size = const Size(390, 844),
    double textScale = 1,
  }) => pumpApp(
    tester,
    location: '/server/$server',
    size: size,
    textScale: textScale,
    overrides: [
      ...phone.overrides,
      releaseSourceProvider.overrideWithValue(_Releases(latest)),
    ],
  );

  Future<void> access() async {
    await phone.addKey();
    await phone.addAccess('s1', '203.0.113.10');
  }

  testWidgets('types the command at the prompt without running it', (
    tester,
  ) async {
    await access();
    await pump(tester);
    expect(find.text('Terpasang 0.1.0'), findsOneWidget);
    await tapOn(tester, find.text('Collector 0.4.0 tersedia'));
    expect(find.text('0.1.0 menjadi 0.4.0'), findsOneWidget);
    expect(find.text(command), findsOneWidget);
    expect(phone.connector.links, isEmpty);

    await tapOn(tester, find.text('Buka di terminal'));
    expect(find.byType(TerminalView), findsOneWidget);
    final shell = phone.connector.links.single.shells.single;
    await tester.pump(prefillQuiet * 2);
    expect(shell.typed.toString(), isEmpty, reason: 'no prompt yet');

    // Login messages in parts: waits for the silence after the last one.
    shell.say('Welcome\r\n');
    await tester.pump(prefillQuiet ~/ 2);
    shell.say(r'deploy@db:~$ ');
    await tester.pump(prefillQuiet ~/ 2);
    await tester.pump(prefillQuiet ~/ 4);
    expect(shell.typed.toString(), isEmpty);
    await tester.pump(prefillQuiet);
    expect(shell.typed.toString(), command);

    // Once only, and never with Enter.
    shell.say(command);
    await tester.pump(prefillQuiet * 2);
    expect(shell.typed.toString(), command);
    expect(shell.typed.toString(), isNot(matches(RegExp(r'[\r\n]'))));
  });

  testWidgets('a reconnect before the prompt still gets it once', (
    tester,
  ) async {
    await access();
    await pump(tester);
    await tapOn(tester, find.text('Collector 0.4.0 tersedia'));
    await tapOn(tester, find.text('Buka di terminal'));
    final first = phone.connector.links.single.shells.single;
    first.say('Welcome');
    await tester.pump(prefillQuiet ~/ 2);
    first.end();
    await tester.pump(prefillQuiet * 2);
    expect(first.typed.toString(), isEmpty);

    final sessions = ProviderScope.containerOf(
      tester.element(find.byType(TerminalView)),
    ).read(terminalSessionsProvider.notifier);
    await sessions.connect(1);
    await tester.pumpAndSettle();
    final second = phone.connector.links.last.shells.single;
    second.say(r'$ ');
    await tester.pump();
    await tester.pump(prefillQuiet);
    expect(second.typed.toString(), command);
  });

  testWidgets('without terminal access the command can be copied', (
    tester,
  ) async {
    await pump(tester);
    await tapOn(tester, find.text('Collector 0.4.0 tersedia'));
    expect(find.text('Buka di terminal'), findsNothing);
    expect(find.text('Salin'), findsOneWidget);
    expect(find.textContaining('atur dulu akses terminal'), findsOneWidget);
  });

  testWidgets('explains the tab limit', (tester) async {
    await access();
    await pump(tester);
    final sessions = ProviderScope.containerOf(
      tester.element(find.byType(TerminalSection, skipOffstage: false).first),
    ).read(terminalSessionsProvider.notifier);
    for (var i = 0; i < maxTerminalTabs; i++) {
      await sessions.open(serverId: 's1', serverName: 'db-prod-1');
    }
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Collector 0.4.0 tersedia'));
    await tapOn(tester, find.text('Buka di terminal'));
    expect(find.text(tabLimitMessage), findsOneWidget);
    expect(find.byType(TerminalView), findsNothing);
  });

  testWidgets('quiet when current, unknown, or unreachable', (tester) async {
    for (final (latest, server) in [
      ('0.1.0', 's1'),
      (null, 's1'),
      ('0.4.0', 's4'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pump(tester, latest: latest, server: server);
      await scrollTo(tester, find.text('Terminal'));
      expect(find.byIcon(Icons.upgrade), findsNothing);
    }
  });

  testWidgets('sheet at 360 wide and 200% text', (tester) async {
    await access();
    await pump(tester, size: narrowPhone, textScale: 2);
    await tapOn(tester, find.text('Collector 0.4.0 tersedia'));
    expect(tester.takeException(), isNull);
  });
}
