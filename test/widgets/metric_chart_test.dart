import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:aveska/data/format.dart';
import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/models/watcher_misc.dart';
import 'package:aveska/theme/aveska_tokens.dart';
import 'package:aveska/widgets/metric_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

final history = MetricHistory.fromJson(
  jsonDecode(File('contracts/history.json').readAsStringSync()) as Json,
);
final fixture = [for (final p in history.points) ChartPoint(p.t, p.avg, p.max)];

void main() {
  final chart = find.byType(MetricChart);
  final canvas = find
      .descendant(of: chart, matching: find.byType(CustomPaint))
      .first;
  final selected = <ChartPoint?>[];

  setUp(selected.clear);

  Future<void> pump(
    WidgetTester tester, {
    List<ChartPoint>? points,
    bool autoScale = false,
    bool showPeak = false,
  }) async {
    final data = points ?? fixture;
    await tester.pumpWidget(
      themed(
        ListView(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.s5),
          children: [
            const SizedBox(height: 200),
            MetricChart(
              points: data,
              window: ChartWindow.of(
                data,
                range: const Duration(hours: 1),
                step: history.step,
                now: fixture.last.t,
              ),
              step: history.step,
              valueLabel: 'CPU',
              formatValue: formatPercentFine,
              formatTime: formatClock,
              startLabel: '1 jam lalu',
              endLabel: 'sekarang',
              semanticLabel: 'Grafik CPU',
              autoScale: autoScale,
              showPeak: showPeak,
              onSelect: selected.add,
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
  }

  /// Where a point sits. The test font is square, so the axis label "100"
  /// takes three times its font size.
  Offset at(WidgetTester tester, int index, {double textScale = 1}) {
    final box = tester.getRect(chart);
    final plot = box.width - 3 * AppText.caption * textScale - AppSpace.s2;
    final t = fixture[index].t.difference(fixture.first.t).inSeconds;
    final all = fixture.last.t.difference(fixture.first.t).inSeconds;
    return Offset(box.left + plot * t / all, box.center.dy);
  }

  List<String> haptics(WidgetTester tester) {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    return calls;
  }

  Future<void> pinchOut(WidgetTester tester) async {
    final center = tester.getCenter(chart);
    final a = await tester.startGesture(center - const Offset(30, 0));
    final b = await tester.startGesture(center + const Offset(30, 0));
    for (var i = 0; i < 5; i++) {
      await a.moveBy(const Offset(-18, 0));
      await b.moveBy(const Offset(18, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
  }

  testWidgets('drag shows time, value and peak, release hides them', (
    tester,
  ) async {
    setScreen(tester);
    final vibrations = haptics(tester);
    await pump(tester);
    final g = await tester.startGesture(at(tester, 1));
    await g.moveTo(at(tester, 3));
    await tester.pump();
    await g.moveTo(at(tester, 4));
    await tester.pump();
    expect(find.text(formatClock(fixture[4].t)), findsOneWidget);
    expect(find.text('CPU 38,4%'), findsOneWidget);
    expect(find.text('puncak 55%'), findsOneWidget);
    expect(vibrations, isNotEmpty);
    expect(vibrations.toSet(), {'HapticFeedbackType.selectionClick'});
    final count = vibrations.length;
    await g.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(vibrations, hasLength(count), reason: 'still the same point');

    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('CPU 38,4%'), findsNothing);
    expect(selected.last, isNull);
  });

  testWidgets('long press inspects without a drag', (tester) async {
    setScreen(tester);
    await pump(tester);
    final g = await tester.startGesture(at(tester, 6));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('CPU 45%'), findsOneWidget);
    await g.moveTo(at(tester, 8));
    await tester.pump();
    expect(find.text('CPU 47,9%'), findsOneWidget);
    await g.up();
    await tester.pump();
    expect(find.text('CPU 47,9%'), findsNothing);
  });

  testWidgets('vertical drag scrolls the page', (tester) async {
    setScreen(tester);
    await pump(tester);
    final before = tester.getTopLeft(chart).dy;
    await tester.drag(chart, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(chart).dy, lessThan(before - 50));
    expect(selected, isEmpty);
  });

  testWidgets('mouse hover shows the label without vibrating', (tester) async {
    setScreen(tester);
    final vibrations = haptics(tester);
    await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(at(tester, 3));
    await tester.pump();
    expect(find.text('CPU 40,1%'), findsOneWidget);
    expect(find.text('puncak 62,5%'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.text('CPU 40,1%'), findsNothing);
    expect(vibrations, isEmpty);
  });

  group('missing data', () {
    // Each run of points draws a fill and a line.
    testWidgets('complete data is one line', (tester) async {
      await pump(tester);
      expect(canvas, paintsExactlyCountTimes(#drawPath, 2));
    });

    testWidgets('a null value breaks the line', (tester) async {
      await pump(
        tester,
        points: [
          for (final (i, p) in fixture.indexed)
            i == 5 ? ChartPoint(p.t, null) : p,
        ],
      );
      expect(canvas, paintsExactlyCountTimes(#drawPath, 4));
    });

    testWidgets('one skipped bucket does not, two do', (tester) async {
      await pump(tester, points: [...fixture]..removeAt(5));
      expect(canvas, paintsExactlyCountTimes(#drawPath, 2));
      await pump(tester, points: [...fixture]..removeRange(5, 7));
      expect(canvas, paintsExactlyCountTimes(#drawPath, 4));
    });

    testWidgets('a lone reading is a dot', (tester) async {
      await pump(
        tester,
        points: [
          for (final (i, p) in fixture.indexed)
            i == 1 ? ChartPoint(p.t, null) : p,
        ],
      );
      expect(canvas, paintsExactlyCountTimes(#drawCircle, 1));
    });

    testWidgets('a gap is never inspected as zero', (tester) async {
      setScreen(tester);
      await pump(
        tester,
        points: [
          for (final (i, p) in fixture.indexed)
            i == 5 ? ChartPoint(p.t, null) : p,
        ],
      );
      final g = await tester.startGesture(at(tester, 3));
      await g.moveTo(at(tester, 5));
      await tester.pump();
      expect(selected.last!.value, isNotNull);
      await g.up();
      await tester.pumpAndSettle();
    });

    testWidgets('no points at all', (tester) async {
      await pump(tester, points: const [], autoScale: true, showPeak: true);
      await tester.drag(chart, const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('window', () {
    final now = DateTime.utc(2027, 1, 1, 12);
    const step = Duration(minutes: 5);
    const range = Duration(hours: 1);
    ChartPoint before(int minutes) =>
        ChartPoint(now.subtract(Duration(minutes: minutes)), 1);

    test('the running bucket reaches the right edge', () {
      final w = ChartWindow.of(
        [before(58), before(3)],
        range: range,
        step: step,
        now: now,
      );
      expect(w.start, before(58).t);
      expect(w.end, before(3).t);
    });

    test('missing recent and early data leaves room', () {
      final w = ChartWindow.of(
        [before(40), before(20)],
        range: range,
        step: step,
        now: now,
      );
      expect(w.start, now.subtract(range));
      expect(w.end, now);
    });
  });

  testWidgets('peaks add a line', (tester) async {
    await pump(tester, showPeak: true);
    expect(canvas, paintsExactlyCountTimes(#drawPath, 3));
  });

  testWidgets('a raised baseline has no fill', (tester) async {
    await pump(tester, autoScale: true);
    expect(canvas, paintsExactlyCountTimes(#drawPath, 1));
  });

  testWidgets('pinch zooms, drag moves the view, double tap resets', (
    tester,
  ) async {
    setScreen(tester);
    await pump(tester);
    Future<double> shownAt(int index) async {
      selected.clear();
      final g = await tester.startGesture(at(tester, index));
      await tester.pump(const Duration(seconds: 1));
      await g.up();
      await tester.pump();
      return selected.first!.value!;
    }

    expect(await shownAt(0), fixture[0].value);
    await pinchOut(tester);
    final zoomed = await shownAt(0);
    expect(zoomed, isNot(fixture[0].value));

    selected.clear();
    await tester.drag(chart, const Offset(300, 0));
    await tester.pumpAndSettle();
    await tester.drag(chart, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(selected, isEmpty, reason: 'a drag moves a zoomed view');
    expect(await shownAt(0), fixture[0].value);
    expect(await shownAt(11), isNot(fixture[11].value));

    await tester.tap(chart);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(chart);
    await tester.pumpAndSettle();
    expect(await shownAt(11), fixture[11].value);
  });

  testWidgets('a vertical pinch zooms instead of scrolling', (tester) async {
    setScreen(tester);
    await pump(tester);
    final top = tester.getTopLeft(chart).dy;
    final center = tester.getCenter(chart);
    final a = await tester.startGesture(center - const Offset(0, 20));
    final b = await tester.startGesture(center + const Offset(0, 20));
    for (var i = 0; i < 3; i++) {
      await a.moveBy(const Offset(0, -15));
      await b.moveBy(const Offset(0, 15));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(chart).dy, top);
    await tester.longPressAt(at(tester, 0));
    expect(selected.first!.value, isNot(fixture[0].value));
  });

  testWidgets('screen reader steps through the points', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    final node = tester.getSemantics(chart);
    String say(int i, String value, String peak) =>
        '${formatClock(fixture[i].t)} · CPU $value · puncak $peak';
    expect(node.label, 'Grafik CPU');
    expect(node.value, say(11, '48,2%', '64,7%'));

    final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
    owner.performAction(node.id, SemanticsAction.decrease);
    await tester.pump();
    expect(tester.getSemantics(chart).value, say(10, '49,5%', '69,4%'));
    expect(find.text('CPU 49,5%'), findsOneWidget);
    owner.performAction(node.id, SemanticsAction.increase);
    await tester.pump();
    expect(tester.getSemantics(chart).value, say(11, '48,2%', '64,7%'));
    owner.performAction(node.id, SemanticsAction.didLoseAccessibilityFocus);
    await tester.pump();
    expect(find.text('CPU 48,2%'), findsNothing);
    handle.dispose();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('label stays inside at 360 wide, text ${scale}x', (
      tester,
    ) async {
      setScreen(tester, size: narrowPhone, textScale: scale);
      await pump(tester);
      final box = tester.getRect(chart);
      final g = await tester.startGesture(at(tester, 5, textScale: scale));
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < fixture.length; i++) {
        await g.moveTo(at(tester, i, textScale: scale));
        await tester.pump();
        final label = tester.getRect(
          find.descendant(of: chart, matching: find.byType(FittedBox)),
        );
        expect(tester.getRect(chart), box, reason: 'height is unchanged');
        expect(label.left, greaterThanOrEqualTo(box.left));
        expect(label.right, lessThanOrEqualTo(box.right));
        expect(label.bottom, lessThanOrEqualTo(box.bottom));
        if (i == 0) expect(label.left, greaterThan(box.left));
        if (i == fixture.length - 1) {
          expect(
            label.right,
            lessThan(at(tester, i, textScale: scale).dx),
            reason: 'moves to the left near the right edge',
          );
        }
      }
      await g.up();
      expect(tester.takeException(), isNull);
    });
  }

  test('formatDay', () {
    expect(formatDay(DateTime(2026, 12, 30, 14, 35)), 'Rab 30 Des');
  });
}
