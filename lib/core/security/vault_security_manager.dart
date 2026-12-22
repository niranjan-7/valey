import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:cryptography_flutter/cryptography_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'biometric_key_store.dart';
import 'lockout_policy.dart';
import 'platform_device_clock.dart';
import 'recovery_code.dart';

/// What happened when a passcode was tried. Lets the screen say something
/// useful ("3 tries left before a 1 h wait") instead of just "wrong".
class PasscodeAttempt {
  const PasscodeAttempt._({
    required this.succeeded,
    required this.failures,
    this.lockedOutFor = Duration.zero,
    this.attemptsLeft = 0,
    this.nextCooldown,
    this.attemptsUntilWipe,
    this.wiped = false,
  });

  factory PasscodeAttempt.success() => const PasscodeAttempt._(succeeded: true, failures: 0);

  /// A wrong passcode. [lockedFor] is the cooldown this failure started
  /// (zero if it didn't end a batch).
  factory PasscodeAttempt.wrong({required int failures, required Duration lockedFor, required bool wipeEnabled}) =>
      PasscodeAttempt._(
        succeeded: false,
        failures: failures,
        lockedOutFor: lockedFor,
        attemptsLeft: lockedFor > Duration.zero ? 0 : LockoutPolicy.attemptsLeftInBatch(failures),
        nextCooldown: LockoutPolicy.nextCooldown(failures),
        attemptsUntilWipe: LockoutPolicy.attemptsUntilWipe(failures, wipeEnabled: wipeEnabled),
      );

  /// The passcode wasn't even checked: a cooldown is already running.
  factory PasscodeAttempt.lockedOut(Duration remaining, {required int failures}) =>
      PasscodeAttempt._(succeeded: false, failures: failures, lockedOutFor: remaining);

  /// Too many wrong passcodes with wipe switched on: the vault was erased.
  factory PasscodeAttempt.wiped(int failures) =>
      PasscodeAttempt._(succeeded: false, failures: failures, wiped: true);

  final bool succeeded;

  /// Wrong passcodes in a row, including this one.
  final int failures;

  /// How long until another try is allowed (zero if tries are open).
  final Duration lockedOutFor;

  /// Wrong tries left before a cooldown starts.
  final int attemptsLeft;

  /// How long the next cooldown will be if this batch is used up.
  final Duration? nextCooldown;

  /// Wrong tries left before the vault is erased, or null if wipe is off.
  final int? attemptsUntilWipe;

  /// The vault has just been erased.
  final bool wiped;

  bool get isLockedOut => lockedOutFor > Duration.zero;
}

class _PasscodeTry {
  const _PasscodeTry(this.dek, this.attempt);
  final SecretKey? dek;
  final PasscodeAttempt attempt;
}

/// Key architecture
///
/// A random 256-bit **data key (DEK)** encrypts everything and never changes.
/// It is stored only in wrapped form, in three independent "slots":
///
/// * **passcode slot**: DEK wrapped by PBKDF2(passcode, salt, iterations)
/// * **recovery slot**: DEK wrapped by HKDF(24-word recovery code)
/// * **biometric slot**: DEK held by [BiometricKeyStore], i.e. behind an
///   Android Keystore key that needs a strong biometric for every read
///
/// Changing the passcode, raising the KDF cost or replacing the recovery code
/// only re-wraps one slot. Deleting the slots makes all data unreadable
/// (crypto-shredding).
class VaultSecurityManager {
  VaultSecurityManager._()
      : this._withDeps(
          const FlutterSecureStorage(aOptions: AndroidOptions()),
          PluginBiometricKeyStore(),
          PlatformDeviceClock(),
        );

  VaultSecurityManager._withDeps(this._storage, this._biometricStore, this._clock);

  @visibleForTesting
  factory VaultSecurityManager.forTesting({
    required FlutterSecureStorage storage,
    required BiometricKeyStore biometricStore,
    DeviceClock? clock,
    int? newVaultIterations,
  }) {
    final m = VaultSecurityManager._withDeps(storage, biometricStore, clock ?? PlatformDeviceClock());
    if (newVaultIterations != null) m.newVaultIterations = newVaultIterations;
    return m;
  }

