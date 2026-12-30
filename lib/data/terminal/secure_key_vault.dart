import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import 'terminal_keyring.dart';

const _namespace = 'aveska_terminal_keys';
const _promptTitle = 'Buka key terminal';
const _promptSubtitle = 'Pakai sidik jari, wajah, atau kunci layar HP';

// Apart from the monitoring key's storage. The Keystore key itself requires
// authentication for every use, so nothing in the app can skip the prompt.
// resetOnError and migration are off: by default the plugin wipes all data
// after an error.
const _android = AndroidOptions.biometric(
  enforceBiometrics: true,
  requireBiometricsPerOperation: true,
  resetOnError: false,
  migrateOnAlgorithmChange: false,
  storageNamespace: _namespace,
  biometricPromptTitle: _promptTitle,
  biometricPromptSubtitle: _promptSubtitle,
  biometricPromptNegativeButton: 'Batal',
);

// Used by [SecureTerminalKeyVault.reset] only: here the wipe is wanted, and
// it also replaces a Keystore key the phone has invalidated. The plugin
// checks the Keystore key once per instance and keeps one instance per
// prefix, so this prefix of its own makes it check again while the app runs.
const _androidReset = AndroidOptions.biometric(
  enforceBiometrics: true,
  requireBiometricsPerOperation: true,
  resetOnError: true,
  migrateOnAlgorithmChange: false,
  preferencesKeyPrefix: 'aveska_reset',
  storageNamespace: _namespace,
  biometricPromptTitle: _promptTitle,
  biometricPromptSubtitle: _promptSubtitle,
  biometricPromptNegativeButton: 'Batal',
);

const _ios = IOSOptions(
  accountName: _namespace,
  accessibility: KeychainAccessibility.unlocked_this_device,
  synchronizable: false,
  accessControlFlags: [AccessControlFlag.userPresence],
);

/// [TerminalKeyVault] in the Android Keystore or iOS Keychain.
class SecureTerminalKeyVault implements TerminalKeyVault {
  const SecureTerminalKeyVault();

  static const _storage = FlutterSecureStorage(
    aOptions: _android,
    iOptions: _ios,
  );

  static const _prefix = 'ssh_key:';

  @override
  Future<Map<String, StoredKey>> readAll() => _guard(() async {
    final all = await _storage.readAll();
    return {
      for (final e in all.entries)
        if (e.key.startsWith(_prefix))
          e.key.substring(_prefix.length): StoredKey.decode(e.value),
    };
  });

  @override
  Future<void> write(String id, StoredKey key) =>
      _guard(() => _storage.write(key: '$_prefix$id', value: key.encode()));

  @override
  Future<void> delete(String id) =>
      _guard(() => _storage.delete(key: '$_prefix$id'), needsLock: false);

  @override
  Future<void> reset() => _guard(() async {
    // Replaces the Keystore key if it is no longer valid, then deletes the
    // stored keys either way.
    await const FlutterSecureStorage(
      aOptions: _androidReset,
      iOptions: _ios,
    ).deleteAll();
    await _storage.deleteAll();
  }, needsLock: false);

  Future<T> _guard<T>(
    Future<T> Function() task, {
    bool needsLock = true,
  }) async {
    try {
      if (needsLock && !await LocalAuthentication().isDeviceSupported()) {
        throw const KeyVaultFailure(KeyVaultError.unavailable);
      }
      return await task();
    } on PlatformException catch (e) {
      throw KeyVaultFailure(classifyVaultError(e), e.message);
    } on FormatException {
      throw const KeyVaultFailure(KeyVaultError.unreadable);
    }
  }
}

final _promptError = RegExp(r'Biometric authentication error \[(\d+)\]');

/// What a plugin error means for the user. The plugin reports everything
/// under one code, so this reads the message (Android) or the OSStatus in
/// the details (iOS).
KeyVaultError classifyVaultError(PlatformException e) {
  final message = e.message ?? '';
  if (message.contains('BIOMETRIC_UNAVAILABLE')) {
    return KeyVaultError.unavailable;
  }
  if (_promptError.firstMatch(message)?.group(1) case final code?) {
    // BiometricPrompt: none enrolled, no hardware, no screen lock. Every
    // other code is a cancel, a timeout, or a lockout.
    return const {'11', '12', '14'}.contains(code)
        ? KeyVaultError.unavailable
        : KeyVaultError.cancelled;
  }
  return switch (e.details) {
    // errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed.
    -128 || -25293 || -25308 => KeyVaultError.cancelled,
    // errSecNotAvailable.
    -25291 => KeyVaultError.unavailable,
    _ => KeyVaultError.unreadable,
  };
}
