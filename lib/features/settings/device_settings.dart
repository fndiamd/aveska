import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local/database.dart';
import '../../data/providers.dart';

/// Settings that belong to this phone only; never synced to the watcher.
/// The SSH key lives in [KeyStore], not here.
class DeviceSettings {
  const DeviceSettings({
    this.push = false,
    this.biometric = false,
    this.pollSeconds = 10,
    this.pushId,
    this.terminalTextStep = 0,
    this.chartPeak = false,
    this.chartAutoScale = false,
  });

  factory DeviceSettings.fromJson(Map<String, dynamic> json) {
    const d = DeviceSettings();
    return DeviceSettings(
      push: json['push'] as bool? ?? d.push,
      biometric: json['biometric'] as bool? ?? d.biometric,
      pollSeconds: json['pollSeconds'] as int? ?? d.pollSeconds,
      pushId: json['pushId'] as String?,
      terminalTextStep: json['terminalTextStep'] as int? ?? d.terminalTextStep,
      chartPeak: json['chartPeak'] as bool? ?? d.chartPeak,
      chartAutoScale: json['chartAutoScale'] as bool? ?? d.chartAutoScale,
    );
  }

  /// What sample data shows: every option in use.
  static const sample = DeviceSettings(biometric: true, push: true);

  /// Push from the watcher through FCM is on for this phone.
  final bool push;

  /// Ask for fingerprint, face, or the screen lock when the app opens.
  final bool biometric;
  final int pollSeconds;

  /// The Firebase Installation ID FCM gave this phone, sent to the watcher.
  final String? pushId;

  /// Terminal text size in steps from the default; 0 is the default.
  final int terminalTextStep;

  /// Charts also draw the highest reading of each bucket.
  final bool chartPeak;

  /// Percent charts fit their scale to the data instead of 0–100.
  final bool chartAutoScale;

  Map<String, dynamic> toJson() => {
    'push': push,
    'biometric': biometric,
    'pollSeconds': pollSeconds,
    if (pushId != null) 'pushId': pushId,
    'terminalTextStep': terminalTextStep,
    'chartPeak': chartPeak,
    'chartAutoScale': chartAutoScale,
  };

  DeviceSettings copyWith({
    bool? push,
    bool? biometric,
    int? pollSeconds,
    String? pushId,
    int? terminalTextStep,
    bool? chartPeak,
    bool? chartAutoScale,
  }) => DeviceSettings(
    push: push ?? this.push,
    biometric: biometric ?? this.biometric,
    pollSeconds: pollSeconds ?? this.pollSeconds,
    pushId: pushId ?? this.pushId,
    terminalTextStep: terminalTextStep ?? this.terminalTextStep,
    chartPeak: chartPeak ?? this.chartPeak,
    chartAutoScale: chartAutoScale ?? this.chartAutoScale,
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
