import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Result of a re-authentication check (e.g. before revealing a CVV).
class AuthOutcome {
  const AuthOutcome._(this.ok, this.message);

  static const success = AuthOutcome._(true, null);
  static const cancelled = AuthOutcome._(false, null);
  const AuthOutcome.failed(String message) : this._(false, message);

  final bool ok;

  /// User-facing reason for a failure, or null when nothing should be shown.
  final String? message;
}

/// Re-authentication while the vault is already unlocked, via `local_auth`.
/// Allows the phone's PIN/pattern as a fallback to biometrics.
///
/// (Unlocking the vault itself goes through `BiometricKeyStore`, where the
/// secure hardware releases the key.)
class BiometricGateway {
  final LocalAuthentication _auth = LocalAuthentication();

  Future<AuthOutcome> authenticate({required String reason}) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false, // Allows device PIN fallback if biometric fails
        persistAcrossBackgrounding: true,
      );
      return ok ? AuthOutcome.success : AuthOutcome.cancelled;
    } on LocalAuthException catch (e) {
      return _fromCode(e.code);
    } on PlatformException catch (e) {
      return AuthOutcome.failed('Couldn\'t verify it\'s you (${e.code}).');
    }
  }

  static AuthOutcome _fromCode(LocalAuthExceptionCode code) {
    switch (code) {
      case LocalAuthExceptionCode.userCanceled:
      case LocalAuthExceptionCode.systemCanceled:
      case LocalAuthExceptionCode.timeout:
      case LocalAuthExceptionCode.authInProgress:
        return AuthOutcome.cancelled;
      case LocalAuthExceptionCode.noCredentialsSet:
        return const AuthOutcome.failed(
          'Set a screen lock (PIN, pattern or password) in Android Settings first.',
        );
      case LocalAuthExceptionCode.noBiometricsEnrolled:
        return const AuthOutcome.failed(
          'No fingerprint is set up. Add one in Android Settings → Security.',
        );
      case LocalAuthExceptionCode.noBiometricHardware:
        return const AuthOutcome.failed('This phone has no fingerprint or face sensor apps can use.');
      case LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
        return const AuthOutcome.failed('The fingerprint sensor is busy. Try again in a moment.');
      case LocalAuthExceptionCode.temporaryLockout:
        return const AuthOutcome.failed('Too many attempts. Wait 30 seconds and try again.');
      case LocalAuthExceptionCode.biometricLockout:
        return const AuthOutcome.failed(
          'Fingerprint is locked. Unlock your phone with its PIN once, then try again.',
        );
      case LocalAuthExceptionCode.uiUnavailable:
        return const AuthOutcome.failed('Couldn\'t show the fingerprint prompt. Try again.');
      default:
        return const AuthOutcome.failed('Couldn\'t verify it\'s you. Try again.');
    }
  }
}
