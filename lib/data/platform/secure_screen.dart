import 'package:flutter/services.dart';

/// Keeps the current screen out of screenshots, screen recordings, and the
/// recent-apps preview (Android FLAG_SECURE). Used while a private key or a
/// terminal is on screen. Platforms without the channel, and widget tests,
/// ignore it.
///
/// Calls are counted: with a key sheet over a terminal, closing the sheet
/// leaves the terminal protected.
class SecureScreen {
  const SecureScreen._();

  static const _channel = MethodChannel('id.aveska.app/screen');

  static int _holders = 0;

  static Future<void> set({required bool secure}) async {
    _holders += secure ? 1 : -1;
    if (_holders != (secure ? 1 : 0)) return;
    try {
      await _channel.invokeMethod<void>('secure', secure);
    } on MissingPluginException {
      // Not Android, or a test without the platform side.
    } on PlatformException {
      // Best effort: the screen still works without the flag.
    }
  }
}
