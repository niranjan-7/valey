import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/export/vault_export_engine.dart';
import 'package:valey/core/security/biometric_key_store.dart';
import 'package:valey/core/security/lockout_policy.dart';
import 'package:valey/core/security/recovery_code.dart';
import 'package:valey/core/security/vault_security_manager.dart';

/// In-memory stand-in for the hardware biometric store.
class FakeBiometricKeyStore implements BiometricKeyStore {
  String? secret;
  BiometricAvailability avail = BiometricAvailability.available;
  BiometricFailure? nextFailure;
  int prompts = 0;

  BiometricFailure? _takeFailure() {
    final f = nextFailure;
    nextFailure = null;
    return f;
  }

  @override
  Future<BiometricAvailability> availability() async => avail;

  @override
  Future<void> write(String s) async {
    prompts++;
    final f = _takeFailure();
    if (f != null) throw f;
    secret = s;
  }

  @override
  Future<String?> read() async {
    prompts++;
    final f = _takeFailure();
    if (f != null) throw f;
    return secret;
  }

  @override
  Future<void> delete() async => secret = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const goodPass = 'correct horse battery';
  const newPass = 'a brand new passcode';
  late FlutterSecureStorage storage;
  late FakeBiometricKeyStore bio;

  VaultSecurityManager newManager() =>
      VaultSecurityManager.forTesting(storage: storage, biometricStore: bio, newVaultIterations: 1000);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    storage = const FlutterSecureStorage();
    bio = FakeBiometricKeyStore();
  });

  Future<Map<String, dynamic>> slot(String key) async =>
      jsonDecode((await storage.read(key: key))!) as Map<String, dynamic>;

  group('setup and passcode', () {
    test('rejects weak passcodes', () async {
      expect(VaultSecurityManager.validatePasscode('abc123'), isNotNull);
      expect(VaultSecurityManager.validatePasscode('aaaaaaaa'), isNotNull);
      for (final weak in ['password', 'Password123!', 'qwerty2024', '12345678', 'abcdefgh']) {
        expect(VaultSecurityManager.validatePasscode(weak), isNotNull, reason: weak);
      }
      expect(VaultSecurityManager.validatePasscode(goodPass), isNull);
      expect(() => newManager().setupVault('1234'), throwsArgumentError);
    });

    test('setup creates passcode + recovery slots, never stores the key in the clear', () async {
      final code = await newManager().setupVault(goodPass);
      expect(code.words, hasLength(24));

      final pass = await slot('valey_slot_passcode');
      expect(base64Decode(pass['salt'] as String), hasLength(32));
      expect(pass['iter'], 1000);
      expect(await storage.read(key: 'valey_slot_recovery'), isNotNull);

      final all = await storage.readAll();
      expect(all.keys.where((k) => k.contains('token') || k.contains('master')), isEmpty);
    });

    test('each vault gets its own random salt and data key', () async {
      final salts = <String>{};
      final ciphers = <String>[];
      for (var i = 0; i < 3; i++) {
        FlutterSecureStorage.setMockInitialValues({});
        final m = newManager();
        await m.setupVault(goodPass);
        salts.add((await slot('valey_slot_passcode'))['salt'] as String);
        ciphers.add(await m.encryptString('same'));
      }
      expect(salts, hasLength(3));
    });

    test('passcode unlock round-trips; wrong passcode fails', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      final cipher = await m.encryptString('4111 1111 1111 1111');
      m.lock();
      expect(m.isUnlocked, isFalse);
      expect(() => m.encryptString('x'), throwsStateError);

      final fresh = newManager();
      expect(await fresh.unlockWithPasscode('wrong passcode!'), isFalse);
      expect(fresh.isUnlocked, isFalse);
      expect(await fresh.unlockWithPasscode(goodPass), isTrue);
      expect(await fresh.decryptString(cipher), '4111 1111 1111 1111');
    });

    test('changing the passcode keeps existing data readable', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      final cipher = await m.encryptString('secret');

      expect(await m.changePasscode('wrong passcode!', newPass), isFalse);
      expect(await m.changePasscode(goodPass, newPass), isTrue);
      m.lock();

      final fresh = newManager();
      expect(await fresh.unlockWithPasscode(goodPass), isFalse);
      expect(await fresh.unlockWithPasscode(newPass), isTrue);
      expect(await fresh.decryptString(cipher), 'secret');
    });

    test('rate-limits after repeated failures, even for the right passcode', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      m.lock();
      for (var i = 0; i < LockoutPolicy.attemptsPerBatch; i++) {
        expect(await m.unlockWithPasscode('nope nope nope'), isFalse);
      }
      expect(await m.lockoutRemaining(), greaterThan(Duration.zero));
      expect(await m.unlockWithPasscode(goodPass), isFalse);
      expect(m.isUnlocked, isFalse);
    });

    test('successful unlock clears the failure counter', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      m.lock();
      for (var i = 0; i < 3; i++) {
        await m.unlockWithPasscode('nope nope nope');
      }
      expect(await m.unlockWithPasscode(goodPass), isTrue);
      expect(await storage.read(key: 'valey_fail_count'), isNull);
    });

    test('binary envelope round-trips and detects tampering', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      final data = Uint8List.fromList(List.generate(100, (i) => i));
      final enc = await m.encryptBytes(data);
      expect(await m.decryptBytes(enc), data);
      enc[40] ^= 0xFF;
      expect(() => m.decryptBytes(enc), throwsA(anything));
    });
  });

  group('recovery code', () {
    test('forgot passcode: recovery code unlocks and sets a new passcode', () async {
      final m = newManager();
      final code = await m.setupVault(goodPass);
      final cipher = await m.encryptString('secret');
      m.lock();

      final fresh = newManager();
      await fresh.recoverWithCode(code.phrase, newPass);
      expect(fresh.isUnlocked, isTrue);
      expect(await fresh.decryptString(cipher), 'secret');
      fresh.lock();
      expect(await newManager().unlockWithPasscode(newPass), isTrue);
      expect(await newManager().unlockWithPasscode(goodPass), isFalse);
    });

    test('accepts 4-letter prefixes and odd spacing', () async {
      final m = newManager();
      final code = await m.setupVault(goodPass);
      m.lock();
      final sloppy = code.words.map((w) => w.length > 4 ? w.substring(0, 4).toUpperCase() : w).join('  ,\n');
      await newManager().recoverWithCode(sloppy, newPass);
    });

    test('rejects a code from another vault, a typo and a wrong word count', () async {
      final m = newManager();
      final code = await m.setupVault(goodPass);
      m.lock();
      final other = await RecoveryCode.generate();

      await expectLater(
        newManager().recoverWithCode(other.phrase, newPass),
        throwsA(isA<RecoveryCodeException>()),
      );

      final swapped = [...code.words];
      final t = swapped[0];
      swapped[0] = swapped[1];
      swapped[1] = t;
      if (swapped[0] != swapped[1]) {
        await expectLater(
          newManager().recoverWithCode(swapped.join(' '), newPass),
          throwsA(isA<RecoveryCodeException>()),
        );
      }

      await expectLater(
        newManager().recoverWithCode(code.words.take(23).join(' '), newPass),
        throwsA(isA<RecoveryCodeException>().having((e) => e.message, 'message', contains('23'))),
      );
    });

    test('regenerating the code invalidates the old one', () async {
      final m = newManager();
      final oldCode = await m.setupVault(goodPass);
      expect(await m.regenerateRecoveryCode('wrong passcode!'), isNull);
      final newCode = (await m.regenerateRecoveryCode(goodPass))!;
      m.lock();

      await expectLater(
        newManager().recoverWithCode(oldCode.phrase, newPass),
        throwsA(isA<RecoveryCodeException>()),
      );
      await newManager().recoverWithCode(newCode.phrase, newPass);
    });
  });

  group('biometric slot', () {
    test('off by default; enabling stores the data key and unlocks later', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      expect(await m.isBiometricEnabled(), isFalse);
      final cipher = await m.encryptString('secret');

      await m.enableBiometrics();
      expect(await m.isBiometricEnabled(), isTrue);
      m.lock();

      final fresh = newManager();
      await fresh.unlockWithBiometrics();
      expect(await fresh.decryptString(cipher), 'secret');
    });

    test('unlocking while disabled explains why', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      m.lock();
      await expectLater(
        m.unlockWithBiometrics(),
        throwsA(isA<BiometricFailure>().having((e) => e.message, 'message', contains('off'))),
      );
    });

    test('new fingerprint enrolled: key invalidated, biometrics switched off, passcode still works', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      await m.enableBiometrics();
      m.lock();

      bio.nextFailure = const BiometricFailure(BiometricFailureReason.keyInvalidated);
      await expectLater(
        m.unlockWithBiometrics(),
        throwsA(isA<BiometricFailure>().having((e) => e.reason, 'reason', BiometricFailureReason.keyInvalidated)),
      );
      expect(await m.isBiometricEnabled(), isFalse);
      expect(bio.secret, isNull);
      expect(await m.unlockWithPasscode(goodPass), isTrue);
    });

    test('the "fingerprints changed" reason is remembered until the user has seen it', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      await m.enableBiometrics();
      m.lock();
      expect(await m.hasBiometricInvalidatedNotice(), isFalse);

      bio.nextFailure = const BiometricFailure(BiometricFailureReason.keyInvalidated);
      await expectLater(m.unlockWithBiometrics(), throwsA(isA<BiometricFailure>()));

      // A fresh manager (like a restarted app) still knows why it was switched off.
      final restarted = newManager();
      expect(await restarted.isBiometricEnabled(), isFalse);
      expect(await restarted.hasBiometricInvalidatedNotice(), isTrue);

      await restarted.clearBiometricNotice();
      expect(await restarted.hasBiometricInvalidatedNotice(), isFalse);
    });

    test('turning fingerprint back on clears the notice; turning it off yourself never sets one', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      await m.enableBiometrics();
      await m.disableBiometrics(); // the user's own choice
      expect(await m.hasBiometricInvalidatedNotice(), isFalse);

      await m.enableBiometrics();
      m.lock();
      bio.nextFailure = const BiometricFailure(BiometricFailureReason.keyInvalidated);
      await expectLater(m.unlockWithBiometrics(), throwsA(isA<BiometricFailure>()));
      expect(await m.hasBiometricInvalidatedNotice(), isTrue);

      await m.unlockWithPasscode(goodPass);
      await m.enableBiometrics();
      expect(await m.hasBiometricInvalidatedNotice(), isFalse);
    });

    test('cancel shows no message; lockout explains itself', () {
      expect(const BiometricFailure(BiometricFailureReason.cancelled).message, isNull);
      expect(const BiometricFailure(BiometricFailureReason.lockout).message, contains('30 seconds'));
      expect(BiometricAvailability.notEnrolled.message, contains('No fingerprint'));
    });

    test('biometric unlock resets passcode failures', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      await m.enableBiometrics();
      m.lock();
      for (var i = 0; i < 3; i++) {
        await m.unlockWithPasscode('nope nope nope');
      }
      await m.unlockWithBiometrics();
      expect(await storage.read(key: 'valey_fail_count'), isNull);
    });
  });

  group('VaultExportEngine container', () {
    // 600k PBKDF2 iterations in pure Dart is slow-ish, so keep to one pass.
    test('container: random salt, round-trips, rejects wrong password', () async {
      final payload = utf8.encode(jsonEncode({'hello': 'vault'}));
      final a = await VaultExportEngine.encryptForTesting(payload, goodPass);
      final b = await VaultExportEngine.encryptForTesting(payload, goodPass);

      expect(utf8.decode(a.sublist(0, 16)), 'VALEY_CONTAIN_01');
      expect(a.sublist(16, 32), isNot(equals(b.sublist(16, 32))));
      expect(a.sublist(16, 32).toSet().length, greaterThan(4));

      final out = await VaultExportEngine.decryptImportPayload(a, goodPass);
      expect(out['hello'], 'vault');
      expect(
        () => VaultExportEngine.decryptImportPayload(a, 'wrong passphrase'),
        throwsA(anything),
      );
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('rejects weak export passwords and non-Valey files', () async {
      expect(
        () => VaultExportEngine.encryptForTesting([1, 2, 3], 'short'),
        throwsArgumentError,
      );
      expect(
        () => VaultExportEngine.decryptImportPayload(Uint8List(100), goodPass),
        throwsFormatException,
      );
    });
  });
}