  static final VaultSecurityManager instance = VaultSecurityManager._();

  static const String _keyVaultInitialized = 'valey_initialized';
  static const String _keyPasscodeSlot = 'valey_slot_passcode';
  static const String _keyRecoverySlot = 'valey_slot_recovery';
  static const String _keyBiometricEnabled = 'valey_biometric_enabled';
  static const String _keyBiometricNotice = 'valey_biometric_notice';
  static const String _keyFailCount = 'valey_fail_count';
  static const String _keyLockout = 'valey_lockout';
  static const String _keyWipeEnabled = 'valey_wipe_enabled';

  /// OWASP guidance for PBKDF2-HMAC-SHA256.
  static const int defaultKdfIterations = 600000;

  static const int minPasscodeLength = 8;

  static final List<int> _recoverySalt = utf8.encode('valey-recovery-salt-v1');
  static final List<int> _recoveryInfo = utf8.encode('valey/recovery-kek/v1');

  final FlutterSecureStorage _storage;
  final BiometricKeyStore _biometricStore;
  final DeviceClock _clock;
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Random _rng = Random.secure();

  /// KDF cost for newly written passcode slots. Overridable for tests only.
  int newVaultIterations = defaultKdfIterations;

  /// Called after the passcode or recovery slot changes, so that a fresh
  /// backup (which contains those slots) can follow.
  VoidCallback? onKeysChanged;

  SecretKey? _dataKey;
  bool get isUnlocked => _dataKey != null;

  /// Returns null if [passcode] is acceptable, otherwise a user-facing reason.
  static String? validatePasscode(String passcode) {
    if (passcode.length < minPasscodeLength) {
      return 'Passcode must be at least $minPasscodeLength characters';
    }
    if (passcode.split('').toSet().length < 3) {
      return 'Passcode is too repetitive';
    }
    if (_isCommonPasscode(passcode)) {
      return 'Passcode is too easy to guess';
    }
    return null;
  }

  static const _commonWords = {
    'password', 'passw0rd', 'p@ssword', 'p@ssw0rd', 'passcode', 'qwerty',
    'qwertyuiop', 'asdfghjkl', 'iloveyou', 'letmein', 'welcome', 'admin',
    'football', 'baseball', 'sunshine', 'princess', 'superman', 'trustno',
    'abc', 'valey',
  };

  /// A well-known word (perhaps with digits or symbols around it), or one run
  /// of consecutive characters such as "12345678".
  static bool _isCommonPasscode(String passcode) {
    final p = passcode.toLowerCase().replaceAll(' ', '');
    final edges = RegExp(r'^[^a-z]+|[^a-z]+$');
    if (_commonWords.contains(p) || _commonWords.contains(p.replaceAll(edges, ''))) {
      return true;
    }
    const runs = ['01234567890123456789', 'abcdefghijklmnopqrstuvwxyz'];
    return runs.any((r) => r.contains(p) || r.split('').reversed.join().contains(p));
  }

  Uint8List _randomBytes(int length) =>
      Uint8List.fromList(List<int>.generate(length, (_) => _rng.nextInt(256)));

  Future<bool> isVaultInitialized() async =>
      await _storage.read(key: _keyVaultInitialized) == 'true';

  // --- Setup ----------------------------------------------------------------

  /// Creates a new vault: random data key, passcode slot and recovery slot.
  /// Leaves the vault unlocked and returns the recovery code, which must be
  /// shown to the user once and is never stored.
  Future<RecoveryCode> setupVault(String passcode) async {
    final problem = validatePasscode(passcode);
    if (problem != null) throw ArgumentError(problem);

    final dek = SecretKeyData(_randomBytes(32));
    final recovery = await RecoveryCode.generate();

    await _writePasscodeSlot(dek, passcode);
    await _writeRecoverySlot(dek, recovery);
    await _storage.delete(key: _keyBiometricEnabled);
    await _biometricStore.delete();
    await _resetFailures();
    await _storage.write(key: _keyVaultInitialized, value: 'true');
    _dataKey = dek;
    return recovery;
  }

