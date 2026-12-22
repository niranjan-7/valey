import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter/services.dart';

/// Can this phone do hardware-backed fingerprint/face unlock right now?
enum BiometricAvailability {
  available,
  noHardware,
  notEnrolled,
  noScreenLock,
  temporarilyUnavailable,
  unsupported,
}

extension BiometricAvailabilityText on BiometricAvailability {
  /// User-facing reason, or null when available.
  String? get message => switch (this) {
        BiometricAvailability.available => null,
        BiometricAvailability.noHardware => 'This phone doesn\'t have a fingerprint or face sensor that apps can use.',
        BiometricAvailability.notEnrolled =>
          'No fingerprint is set up. Add one in Android Settings → Security, then try again.',
        BiometricAvailability.noScreenLock =>
          'Set a screen lock (PIN, pattern or password) in Android Settings first.',
        BiometricAvailability.temporarilyUnavailable => 'The fingerprint sensor is busy. Try again in a moment.',
        BiometricAvailability.unsupported =>
          'Secure fingerprint unlock isn\'t supported on this phone. Use your passcode.',
      };
}

enum BiometricFailureReason {
  cancelled,
  lockout,
  lockoutPermanent,
  keyInvalidated,
  unavailable,
  failed,
}

/// A failed biometric operation, with a message fit to show the user.
class BiometricFailure implements Exception {
  const BiometricFailure(this.reason, [this.detail]);

  final BiometricFailureReason reason;
  final String? detail;

  /// User-facing text, or null when nothing should be shown (user cancelled).
  String? get message => switch (reason) {
        BiometricFailureReason.cancelled => null,
        BiometricFailureReason.lockout =>
          'Too many fingerprint attempts. Wait 30 seconds or use your passcode.',
        BiometricFailureReason.lockoutPermanent =>
          'Fingerprint is locked. Unlock your phone with its PIN once, then try again.',
        BiometricFailureReason.keyInvalidated =>
          'Your phone\'s fingerprints changed, so fingerprint unlock was turned off. '
              'Enter your passcode, then turn it back on in Security settings.',
        BiometricFailureReason.unavailable => detail ?? 'Fingerprint unlock isn\'t available right now.',
        BiometricFailureReason.failed => 'Fingerprint didn\'t work. Use your passcode.',
      };

  @override
  String toString() => 'BiometricFailure($reason${detail == null ? '' : ': $detail'})';
}

/// Holds one secret behind a hardware-backed key that needs a real
/// biometric match for every read and write.
abstract class BiometricKeyStore {
  Future<BiometricAvailability> availability();

  /// Stores [secret]. Shows a biometric prompt. Throws [BiometricFailure].
  Future<void> write(String secret);

  /// Reads the secret, or null if none is stored. Shows a biometric prompt.
  /// Throws [BiometricFailure].
  Future<String?> read();

  /// Removes the secret. No prompt.
  Future<void> delete();
}

/// [BiometricKeyStore] backed by the `biometric_storage` plugin.
///
/// On Android 11+ the plugin creates an AES key in the Android Keystore
/// (StrongBox when present) with `setUserAuthenticationParameters(0,
/// AUTH_BIOMETRIC_STRONG)` and binds each operation to a BiometricPrompt
/// CryptoObject, so the secure hardware itself refuses to decrypt without a
/// strong biometric. Newly enrolled fingerprints invalidate the key.
class PluginBiometricKeyStore implements BiometricKeyStore {
  PluginBiometricKeyStore({this.name = 'valey_biometric_slot_v1'});

  final String name;

  static final _options = StorageFileInitOptions(
    authenticationRequired: true,
    androidBiometricOnly: true,
  );

  static const _prompt = PromptInfo(
    androidPromptInfo: AndroidPromptInfo(
      title: 'Valey',
      subtitle: 'Use your fingerprint',
      negativeButton: 'Use passcode',
      confirmationRequired: false,
    ),
  );

  BiometricStorageFile? _file;

  Future<BiometricStorageFile> _storage() async =>
      _file ??= await BiometricStorage().getStorage(name, options: _options, promptInfo: _prompt);

  @override
  Future<BiometricAvailability> availability() async {
    try {
      final r = await BiometricStorage().canAuthenticate(options: _options);
      return switch (r) {
        CanAuthenticateResponse.success => BiometricAvailability.available,
        CanAuthenticateResponse.errorNoHardware => BiometricAvailability.noHardware,
        CanAuthenticateResponse.errorNoBiometricEnrolled => BiometricAvailability.notEnrolled,
        CanAuthenticateResponse.errorPasscodeNotSet => BiometricAvailability.noScreenLock,
        CanAuthenticateResponse.errorHwUnavailable => BiometricAvailability.temporarilyUnavailable,
        _ => BiometricAvailability.unsupported,
      };
    } on PlatformException {
      return BiometricAvailability.unsupported;
    }
  }

  Future<T> _guard<T>(Future<T> Function() op) async {
    final avail = await availability();
    if (avail != BiometricAvailability.available) {
      throw BiometricFailure(BiometricFailureReason.unavailable, avail.message);
    }
    try {
      return await op();
    } on AuthException catch (e) {
      throw BiometricFailure(switch (e.code) {
        AuthExceptionCode.userCanceled || AuthExceptionCode.canceled || AuthExceptionCode.timeout =>
          BiometricFailureReason.cancelled,
        AuthExceptionCode.lockout => BiometricFailureReason.lockout,
        AuthExceptionCode.lockoutPermanent => BiometricFailureReason.lockoutPermanent,
        AuthExceptionCode.keyInvalidated => BiometricFailureReason.keyInvalidated,
        _ => BiometricFailureReason.failed,
      }, e.message);
    } on BiometricStorageException catch (e) {
      throw BiometricFailure(BiometricFailureReason.failed, e.message);
    } on PlatformException catch (e) {
      throw BiometricFailure(BiometricFailureReason.failed, e.message);
    }
  }

  @override
  Future<void> write(String secret) => _guard(() async => (await _storage()).write(secret));

  @override
  Future<String?> read() => _guard(() async => (await _storage()).read());

  @override
  Future<void> delete() async {
    try {
      await (await _storage()).delete();
    } catch (_) {
      // Nothing stored, or the key is already gone: either way it's deleted.
    }
  }
}
