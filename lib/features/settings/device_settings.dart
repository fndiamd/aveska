import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/database.dart';
import '../../data/providers.dart';

/// Settings that belong to this phone only; never synced to the watcher.
/// The SSH key lives in [KeyStore], not here.
class DeviceSettings {
  const DeviceSettings({
    this.push = true,
    this.telegram = true,
    this.biometric = false,
    this.pollSeconds = 10,
    this.watcherUrl = '',
  });

  factory DeviceSettings.fromJson(Map<String, dynamic> json) {
    const d = DeviceSettings();
    return DeviceSettings(
      push: json['push'] as bool? ?? d.push,
      telegram: json['telegram'] as bool? ?? d.telegram,
      biometric: json['biometric'] as bool? ?? d.biometric,
      pollSeconds: json['pollSeconds'] as int? ?? d.pollSeconds,
      watcherUrl: json['watcherUrl'] as String? ?? d.watcherUrl,
    );
  }

  /// What sample data shows: every option in use.
  static const sample = DeviceSettings(
    biometric: true,
    watcherUrl: 'https://watcher.example.com',
  );

  final bool push;
  final bool telegram;

  /// Ask for fingerprint, face, or the screen lock when the app opens.
  final bool biometric;
  final int pollSeconds;

  /// Empty when no watcher is set (pairing comes in Tahap 8).
  final String watcherUrl;

  bool get hasWatcher => watcherUrl.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'push': push,
    'telegram': telegram,
    'biometric': biometric,
    'pollSeconds': pollSeconds,
    'watcherUrl': watcherUrl,
  };

  DeviceSettings copyWith({
    bool? push,
    bool? telegram,
    bool? biometric,
    int? pollSeconds,
    String? watcherUrl,
  }) => DeviceSettings(
    push: push ?? this.push,
    telegram: telegram ?? this.telegram,
    biometric: biometric ?? this.biometric,
    pollSeconds: pollSeconds ?? this.pollSeconds,
    watcherUrl: watcherUrl ?? this.watcherUrl,
  );
}

/// Where [DeviceSettings] are kept between launches.
abstract interface class DeviceSettingsStore {
  Future<DeviceSettings?> load();

  Future<void> save(DeviceSettings settings);
}

class DbDeviceSettingsStore implements DeviceSettingsStore {
  const DbDeviceSettingsStore(this.db);

  static const _name = 'device';

  final AppDatabase db;

  @override
  Future<DeviceSettings?> load() async {
    final text = await db.setting(_name);
    return text == null
        ? null
        : DeviceSettings.fromJson(jsonDecode(text) as Map<String, dynamic>);
  }

  @override
  Future<void> save(DeviceSettings settings) =>
      db.putSetting(_name, jsonEncode(settings.toJson()));
}

/// Null keeps settings in memory only (sample data and most tests).
final deviceSettingsStoreProvider = Provider<DeviceSettingsStore?>(
  (ref) => null,
);

/// Settings read from the store before the app started, so the biometric
/// lock is known on the first frame.
final initialDeviceSettingsProvider = Provider<DeviceSettings?>((ref) => null);

class DeviceSettingsNotifier extends Notifier<DeviceSettings> {
  @override
  DeviceSettings build() =>
      ref.watch(initialDeviceSettingsProvider) ??
      (ref.watch(sampleDataProvider)
          ? DeviceSettings.sample
          : const DeviceSettings());

  void update(DeviceSettings Function(DeviceSettings) change) {
    state = change(state);
    ref.read(deviceSettingsStoreProvider)?.save(state).ignore();
  }
}

final deviceSettingsProvider =
    NotifierProvider<DeviceSettingsNotifier, DeviceSettings>(
      DeviceSettingsNotifier.new,
    );