  // --- Passcode -------------------------------------------------------------

  /// Time left before another passcode attempt is allowed (zero if none).
  /// Timed so that changing the phone's date can't shorten it; see
  /// [LockoutRecord.remaining].
  Future<Duration> lockoutRemaining() async {
    final record = LockoutRecord.tryParse(await _storage.read(key: _keyLockout));
    if (record == null) return Duration.zero;
    return record.remaining(await _clock.now());
  }

  /// Wrong passcodes since the last successful unlock.
  Future<int> failedAttempts() async =>
      int.tryParse(await _storage.read(key: _keyFailCount) ?? '') ?? 0;

  /// Tries the passcode and, if it's right, unlocks. The result says what to
  /// tell the user: wrong (and how many tries remain), locked out, or erased.
  Future<PasscodeAttempt> attemptPasscodeUnlock(String passcode) async {
    final t = await _tryPasscode(passcode);
    if (t.dek != null) _dataKey = t.dek;
    return t.attempt;
  }

  /// Like [attemptPasscodeUnlock], but only says whether it worked.
  Future<bool> unlockWithPasscode(String passcode) async =>
      (await attemptPasscodeUnlock(passcode)).succeeded;

  /// Replaces the passcode. Needs the current one. The data key, recovery
  /// code and fingerprint unlock are unaffected.
  Future<bool> changePasscode(String current, String next) async {
    final problem = validatePasscode(next);
    if (problem != null) throw ArgumentError(problem);
    final dek = (await _tryPasscode(current)).dek;
    if (dek == null) return false;
    await _writePasscodeSlot(dek, next);
    return true;
  }

  /// Checks the passcode against the slot, counting failures and starting
  /// cooldowns, without changing lock state.
  Future<_PasscodeTry> _tryPasscode(String passcode) async {
    final failuresSoFar = await failedAttempts();
    final waiting = await lockoutRemaining();
    if (waiting > Duration.zero) {
      return _PasscodeTry(null, PasscodeAttempt.lockedOut(waiting, failures: failuresSoFar));
    }

    final raw = await _storage.read(key: _keyPasscodeSlot);
    if (raw == null) {
      return _PasscodeTry(null, PasscodeAttempt.wrong(failures: failuresSoFar, lockedFor: Duration.zero, wipeEnabled: false));
    }

    final Map<String, dynamic> slot;
    final List<int> salt;
    final int iterations;
    try {
      slot = jsonDecode(raw) as Map<String, dynamic>;
      salt = base64Decode(slot['salt'] as String);
      iterations = slot['iter'] as int;
    } catch (_) {
      // Corrupt slot: not the user's typing, so it isn't counted.
      return _PasscodeTry(null, PasscodeAttempt.wrong(failures: failuresSoFar, lockedFor: Duration.zero, wipeEnabled: false));
    }

    final kek = SecretKey(await _pbkdf2(passcode, salt, iterations));
    try {
      final dek = SecretKeyData(await _decryptWith(kek, slot['wrapped'] as String));
      await _resetFailures();
      return _PasscodeTry(dek, PasscodeAttempt.success());
    } on SecretBoxAuthenticationError {
      // Wrong passcode.
    } on FormatException {
      // Corrupt slot; counts as a failed attempt.
    }
    return _PasscodeTry(null, await _recordFailure());
  }

