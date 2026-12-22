import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/format/duration_text.dart';
import 'package:valey/core/security/biometric_key_store.dart';
import 'package:valey/core/security/lockout_policy.dart';
import 'package:valey/core/security/vault_security_manager.dart';

class FakeBiometricKeyStore implements BiometricKeyStore {
  String? secret;
  @override
  Future<BiometricAvailability> availability() async => BiometricAvailability.available;
  @override
  Future<void> write(String s) async => secret = s;
  @override
  Future<String?> read() async => secret;
  @override
  Future<void> delete() async => secret = null;
}

/// A clock the test controls, like the phone's wall clock and boot clock.
class FakeClock implements DeviceClock {
  int wallMs = DateTime(2026, 11, 25, 12).millisecondsSinceEpoch;
  int elapsedMs = 5 * 60 * 1000;
  int boot = 7;

  @override
  Future<ClockSnapshot> now() async => ClockSnapshot(wallMs: wallMs, elapsedMs: elapsedMs, boot: boot);

  /// Real time passing: both clocks move.
  void pass(Duration d) {
    wallMs += d.inMilliseconds;
    elapsedMs += d.inMilliseconds;
  }

  /// The user changes the date: only the wall clock moves.
  void setDateForward(Duration d) => wallMs += d.inMilliseconds;
  void setDateBack(Duration d) => wallMs -= d.inMilliseconds;

