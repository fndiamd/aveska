import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/clock.dart';
import 'package:aveska/data/providers.dart';
import 'package:aveska/data/repos/fake/fake_backend.dart';
import 'package:aveska/main.dart';
import 'package:aveska/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Phone sizes in logical pixels.
const phone = Size(390, 844);
const narrowPhone = Size(360, 640);

void setScreen(
  WidgetTester tester, {
  Size size = phone,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  double pixelRatio = 1,
}) {
  tester.view.devicePixelRatio = pixelRatio;
  tester.view.physicalSize = size * pixelRatio;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

/// Reads assets straight from disk with already-completed futures, so
/// sample data loads inside the test's fake clock.
class DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    final file = File(key);
    if (!file.existsSync()) throw FlutterError('Unable to load asset: $key');
    return SynchronousFuture(ByteData.sublistView(file.readAsBytesSync()));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      utf8.decode((await load(key)).buffer.asUint8List());
}

/// Starts the whole app on sample data with a fixed clock.
Future<FakeBackend> pumpApp(
  WidgetTester tester, {
  FakeScenario scenario = FakeScenario.normal,
  Size size = phone,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool settle = true,
  double pixelRatio = 1,
  String location = '/monitor',
  List<Override> overrides = const [],
  Clock? clock,
  bool paired = true,
}) async {
  setScreen(
    tester,
    size: size,
    textScale: textScale,
    brightness: brightness,
    pixelRatio: pixelRatio,
  );
  final backend = FakeBackend(
    bundle: DiskBundle(),
    scenario: scenario,
    latency: Duration.zero,
    paired: paired,
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        fakeBackendProvider.overrideWithValue(backend),
        clockProvider.overrideWithValue(
          clock ?? FixedClock(FakeBackend.recordedAt),
        ),
        ...overrides,
      ],
      child: AveskaApp(initialLocation: location),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return backend;
}

/// Wraps a single widget in the app theme.
Widget themed(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: appTheme(brightness),
      home: Scaffold(body: child),
    );

/// The main vertical scroll view of the current screen.
final vertical = find.byWidgetPredicate(
  (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
);

/// Scrolls the screen until [finder] is visible.
Future<void> scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(finder, 200, scrollable: vertical.first);

/// Scrolls [finder] into view (building it first if needed), taps it and waits for animations.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  // Lazy lists build only what is near the screen.
  if (finder.evaluate().isEmpty) await scrollTo(tester, finder);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Lets a snackbar time out so it no longer covers the screen.
Future<void> waitForSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
}