  /// Counts a wrong passcode, starts a cooldown if the batch is used up,
  /// and erases the vault if wipe is on and the limit is reached.
  Future<PasscodeAttempt> _recordFailure() async {
    final failures = (await failedAttempts()) + 1;
    await _storage.write(key: _keyFailCount, value: failures.toString());
    final wipeOn = await isWipeEnabled();

    if (wipeOn && failures >= LockoutPolicy.wipeAtFailures) {
      await wipeVault();
      return PasscodeAttempt.wiped(failures);
    }

    var lockedFor = Duration.zero;
    final cooldown = LockoutPolicy.cooldownAfter(failures);
    if (cooldown != null) {
      final now = await _clock.now();
      final record = LockoutRecord.start(cooldown, now);
      await _storage.write(key: _keyLockout, value: record.toJson());
      if (kDebugMode) {
        debugPrint('Lockout started: ${cooldown.inMinutes} min, boot clock ${now.elapsedMs} ms, boot #${now.boot}');
      }
      lockedFor = cooldown;
    }
    return PasscodeAttempt.wrong(failures: failures, lockedFor: lockedFor, wipeEnabled: wipeOn);
  }

  // --- Erase-after-too-many-failures ---------------------------------------

  /// Whether a Valey backup exists, so that erasing is recoverable. Phase 4
  /// (Drive backup) sets this; until then erase can't be switched on.
  bool Function() hasBackup = () => false;

  /// Things to erase besides the keys, such as the database and document
  /// files. The keys go first, so the data is unreadable even if one of
  /// these fails.
  final List<Future<void> Function()> wipeHooks = [];

  Future<bool> isWipeEnabled() async => await _storage.read(key: _keyWipeEnabled) == 'true';

  /// Turns "erase after 30 wrong passcodes" on or off. Switching it on needs
  /// a backup, so that an erase (or someone forcing it) isn't a total loss.
  Future<void> setWipeEnabled(bool on) async {
    if (on && !hasBackup()) {
      throw StateError('Turn on a backup first: erasing is only safe when your data can be restored.');
    }
    if (on) {
      await _storage.write(key: _keyWipeEnabled, value: 'true');
    } else {
      await _storage.delete(key: _keyWipeEnabled);
    }
  }

  /// Erases the vault: all keys first (so the data can never be decrypted
  /// again, even if the files linger), then the database and documents.
  Future<void> wipeVault() async {
    lock();
    for (final key in [
      _keyPasscodeSlot,
      _keyRecoverySlot,
      _keyBiometricEnabled,
      _keyBiometricNotice,
      _keyFailCount,
      _keyLockout,
      _keyWipeEnabled,
      _keyVaultInitialized,
    ]) {
      await _storage.delete(key: key);
    }
    await _biometricStore.delete();
    for (final hook in wipeHooks) {
      try {
        await hook();
      } catch (_) {
        // The keys are already gone; leftover ciphertext is unreadable.
      }
    }
  }

  Future<void> _writePasscodeSlot(SecretKey dek, String passcode) async {
    final salt = _randomBytes(32);
    final kek = SecretKey(await _pbkdf2(passcode, salt, newVaultIterations));
    final wrapped = await _encryptWith(kek, await dek.extractBytes());
    await _storage.write(
      key: _keyPasscodeSlot,
      value: jsonEncode({'v': 1, 'salt': base64Encode(salt), 'iter': newVaultIterations, 'wrapped': wrapped}),
    );
    onKeysChanged?.call();
  }