  /// The phone restarts after being off for [off]: the boot clock starts over.
  void reboot({Duration off = const Duration(minutes: 1)}) {
    wallMs += off.inMilliseconds;
    elapsedMs = 20 * 1000;
    boot++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const goodPass = 'correct horse battery';
  const wrong = 'definitely not it';

  late FlutterSecureStorage storage;
  late FakeBiometricKeyStore bio;
  late FakeClock clock;

  VaultSecurityManager newManager() => VaultSecurityManager.forTesting(
        storage: storage,
        biometricStore: bio,
        clock: clock,
        newVaultIterations: 1000,
      );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    storage = const FlutterSecureStorage();
    bio = FakeBiometricKeyStore();
    clock = FakeClock();
  });

  /// A locked vault with [goodPass].
  Future<VaultSecurityManager> lockedVault() async {
    final m = newManager();
    await m.setupVault(goodPass);
    m.lock();
    return m;
  }

  Future<PasscodeAttempt> failOnce(VaultSecurityManager m) => m.attemptPasscodeUnlock(wrong);

  /// Uses up a whole batch of wrong tries; returns the last attempt.
  Future<PasscodeAttempt> failBatch(VaultSecurityManager m) async {
    late PasscodeAttempt last;
    for (var i = 0; i < LockoutPolicy.attemptsPerBatch; i++) {
      last = await failOnce(m);
    }
    return last;
  }

  group('the schedule', () {
    test('cooldowns grow after every 5 wrong passcodes', () {
      Duration? c(int n) => LockoutPolicy.cooldownAfter(n);
      expect(c(5), const Duration(hours: 1));
      expect(c(10), const Duration(hours: 3));
      expect(c(15), const Duration(hours: 6));
      expect(c(20), const Duration(hours: 12));
      expect(c(25), const Duration(hours: 24));
      expect(c(30), const Duration(hours: 48));
      expect(c(35), const Duration(hours: 96));
      expect(c(40), LockoutPolicy.maxCooldown); // 192 h, capped at 7 days
      expect(c(500), LockoutPolicy.maxCooldown);
    });

    test('no cooldown in between, and none before the first failure', () {
      for (final n in [0, 1, 2, 3, 4, 6, 7, 9, 11, 29, 31]) {
        expect(LockoutPolicy.cooldownAfter(n), isNull, reason: '$n');
      }
    });

    test('tries left, next cooldown and erase countdown', () {
      expect(LockoutPolicy.attemptsLeftInBatch(0), 5);
      expect(LockoutPolicy.attemptsLeftInBatch(3), 2);
      expect(LockoutPolicy.attemptsLeftInBatch(4), 1);
      expect(LockoutPolicy.attemptsLeftInBatch(5), 5);
      expect(LockoutPolicy.nextCooldown(1), const Duration(hours: 1));
      expect(LockoutPolicy.nextCooldown(7), const Duration(hours: 3));
      expect(LockoutPolicy.attemptsUntilWipe(26, wipeEnabled: true), 4);
      expect(LockoutPolicy.attemptsUntilWipe(26, wipeEnabled: false), isNull);
    });

    test('waits are written for people and always round up', () {
      expect(formatWait(const Duration(milliseconds: 100)), '1 s');
      expect(formatWait(const Duration(seconds: 45)), '45 s');
      expect(formatWait(const Duration(minutes: 12, seconds: 7)), '12 min 07 s');
      expect(formatWait(const Duration(hours: 1)), '1 h 00 min');
      expect(formatWait(const Duration(hours: 2, minutes: 5)), '2 h 05 min');
      expect(formatWait(const Duration(days: 2, hours: 4)), '2 d 4 h');
      expect(formatWait(const Duration(minutes: 59, seconds: 59, milliseconds: 200)), '1 h 00 min');
    });
  });

  group('timing that changing the date cannot shorten', () {
    LockoutRecord start() => LockoutRecord.start(const Duration(hours: 1), ClockSnapshot(wallMs: 1000000, elapsedMs: 500000, boot: 3));

    test('normal time passing counts down', () {
      final r = start();
      final later = ClockSnapshot(wallMs: 1000000 + 20 * 60000, elapsedMs: 500000 + 20 * 60000, boot: 3);
      expect(r.remaining(later), const Duration(minutes: 40));
    });

    test('moving the date forward in the same session changes nothing', () {
      final r = start();
      final tampered = ClockSnapshot(wallMs: 1000000 + 48 * 3600000, elapsedMs: 500000 + 60000, boot: 3);
      expect(r.remaining(tampered), const Duration(minutes: 59));
    });

    test('moving the date back never adds or removes time', () {
      final r = start();
      final tampered = ClockSnapshot(wallMs: 1000000 - 5 * 3600000, elapsedMs: 500000 + 10 * 60000, boot: 3);
      expect(r.remaining(tampered), const Duration(minutes: 50));
    });

    test('after a restart the wall clock is used, but never counted backwards', () {
      final r = start();
      final after = ClockSnapshot(wallMs: 1000000 + 30 * 60000, elapsedMs: 15000, boot: 4);
      expect(r.remaining(after), const Duration(minutes: 30));
      final dateSetBack = ClockSnapshot(wallMs: 1000000 - 2 * 3600000, elapsedMs: 15000, boot: 4);
      expect(r.remaining(dateSetBack), const Duration(hours: 1)); // full time stays
    });

    test('a finished cooldown reads as zero', () {
      final r = start();
      final done = ClockSnapshot(wallMs: 1000000 + 2 * 3600000, elapsedMs: 500000 + 2 * 3600000, boot: 3);
      expect(r.remaining(done), Duration.zero);
    });

    test('survives being stored and read back; damaged data reads as no cooldown', () {
      final r = start();
      final back = LockoutRecord.tryParse(r.toJson())!;
      expect(back.duration, r.duration);
      expect(back.boot, 3);
      expect(LockoutRecord.tryParse('not json'), isNull);
      expect(LockoutRecord.tryParse(null), isNull);
    });
  });

  group('wrong passcodes on a real vault', () {
    test('each wrong try says how many are left; the 5th starts a 1-hour wait', () async {
      final m = await lockedVault();
      for (final left in [4, 3, 2, 1]) {
        final a = await failOnce(m);
        expect(a.succeeded, isFalse);
        expect(a.attemptsLeft, left);
        expect(a.isLockedOut, isFalse);
        expect(a.nextCooldown, const Duration(hours: 1));
      }
      final fifth = await failOnce(m);
      expect(fifth.isLockedOut, isTrue);
      expect(fifth.lockedOutFor, const Duration(hours: 1));
      expect(fifth.attemptsLeft, 0);
      expect(await m.failedAttempts(), 5);
      expect(await m.lockoutRemaining(), const Duration(hours: 1));
    });

    test('during the wait even the right passcode is refused, and not counted', () async {
      final m = await lockedVault();
      await failBatch(m);
      final tryRight = await m.attemptPasscodeUnlock(goodPass);
      expect(tryRight.succeeded, isFalse);
      expect(tryRight.isLockedOut, isTrue);
      expect(tryRight.nextCooldown, isNull, reason: 'tells the screen it was rejected, not wrong');
      expect(m.isUnlocked, isFalse);
      expect(await m.failedAttempts(), 5);
    });

    test('the wait ends on time and the right passcode then works and resets everything', () async {
      final m = await lockedVault();
      await failBatch(m);
      clock.pass(const Duration(minutes: 59));
      expect((await m.attemptPasscodeUnlock(goodPass)).succeeded, isFalse);
      clock.pass(const Duration(minutes: 2));
      expect((await m.attemptPasscodeUnlock(goodPass)).succeeded, isTrue);
      expect(m.isUnlocked, isTrue);
      expect(await m.failedAttempts(), 0);
      expect(await m.lockoutRemaining(), Duration.zero);
    });

    test('the next batch brings a longer wait: 3 hours after 10 wrong tries', () async {
      final m = await lockedVault();
      await failBatch(m);
      clock.pass(const Duration(hours: 1, minutes: 1));
      final tenth = await failBatch(m);
      expect(tenth.lockedOutFor, const Duration(hours: 3));
      expect(await m.failedAttempts(), 10);
    });

    test('the counts and the wait survive restarting the app', () async {
      final m = await lockedVault();
      await failBatch(m);
      final restarted = newManager();
      expect(await restarted.failedAttempts(), 5);
      expect(await restarted.lockoutRemaining(), const Duration(hours: 1));
      expect((await restarted.attemptPasscodeUnlock(goodPass)).succeeded, isFalse);
    });

    test('changing the phone\'s date does not shorten the wait', () async {
      final m = await lockedVault();
      await failBatch(m);
      clock.setDateForward(const Duration(days: 3));
      clock.elapsedMs += 60 * 1000;
      expect(await m.lockoutRemaining(), greaterThan(const Duration(minutes: 58)));
      expect((await m.attemptPasscodeUnlock(goodPass)).succeeded, isFalse);
    });

    test('after a restart the wait still holds; setting the date back does not extend or shorten it', () async {
      final m = await lockedVault();
      await failBatch(m);
      clock.reboot(off: const Duration(minutes: 20));
      expect(await newManager().lockoutRemaining(), const Duration(minutes: 40));
      clock.setDateBack(const Duration(days: 2));
      expect(await newManager().lockoutRemaining(), const Duration(hours: 1));
    });

    test('changing the passcode also respects and counts the limits', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      for (var i = 0; i < LockoutPolicy.attemptsPerBatch; i++) {
        expect(await m.changePasscode(wrong, 'another good passcode'), isFalse);
      }
      expect(await m.lockoutRemaining(), const Duration(hours: 1));
      expect(await m.changePasscode(goodPass, 'another good passcode'), isFalse);
    });
  });

  group('other ways in during a wait', () {
    test('fingerprint unlock still works and resets the count', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      await m.enableBiometrics();
      m.lock();
      await failBatch(m);
      expect(await m.lockoutRemaining(), greaterThan(Duration.zero));

      await m.unlockWithBiometrics();
      expect(m.isUnlocked, isTrue);
      expect(await m.failedAttempts(), 0);
      expect(await m.lockoutRemaining(), Duration.zero);
    });

    test('the recovery code still works and resets the count', () async {
      final m = newManager();
      final code = await m.setupVault(goodPass);
      m.lock();
      await failBatch(m);
      expect(await m.lockoutRemaining(), greaterThan(Duration.zero));

      await newManager().recoverWithCode(code.phrase, 'a brand new passcode');
      final after = newManager();
      expect(await after.failedAttempts(), 0);
      expect(await after.lockoutRemaining(), Duration.zero);
    });
  });

  group('erase after 30 wrong passcodes', () {
    test('can only be switched on once a backup exists', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      expect(() => m.setWipeEnabled(true), throwsStateError);
      expect(await m.isWipeEnabled(), isFalse);

      m.hasBackup = () => true;
      await m.setWipeEnabled(true);
      expect(await m.isWipeEnabled(), isTrue);
      await m.setWipeEnabled(false);
      expect(await m.isWipeEnabled(), isFalse);
    });

    /// Fails 5 at a time, waiting out each cooldown, until just before try [n].
    Future<void> failUpTo(VaultSecurityManager m, int n) async {
      var done = 0;
      while (done < n) {
        await failOnce(m);
        done++;
        final cd = LockoutPolicy.cooldownAfter(done);
        if (cd != null) clock.pass(cd + const Duration(minutes: 1));
      }
    }

    test('warns as the limit gets close', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      m.hasBackup = () => true;
      await m.setWipeEnabled(true);
      m.lock();

      await failUpTo(m, 25);
      final a = await failOnce(m); // 26th
      expect(a.attemptsUntilWipe, 4);
      expect(a.wiped, isFalse);
    });

    test('erases keys, data hooks and fingerprint at the 30th wrong passcode', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      await m.enableBiometrics();
      m.hasBackup = () => true;
      await m.setWipeEnabled(true);
      var hookRan = false;
      m.wipeHooks.add(() async => hookRan = true);
      m.lock();

      await failUpTo(m, 29);
      final last = await failOnce(m);
      expect(last.wiped, isTrue);
      expect(hookRan, isTrue);
      expect(bio.secret, isNull);
      expect(await m.isVaultInitialized(), isFalse);
      expect(await m.failedAttempts(), 0);
      // Even the right passcode can't get in now: there's nothing left to unlock.
      expect((await m.attemptPasscodeUnlock(goodPass)).succeeded, isFalse);
      expect(m.isUnlocked, isFalse);
    });

    test('a failing data hook never stops the key erase', () async {
      final m = newManager();
      await m.setupVault(goodPass);
      m.hasBackup = () => true;
      await m.setWipeEnabled(true);
      m.wipeHooks.add(() async => throw StateError('disk error'));
      var secondRan = false;
      m.wipeHooks.add(() async => secondRan = true);
      await m.wipeVault();
      expect(await m.isVaultInitialized(), isFalse);
      expect(secondRan, isTrue);
    });

    test('with erase off, the 30th wrong passcode just starts a 48-hour wait', () async {
      final m = await lockedVault();
      await failUpTo(m, 29);
      final thirtieth = await failOnce(m);
      expect(thirtieth.wiped, isFalse);
      expect(thirtieth.lockedOutFor, const Duration(hours: 48));
      expect(await m.isVaultInitialized(), isTrue);
    });
  });
}
