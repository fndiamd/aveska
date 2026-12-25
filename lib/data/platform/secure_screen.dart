import 'package:flutter/services.dart';

/// Keeps the current screen out of screenshots, screen recordings, and the
/// recent-apps preview (Android FLAG_SECURE). Used while a private key is on
/// screen. Platforms without the channel, and widget tests, ignore it.
class SecureScreen {
  const SecureScreen._();

  static const _channel = MethodChannel('id.aveska.app/screen');

  static Future<void> set({required bool secure}) async {
    try {
      await _channel.invokeMethod<void>('secure', secure);
    } on MissingPluginException {
      // Not Android, or a test without the platform side.
    } on PlatformException {
      // Best effort: the screen still works without the flag.
    }
  }
}