  /// PBKDF2-HMAC-SHA256, run natively on Android (javax.crypto
  /// `PBKDF2WithHmacSHA256` via `cryptography_flutter`): several times faster
  /// than pure Dart, and it runs on the Android side, so Flutter's UI thread
  /// keeps animating. Elsewhere (tests) it falls back to the pure-Dart
  /// implementation; both encode the passcode as UTF-8 and give identical
  /// keys. Only PBKDF2 is routed natively, so `FlutterCryptography.enable()`
  /// isn't needed.
  static Future<List<int>> _pbkdf2(String passcode, List<int> salt, int iterations) async {
    final mac = Hmac.sha256();
    final watch = Stopwatch()..start();
    // Platform.isAndroid is the real OS; defaultTargetPlatform is faked to
    // Android inside flutter_test.
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final key = await FlutterPbkdf2(macAlgorithm: mac, iterations: iterations, bits: 256)
            .deriveKeyFromPassword(password: passcode, nonce: salt);
        final bytes = await key.extractBytes();
        if (kDebugMode) debugPrint('PBKDF2 native: $iterations iterations in ${watch.elapsedMilliseconds} ms');
        return bytes;
      } on MissingPluginException catch (e) {
        if (kDebugMode) debugPrint('PBKDF2 native unavailable (plugin missing): $e');
      } on PlatformException catch (e) {
        if (kDebugMode) debugPrint('PBKDF2 native failed: ${e.code} ${e.message}');
      } on UnsupportedError catch (e) {
        if (kDebugMode) debugPrint('PBKDF2 native unsupported: $e');
      }
    }
    final key = await DartPbkdf2(macAlgorithm: mac, iterations: iterations, bits: 256)
        .deriveKeyFromPassword(password: passcode, nonce: salt);
    final bytes = await key.extractBytes();
    if (kDebugMode) debugPrint('PBKDF2 pure Dart: $iterations iterations in ${watch.elapsedMilliseconds} ms');
    return bytes;
  }

  // --- Recovery code ----------------------------------------------------------

  /// "Forgot passcode": unlocks with the recovery code and sets [newPasscode].
  /// Throws [RecoveryCodeException] with a user-facing reason if the code is
  /// malformed or belongs to another vault, and [ArgumentError] for a weak
  /// passcode.
  Future<void> recoverWithCode(String typedCode, String newPasscode) async {
    final problem = validatePasscode(newPasscode);
    if (problem != null) throw ArgumentError(problem);
    final code = await RecoveryCode.parse(typedCode);

    final raw = await _storage.read(key: _keyRecoverySlot);
    if (raw == null) {
      throw const RecoveryCodeException('This vault has no recovery code set up.');
    }
    final SecretKey dek;
    try {
      final slot = jsonDecode(raw) as Map<String, dynamic>;
      dek = SecretKeyData(await _decryptWith(await _recoveryKek(code), slot['wrapped'] as String));
    } on SecretBoxAuthenticationError {
      throw const RecoveryCodeException('This recovery code doesn\'t match this vault.');
    }

    await _writePasscodeSlot(dek, newPasscode);
    await _resetFailures();
    _dataKey = dek;
  }

  /// Replaces the recovery code (the old one stops working). Needs the
  /// current passcode. Returns null if the passcode is wrong.
  Future<RecoveryCode?> regenerateRecoveryCode(String currentPasscode) async {
    final dek = (await _tryPasscode(currentPasscode)).dek;
    if (dek == null) return null;
    final code = await RecoveryCode.generate();
    await _writeRecoverySlot(dek, code);
    return code;
  }

  Future<void> _writeRecoverySlot(SecretKey dek, RecoveryCode code) async {
    final wrapped = await _encryptWith(await _recoveryKek(code), await dek.extractBytes());
    await _storage.write(key: _keyRecoverySlot, value: jsonEncode({'v': 1, 'wrapped': wrapped}));
    onKeysChanged?.call();
  }

  /// The code is 256 random bits, so no slow KDF is needed; HKDF just
  /// domain-separates it.
  Future<SecretKey> _recoveryKek(RecoveryCode code) {
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(code.entropy),
      nonce: _recoverySalt,
      info: _recoveryInfo,
    );
  }

  // --- Biometrics -------------------------------------------------------------

  Future<BiometricAvailability> biometricAvailability() => _biometricStore.availability();

  Future<bool> isBiometricEnabled() async =>
      await _storage.read(key: _keyBiometricEnabled) == 'true';

  /// Puts the data key behind the hardware biometric key. The vault must be
  /// unlocked. Shows a fingerprint prompt. Throws [BiometricFailure].
  Future<void> enableBiometrics() async {
    final dek = _requireKey('enable fingerprint unlock');
    await _biometricStore.write(base64Encode(await dek.extractBytes()));
    await _storage.write(key: _keyBiometricEnabled, value: 'true');
    await clearBiometricNotice();
  }

  /// True if fingerprint unlock was switched off *automatically* because the
  /// phone's fingerprints changed, and the user hasn't been told yet. Kept on
  /// disk because the switch-off can happen while nobody is looking at the
  /// screen (for example while the app is in the background).
  Future<bool> hasBiometricInvalidatedNotice() async =>
      await _storage.read(key: _keyBiometricNotice) == 'true';

  Future<void> clearBiometricNotice() => _storage.delete(key: _keyBiometricNotice);

  Future<void> _disableBiometricsBecauseKeyInvalidated() async {
    await disableBiometrics();
    await _storage.write(key: _keyBiometricNotice, value: 'true');
  }

  Future<void> disableBiometrics() async {
    await _storage.delete(key: _keyBiometricEnabled);
    await _biometricStore.delete();
  }

  /// Unlocks with a fingerprint. Throws [BiometricFailure] with a
  /// user-facing message. If the phone's fingerprints changed, fingerprint
  /// unlock is switched off and the passcode is needed to turn it back on.
  Future<void> unlockWithBiometrics() async {
    if (!await isBiometricEnabled()) {
      throw const BiometricFailure(
        BiometricFailureReason.unavailable,
        'Fingerprint unlock is off. Turn it on in Security settings.',
      );
    }
    final String? secret;
    try {
      secret = await _biometricStore.read();
    } on BiometricFailure catch (e) {
      if (e.reason == BiometricFailureReason.keyInvalidated) await _disableBiometricsBecauseKeyInvalidated();
      rethrow;
    }
    if (secret == null) {
      await _disableBiometricsBecauseKeyInvalidated();
      throw const BiometricFailure(BiometricFailureReason.keyInvalidated);
    }
    _dataKey = SecretKeyData(base64Decode(secret));
    await _resetFailures();
  }

  // --- Backup support ---------------------------------------------------------

  /// The wrapped-key slots to store in a backup. They hold the data key only
  /// in encrypted form (under the passcode, or under the recovery code).
  /// Null if the vault isn't set up.
  Future<Map<String, dynamic>?> exportSlotsForBackup() async {
    final pass = await _storage.read(key: _keyPasscodeSlot);
    final rec = await _storage.read(key: _keyRecoverySlot);
    if (pass == null || rec == null) return null;
    return {'passcode': jsonDecode(pass), 'recovery': jsonDecode(rec)};
  }

  /// Encrypts [text] with an explicit key (used for backups).
  Future<String> encryptTextWith(SecretKey key, String text) => _encryptWith(key, utf8.encode(text));

  /// Decrypts an envelope made by [encryptTextWith] / [encryptString].
  Future<String> decryptTextWith(SecretKey key, String envelope) async =>
      utf8.decode(await _decryptWith(key, envelope));

  /// Opens a backup's key slots with the passcode or the recovery code and
  /// returns the data key, or null if it's wrong. Doesn't touch the lock state
  /// or the failed-attempt counter. Throws [RecoveryCodeException] if the
  /// recovery code is malformed.
  Future<SecretKey?> unwrapBackupKey(
    Map<String, dynamic> slots, {
    String? passcode,
    String? recoveryPhrase,
  }) async {
    try {
      if (recoveryPhrase != null) {
        final code = await RecoveryCode.parse(recoveryPhrase);
        final slot = slots['recovery'] as Map<String, dynamic>;
        return SecretKeyData(await _decryptWith(await _recoveryKek(code), slot['wrapped'] as String));
      }
      final slot = slots['passcode'] as Map<String, dynamic>;
      final iterations = slot['iter'] as int;
      // The slot comes from a downloaded file: don't let it demand absurd work.
      if (iterations < 1 || iterations > 5000000) return null;
      final kek = SecretKey(await _pbkdf2(passcode ?? '', base64Decode(slot['salt'] as String), iterations));
      return SecretKeyData(await _decryptWith(kek, slot['wrapped'] as String));
    } on SecretBoxAuthenticationError {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  /// Makes a restored vault this phone's vault: installs its key slots and
  /// unlocks it. Fingerprint unlock isn't carried over (it belongs to the old
  /// phone's hardware) and has to be turned on again.
  Future<void> adoptRestoredVault(SecretKey dek, Map<String, dynamic> slots) async {
    await _storage.write(key: _keyPasscodeSlot, value: jsonEncode(slots['passcode']));
    await _storage.write(key: _keyRecoverySlot, value: jsonEncode(slots['recovery']));
    await _storage.delete(key: _keyBiometricEnabled);
    await _storage.delete(key: _keyBiometricNotice);
    await _biometricStore.delete();
    await _resetFailures();
    await _storage.write(key: _keyVaultInitialized, value: 'true');
    _dataKey = dek;
  }

  // --- Lock -------------------------------------------------------------------

  /// Wipe the data key from RAM.
  void lock() {
    final key = _dataKey;
    _dataKey = null;
    try {
      key?.destroy();
    } catch (_) {
      // Best effort; the reference is already dropped.
    }
  }

  Future<void> _resetFailures() async {
    await _storage.delete(key: _keyFailCount);
    await _storage.delete(key: _keyLockout);
  }

  /// Encrypt a string using AES-256-GCM with a fresh random 12-byte nonce.
  Future<String> encryptString(String plaintext) async {
    return _encryptWith(_requireKey('encrypt'), utf8.encode(plaintext));
  }

  /// Decrypt an AES-256-GCM envelope.
  Future<String> decryptString(String encryptedBase64) async {
    return utf8.decode(await _decryptWith(_requireKey('decrypt'), encryptedBase64));
  }

  Future<String> _encryptWith(SecretKey key, List<int> plainBytes) async {
    final secretBox = await _aesGcm.encrypt(plainBytes, secretKey: key);
    final payload = {
      'nonce': base64Encode(secretBox.nonce),
      'cipher': base64Encode(secretBox.cipherText),
      'mac': base64Encode(secretBox.mac.bytes),
    };
    return base64Encode(utf8.encode(jsonEncode(payload)));
  }

  Future<List<int>> _decryptWith(SecretKey key, String encryptedBase64) async {
    final Map<String, dynamic> payload = jsonDecode(utf8.decode(base64Decode(encryptedBase64)));
    final secretBox = SecretBox(
      base64Decode(payload['cipher'] as String),
      nonce: base64Decode(payload['nonce'] as String),
      mac: Mac(base64Decode(payload['mac'] as String)),
    );
    return _aesGcm.decrypt(secretBox, secretKey: key);
  }

  SecretKey _requireKey(String verb) {
    final key = _dataKey;
    if (key == null) {
      throw StateError('Cannot $verb: Valey vault is currently locked.');
    }
    return key;
  }

  /// Encrypt binary files (PDFs, screenshots, backups).
  Future<Uint8List> encryptBytes(Uint8List plainBytes) async {
    final secretBox = await _aesGcm.encrypt(plainBytes, secretKey: _requireKey('encrypt'));
    // Envelope format: [12 bytes Nonce] + [16 bytes MAC] + [Ciphertext]
    final builder = BytesBuilder();
    builder.add(secretBox.nonce);
    builder.add(secretBox.mac.bytes);
    builder.add(secretBox.cipherText);
    return builder.toBytes();
  }

  /// Decrypt binary files (PDFs, screenshots, backups).
  Future<Uint8List> decryptBytes(Uint8List encryptedData) async {
    final key = _requireKey('decrypt');
    if (encryptedData.length < 28) {
      throw const FormatException('Invalid encrypted envelope: data too short.');
    }
    final secretBox = SecretBox(
      encryptedData.sublist(28),
      nonce: encryptedData.sublist(0, 12),
      mac: Mac(encryptedData.sublist(12, 28)),
    );
    return Uint8List.fromList(await _aesGcm.decrypt(secretBox, secretKey: key));
  }
}

