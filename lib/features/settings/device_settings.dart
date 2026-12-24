import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// Where the phone's SSH key came from.
enum KeyOrigin { app, imported }

/// Settings that belong to this phone only. Kept in memory in Tahap 5;
/// Tahap 7 stores them in the local database and the key in secure storage.
class DeviceSettings {
  const DeviceSettings({
    this.push = true,
    this.telegram = true,
    this.biometric = true,
    this.pollSeconds = 10,
    this.watcherUrl = 'https://watcher.example.com',
    this.keyOrigin = KeyOrigin.app,
    this.keyNumber = 1,
    this.pendingKey = false,
  });

  final bool push;
  final bool telegram;
  final bool biometric;
  final int pollSeconds;

  /// Empty when no watcher is set.
  final String watcherUrl;
  final KeyOrigin keyOrigin;

  /// Increases with each new key, so sample keys differ.
  final int keyNumber;

  /// A new key exists but the old one is kept until the new one works on
  /// every VPS.
  final bool pendingKey;

  bool get hasWatcher => watcherUrl.isNotEmpty;

  /// Sample public key. Tahap 7 generates a real Ed25519 key.
  String get publicKey =>
      'ssh-ed25519 AAAAC3-CONTOH-KEY-PUBLIK-$keyNumber hp-saya';

  DeviceSettings copyWith({
    bool? push,
    bool? telegram,
    bool? biometric,
    int? pollSeconds,
    String? watcherUrl,
    KeyOrigin? keyOrigin,
    int? keyNumber,
    bool? pendingKey,
  }) => DeviceSettings(
    push: push ?? this.push,
    telegram: telegram ?? this.telegram,
    biometric: biometric ?? this.biometric,
    pollSeconds: pollSeconds ?? this.pollSeconds,
    watcherUrl: watcherUrl ?? this.watcherUrl,
    keyOrigin: keyOrigin ?? this.keyOrigin,
    keyNumber: keyNumber ?? this.keyNumber,
    pendingKey: pendingKey ?? this.pendingKey,
  );
}

class DeviceSettingsNotifier extends Notifier<DeviceSettings> {
  /// Sample data shows every option in use. A real phone starts without a
  /// watcher (Tahap 8) and without the biometric lock (Tahap 7), with an
  /// imported key (generating one comes in Tahap 7).
  @override
  DeviceSettings build() => ref.watch(sampleDataProvider)
      ? const DeviceSettings()
      : const DeviceSettings(
          watcherUrl: '',
          biometric: false,
          keyOrigin: KeyOrigin.imported,
        );

  void update(DeviceSettings Function(DeviceSettings) change) =>
      state = change(state);

  /// Starts a key change. The old key stays in use until the new one is
  /// registered and tested on every VPS (Tahap 7).
  void newKey(KeyOrigin origin) => state = state.copyWith(
    keyOrigin: origin,
    keyNumber: state.keyNumber + 1,
    pendingKey: true,
  );
}

final deviceSettingsProvider =
    NotifierProvider<DeviceSettingsNotifier, DeviceSettings>(
      DeviceSettingsNotifier.new,
    );
