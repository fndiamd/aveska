import 'package:aveska/data/models/health.dart';
import 'package:aveska/features/monitor/resource_item.dart';
import 'package:aveska/theme/aveska_tokens.dart';
import 'package:aveska/widgets/resource_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

ResourceItem _item({
  String name = 'db-prod-1',
  Health health = Health.ok,
  String subtitle = 'SSH key',
  List<SystemNote> notes = const [],
}) => ResourceItem(
  notes: notes,
  kind: ResourceKind.server,
  id: 's1',
  workspaceId: 'w1',
  name: name,
  subtitle: subtitle,
  health: health,
  metrics: const [
    MetricValue(label: 'CPU', text: '48%', fraction: .48),
    MetricValue(label: 'RAM', text: '71%', fraction: .71),
    MetricValue(label: 'Disk', text: '91%', fraction: .91, health: Health.warn),
  ],
);

Future<void> _pump(
  WidgetTester tester,
  ResourceItem item, {
  Size size = phone,
  double textScale = 1,
  VoidCallback? onTap,
}) async {
  setScreen(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    themed(
      ListView(
        padding: const EdgeInsets.all(AppSpace.s5),
        children: [ResourceCard(item: item, onTap: onTap)],
      ),
    ),
  );
}

void main() {
  testWidgets('normal card shows status as icon and text', (tester) async {
    await _pump(tester, _item());
    expect(find.text('db-prod-1'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('48%'), findsOneWidget);
    expect(find.text('Disk'), findsOneWidget);
  });

  testWidgets('system notes are icon and text and keep the status', (
    tester,
  ) async {
    await _pump(tester, _item(notes: SystemNote.values));
    expect(find.text('Update keamanan'), findsOneWidget);
    expect(find.text('Perlu reboot'), findsOneWidget);
    expect(find.byIcon(Icons.restart_alt), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('system notes fit at 360 wide and 200% text', (tester) async {
    await _pump(
      tester,
      _item(notes: SystemNote.values),
      size: narrowPhone,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('needs-checking card colours the reason', (tester) async {
    await _pump(tester, _item(health: Health.warn, subtitle: 'Disk 91%'));
    expect(find.text('Dicek'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    final reason = tester.widget<Text>(find.text('Disk 91%'));
    expect(reason.style?.color, AppColors.light.warn);
  });

  testWidgets('down card', (tester) async {
    await _pump(
      tester,
      _item(health: Health.down, subtitle: 'Kontak terakhir 10.21'),
    );
    expect(find.text('Mati'), findsOneWidget);
    expect(find.byIcon(Icons.highlight_off_rounded), findsOneWidget);
    final reason = tester.widget<Text>(find.text('Kontak terakhir 10.21'));
    expect(reason.style?.color, AppColors.light.down);
  });

  testWidgets('very long name is cut without overflow', (tester) async {
    await _pump(
      tester,
      _item(name: 'server-produksi-dengan-nama-yang-sangat-panjang-sekali-1'),
      size: narrowPhone,
    );
    expect(tester.takeException(), isNull);
    final name = tester.widget<Text>(find.textContaining('server-produksi'));
    expect(name.overflow, TextOverflow.ellipsis);
  });

  testWidgets('card spans the width minus 24 edges', (tester) async {
    await _pump(tester, _item(), size: narrowPhone);
    expect(
      tester.getSize(find.byType(ResourceCard)).width,
      narrowPhone.width - 2 * AppSpace.s5,
    );
  });

  testWidgets('200% text at 360 wide stacks metrics', (tester) async {
    await _pump(
      tester,
      _item(name: 'server-produksi-dengan-nama-panjang', health: Health.warn),
      size: narrowPhone,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final cpu = tester.getTopLeft(find.text('CPU'));
    final ram = tester.getTopLeft(find.text('RAM'));
    expect(ram.dy, greaterThan(cpu.dy), reason: 'metrics are stacked');
  });

  testWidgets('tap target and semantics', (tester) async {
    var taps = 0;
    final handle = tester.ensureSemantics();
    await _pump(tester, _item(), onTap: () => taps++);
    await tester.tap(find.byType(ResourceCard));
    expect(taps, 1);
    expect(
      tester.getSemantics(find.byType(ResourceCard)),
      matchesSemantics(
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        label: 'VPS\ndb-prod-1\nSSH key\nNormal\nCPU\n48%\nRAM\n71%\nDisk\n91%',
      ),
    );
    expect(
      tester.getSize(find.byType(ResourceCard)).height,
      greaterThanOrEqualTo(AppSize.touch),
    );
    handle.dispose();
  });
}
