import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aveska/data/models/json.dart';
import 'package:aveska/data/models/push_target.dart';
import 'package:aveska/data/push/push_service.dart';
import 'package:aveska/features/shell/push_handler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/harness.dart';

/// Push as FCM would behave, driven by the test.
class FakePushService implements PushService {
  FakePushService({this.permission = PushPermission.granted, this.opened});

  PushPermission permission;
  final PushTarget? opened;
  int registers = 0;
  int unregisters = 0;
  final _registrations = StreamController<String>.broadcast();
  final _taps = StreamController<PushTarget>.broadcast();
  final _foreground = StreamController<(String, PushTarget)>.broadcast();

  void tap(PushTarget t) => _taps.add(t);
  void arrive(String title, PushTarget t) => _foreground.add((title, t));

  @override
  bool get available => true;

  @override
  Future<PushPermission> requestPermission() async => permission;

  @override
  Future<void> register() async {
    registers++;
    _registrations.add('fid-hp-uji');
  }

  @override
  Future<void> unregister() async => unregisters++;

  @override
  Stream<String> get registrations => _registrations.stream;

  @override
  Future<PushTarget?> initialTap() async => opened;

  @override
  Stream<PushTarget> get taps => _taps.stream;

  @override
  Stream<(String, PushTarget)> get foreground => _foreground.stream;
}

/// The `data` of contracts/push.json: a critical alert on server s1.
PushTarget contractTarget() => PushTarget.fromContract(
  jsonDecode(File('contracts/push.json').readAsStringSync()) as Json,
);

void main() {
  group('PushTarget.route', () {
    test('the contract example opens its server', () {
      expect(contractTarget().route, '/server/s1');
    });

    test('apps, summaries, and odd ids', () {
      expect(
        PushTarget.fromData({
          'level': 'critical',
          'alertId': 'al3',
          'targetType': 'app',
          'targetId': 'a1',
        }).route,
        '/app/a1',
      );
      expect(PushTarget.fromData({'level': 'summary'}).route, '/alerts');
      expect(PushTarget.fromData({'level': 'test'}).route, '/alerts');
      expect(
        PushTarget.fromData({
          'alertId': 'al3',
          'targetType': 'server',
          'targetId': '../settings',
        }).route,
        '/alerts',
      );
      expect(
        PushTarget.fromData({
          'alertId': 'al3',
          'targetType': 'other',
          'targetId': 's1',
        }).route,
        '/alerts',
      );
    });
  });

  testWidgets('an APK without Firebase says so', (tester) async {
    await pumpApp(tester, location: '/settings');
    expect(find.text('Belum diatur di APK ini'), findsOneWidget);
    await tapOn(tester, find.text('Notifikasi HP'));
    expect(find.textContaining('Push belum diatur di APK ini'), findsOneWidget);
  });

  testWidgets('switching push on sends the installation id to the watcher', (
    tester,
  ) async {
    final push = FakePushService();
    final backend = await pumpApp(
      tester,
      location: '/settings',
      overrides: [pushServiceProvider.overrideWithValue(push)],
      paired: true,
    );
    // Sample settings start with push on, so the app registered at start.
    expect(push.registers, 1);
    await tapOn(tester, find.text('Notifikasi HP'));
    expect(backend.pushToken, isNull);
    expect(push.unregisters, 1);
    await tapOn(tester, find.text('Notifikasi HP'));
    expect(push.registers, 2);
    expect(backend.pushToken, 'fid-hp-uji');
  });

  testWidgets('a refused permission leaves push off', (tester) async {
    final push = FakePushService(permission: PushPermission.denied);
    final backend = await pumpApp(
      tester,
      location: '/settings',
      overrides: [pushServiceProvider.overrideWithValue(push)],
    );
    await tapOn(tester, find.text('Notifikasi HP')); // off
    await tapOn(tester, find.text('Notifikasi HP')); // try on
    expect(find.textContaining('Izin notifikasi ditolak'), findsOneWidget);
    expect(backend.pushToken, isNull);
  });

  testWidgets('push needs a watcher', (tester) async {
    await pumpApp(
      tester,
      location: '/settings',
      paired: false,
      overrides: [pushServiceProvider.overrideWithValue(FakePushService())],
    );
    expect(find.text('Dikirim watcher; pasang watcher dulu'), findsNWidgets(2));
  });

  testWidgets('a notification that opened the app shows its server', (
    tester,
  ) async {
    await pumpApp(
      tester,
      overrides: [
        pushServiceProvider.overrideWithValue(
          FakePushService(opened: contractTarget()),
        ),
      ],
    );
    await scrollTo(tester, find.text('Akses SSH'));
    expect(find.text('Akses SSH'), findsOneWidget);
  });

  testWidgets('a tap while in the background opens the app detail', (
    tester,
  ) async {
    final push = FakePushService();
    await pumpApp(
      tester,
      overrides: [pushServiceProvider.overrideWithValue(push)],
    );
    push.tap(
      PushTarget.fromData({
        'level': 'critical',
        'alertId': 'al2',
        'targetType': 'app',
        'targetId': 'a1',
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Riwayat uptime'), findsOneWidget);
  });

  testWidgets('a push on screen shows a snackbar that opens it', (
    tester,
  ) async {
    final push = FakePushService();
    await pumpApp(
      tester,
      overrides: [pushServiceProvider.overrideWithValue(push)],
    );
    push.arrive(
      '[KRITIS] VPS db-prod-1 tidak mengirim kabar',
      contractTarget(),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('[KRITIS] VPS db-prod-1 tidak mengirim kabar'),
      findsOneWidget,
    );
    await tester.tap(find.text('Buka'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Akses SSH'));
    expect(find.text('Akses SSH'), findsOneWidget);
  });
}
