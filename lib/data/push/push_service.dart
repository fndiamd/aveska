import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../models/push_target.dart';

/// Firebase values baked in at build time with
/// `--dart-define-from-file=firebase.local.json` (tool/firebase_env.dart).
/// Null when the APK was built without them: push is then unavailable.
FirebaseOptions? firebaseOptions() {
  const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  const appId = String.fromEnvironment('FIREBASE_APP_ID');
  const senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  if ([apiKey, appId, senderId, projectId].any((v) => v.isEmpty)) return null;
  return const FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: senderId,
    projectId: projectId,
  );
}

enum PushPermission { granted, denied }

/// Push on this phone. Screens and the controller only know this.
abstract interface class PushService {
  /// False when the APK has no Firebase values.
  bool get available;

  /// Asks Android for the notification permission (Android 13+).
  Future<PushPermission> requestPermission();

  /// Registers with FCM. The installation id arrives on [registrations].
  Future<void> register();

  /// Stops FCM delivery to this phone.
  Future<void> unregister();

  /// Firebase Installation IDs to send to the watcher.
  Stream<String> get registrations;

  /// The notification that opened the app from closed, once.
  Future<PushTarget?> initialTap();

  /// Notifications tapped while the app ran in the background.
  Stream<PushTarget> get taps;

  /// Messages that arrived while the app was on screen; Android shows no
  /// notification for those.
  Stream<(String title, PushTarget target)> get foreground;
}

/// [PushService] for an APK without Firebase.
class NoPushService implements PushService {
  const NoPushService();

  @override
  bool get available => false;

  @override
  Future<PushPermission> requestPermission() async => PushPermission.denied;

  @override
  Future<void> register() async {}

  @override
  Future<void> unregister() async {}

  @override
  Stream<String> get registrations => const Stream.empty();

  @override
  Future<PushTarget?> initialTap() async => null;

  @override
  Stream<PushTarget> get taps => const Stream.empty();

  @override
  Stream<(String, PushTarget)> get foreground => const Stream.empty();
}

/// [PushService] on firebase_messaging, with registration by installation
/// id (AndroidManifest.xml turns it on).
class FirebasePushService implements PushService {
  FirebasePushService._(this._messaging);

  /// Starts Firebase with [options]; null when that fails, so the app keeps
  /// running without push.
  static Future<PushService> start(FirebaseOptions? options) async {
    if (options == null) return const NoPushService();
    try {
      await Firebase.initializeApp(options: options);
      return FirebasePushService._(FirebaseMessaging.instance);
    } catch (_) {
      return const NoPushService();
    }
  }

  final FirebaseMessaging _messaging;

  @override
  bool get available => true;

  @override
  Future<PushPermission> requestPermission() async {
    final s = await _messaging.requestPermission();
    return switch (s.authorizationStatus) {
      AuthorizationStatus.authorized ||
      AuthorizationStatus.provisional => PushPermission.granted,
      _ => PushPermission.denied,
    };
  }

  @override
  Future<void> register() => _messaging.register();

  @override
  Future<void> unregister() => _messaging.unregister();

  @override
  Stream<String> get registrations => _messaging.onRegistered;

  @override
  Future<PushTarget?> initialTap() async {
    final m = await _messaging.getInitialMessage();
    return m == null ? null : PushTarget.fromData(m.data);
  }

  @override
  Stream<PushTarget> get taps => FirebaseMessaging.onMessageOpenedApp.map(
    (m) => PushTarget.fromData(m.data),
  );

  @override
  Stream<(String, PushTarget)> get foreground =>
      FirebaseMessaging.onMessage.map(
        (m) => (
          m.notification?.title ?? 'Alert baru',
          PushTarget.fromData(m.data),
        ),
      );
}
