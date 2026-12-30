import 'package:aveska/data/clock.dart';
import 'package:aveska/data/providers.dart';
import 'package:aveska/data/repos/fake/fake_backend.dart';
import 'package:aveska/data/ssh/key_store.dart';
import 'package:aveska/features/settings/biometric_lock.dart';
import 'package:aveska/features/settings/device_settings.dart';
import 'package:aveska/widgets/app_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

/// Answers unlock requests from [results], one per request.
class FakeAuthenticator implements Authenticator {
  FakeAuthenticator(this.results);

  final List<AuthResult> results;
  final reasons = <String>[];

  @override
  Future<AuthResult> authenticate(String reason) async {
    reasons.add(reason);
    return results.isEmpty ? AuthResult.failed : results.removeAt(0);
  }
}

class MovingClock extends Clock {
  MovingClock(this.value);

  DateTime value;

  @override
  DateTime now() => value;
}

Future<void> _steps(WidgetTester tester, List<AppLifecycleState> states) async {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}

Future<void> _away(WidgetTester tester) => _steps(tester, const [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
]);

Future<void> _back(WidgetTester tester) => _steps(tester, const [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
]);

void main() {
  group('biometric lock', () {
    testWidgets('covers the app at launch until unlocked', (tester) async {
      final auth = FakeAuthenticator([AuthResult.failed, AuthResult.ok]);
      await pumpApp(
        tester,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          initialDeviceSettingsProvider.overrideWithValue(
            const DeviceSettings(biometric: true),
          ),
        ],
      );
      // Asked right away; the first try failed.
      expect(auth.reasons, hasLength(1));
      expect(find.text('Aveska terkunci'), findsOneWidget);
      expect(find.text('Belum terbuka. Coba lagi.'), findsOneWidget);
      // Nothing behind the cover can be tapped or read out.
      expect(find.text('db-prod-1').hitTestable(), findsNothing);

      await tapOn(tester, find.text('Buka'));
      expect(find.text('Aveska terkunci'), findsNothing);
      expect(find.text('db-prod-1'), findsOneWidget);
    });

    testWidgets('locks again only after a longer time away', (tester) async {
      final clock = MovingClock(FakeBackend.recordedAt);
      final auth = FakeAuthenticator([AuthResult.ok, AuthResult.ok]);
      await pumpApp(
        tester,
        clock: clock,
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          initialDeviceSettingsProvider.overrideWithValue(
            const DeviceSettings(biometric: true),
          ),
        ],
      );
      expect(find.text('Aveska terkunci'), findsNothing);

      // Sharing a command: a few seconds away.
      await _away(tester);
      clock.value = clock.value.add(const Duration(seconds: 5));
      await _back(tester);
      expect(find.text('Aveska terkunci'), findsNothing);
      expect(auth.reasons, hasLength(1));

      await _away(tester);
      clock.value = clock.value.add(const Duration(minutes: 2));
      await _back(tester);
      expect(auth.reasons, hasLength(2));
      expect(find.text('Aveska terkunci'), findsNothing);
    });

    testWidgets('a phone without screen lock turns the lock off', (
      tester,
    ) async {
      final auth = FakeAuthenticator([AuthResult.unavailable]);
      await pumpApp(
        tester,
        location: '/settings',
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          initialDeviceSettingsProvider.overrideWithValue(
            const DeviceSettings(biometric: true),
          ),
        ],
      );
      expect(find.text('Aveska terkunci'), findsNothing);
      final toggle = find.widgetWithText(SwitchListTile, 'Kunci biometrik');
      await scrollTo(tester, toggle);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    });

    testWidgets('turning it on needs one successful unlock', (tester) async {
      final auth = FakeAuthenticator([AuthResult.failed, AuthResult.ok]);
      await pumpApp(
        tester,
        location: '/settings',
        overrides: [
          authenticatorProvider.overrideWithValue(auth),
          initialDeviceSettingsProvider.overrideWithValue(
            const DeviceSettings(),
          ),
        ],
      );
      final toggle = find.widgetWithText(SwitchListTile, 'Kunci biometrik');
      await scrollTo(tester, toggle);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tapOn(tester, toggle);
      expect(find.text('Kunci belum aktif. Coba lagi.'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

      await tapOn(tester, toggle);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(auth.reasons, hasLength(2));
    });
  });

  group('first key', () {
    testWidgets('an empty phone starts by making a key', (tester) async {
      final keys = MemoryKeyStore();
      await pumpApp(
        tester,
        scenario: FakeScenario.empty,
        overrides: [keyStoreProvider.overrideWithValue(keys)],
      );
      expect(find.text('Buat SSH key dulu'), findsOneWidget);
      await tapOn(tester, find.text('Buat key'));
      expect(find.text('HP ini belum punya SSH key'), findsOneWidget);
      await tapOn(tester, find.text('Buat di HP ini'));

      final key = (await tester.runAsync(keys.current))!;
      expect(key.origin, KeyOrigin.app);
      expect(find.text('Key dibuat'), findsOneWidget);
      expect(find.text('Public key HP ini'), findsOneWidget);
      expect(find.text(key.publicKey), findsOneWidget);
      expect(find.text('Dibuat di HP ini, tidak ikut backup'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Workspace masih kosong'), findsOneWidget);
    });

    testWidgets('the add VPS wizard can make the key on step 4', (
      tester,
    ) async {
      final keys = MemoryKeyStore();
      await pumpApp(
        tester,
        overrides: [keyStoreProvider.overrideWithValue(keys)],
      );
      await tapOn(tester, find.byTooltip('Tambah VPS atau app'));
      await tapOn(tester, find.widgetWithText(ChoiceTile, 'VPS'));
      await tapOn(tester, find.text('Lanjut'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nama'),
        'web-prod-2',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'IP atau domain'),
        '203.0.113.30',
      );
      await tapOn(tester, find.text('Lanjut'));
      await tapOn(tester, find.text('Lanjut'));

      expect(find.text('HP ini belum punya SSH key'), findsOneWidget);
      final test = find.widgetWithText(FilledButton, 'Tes koneksi');
      expect(tester.widget<FilledButton>(test).onPressed, isNull);

      await tapOn(tester, find.text('Buat key di HP ini'));
      final key = (await tester.runAsync(keys.current))!;
      expect(find.text('Pasang collector'), findsOneWidget);
      expect(
        find.textContaining('aveska install --key "${key.publicKey}"'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(test).onPressed, isNotNull);
    });
  });
}
