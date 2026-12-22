import 'dart:convert';

/// The failed-passcode schedule.
///
/// Wrong passcodes are counted in batches of [attemptsPerBatch]. When a batch
/// is used up, a cooldown starts and grows each time:
///
/// | wrong passcodes so far | cooldown that starts |
/// |------------------------|----------------------|
/// | 5   | 1 hour  |
/// | 10  | 3 hours |
/// | 15  | 6 hours |
/// | 20  | 12 hours |
/// | 25  | 24 hours |
/// | 30  | erase the vault if the user turned that on, otherwise 48 hours |
/// | 35, 40, ... | 96 hours, then doubling, never more than 7 days |
///
/// Any successful unlock (passcode or fingerprint) resets the count.
class LockoutPolicy {
  const LockoutPolicy._();

  static const int attemptsPerBatch = 5;

  /// Total wrong passcodes at which the vault is erased, if that's switched on.
  static const int wipeAtFailures = 30;

  static const Duration maxCooldown = Duration(days: 7);

  static const List<Duration> _firstTiers = [
    Duration(hours: 1),
    Duration(hours: 3),
    Duration(hours: 6),
    Duration(hours: 12),
    Duration(hours: 24),
  ];

  /// The cooldown that starts right after the [failures]-th wrong passcode,
  /// or null if this failure doesn't end a batch.
  static Duration? cooldownAfter(int failures) {
    if (failures <= 0 || failures % attemptsPerBatch != 0) return null;
    final batch = failures ~/ attemptsPerBatch; // 1 for the first batch
    if (batch <= _firstTiers.length) return _firstTiers[batch - 1];
    // 48h at batch 6, then doubling: 96h, 192h (capped), ...
    final hours = 24 * (1 << (batch - _firstTiers.length).clamp(1, 20));
    final d = Duration(hours: hours);
    return d > maxCooldown ? maxCooldown : d;
  }

  /// Wrong attempts left before the next cooldown starts.
  static int attemptsLeftInBatch(int failures) => attemptsPerBatch - (failures % attemptsPerBatch);

  /// The cooldown the user would face if they used up the current batch.
  static Duration nextCooldown(int failures) {
    final boundary = failures + attemptsLeftInBatch(failures);
    return cooldownAfter(boundary)!;
  }

  /// Wrong attempts left before the vault is erased, or null if wipe is off
  /// or there's no such countdown yet.
  static int? attemptsUntilWipe(int failures, {required bool wipeEnabled}) {
    if (!wipeEnabled) return null;
    final left = wipeAtFailures - failures;
    return left > 0 ? left : 0;
  }
}

/// A reading of the phone's clocks.
class ClockSnapshot {
  const ClockSnapshot({required this.wallMs, required this.elapsedMs, required this.boot});

  /// Wall-clock time (`DateTime.now()`). The user can change this.
  final int wallMs;

  /// Time since the phone booted. The user can't change this, and it
  /// keeps counting while the screen is off, but it starts again after a restart.
  final int elapsedMs;

  /// A number that changes each time the phone restarts, or -1 if unknown.
  final int boot;
}

/// Reads [ClockSnapshot]s. Replaceable in tests.
abstract class DeviceClock {
  Future<ClockSnapshot> now();
}

/// A cooldown in progress, stored with the clock readings it needs to be
/// timed in a way changing the phone's date can't shorten.
class LockoutRecord {
  const LockoutRecord({
    required this.duration,
    required this.lockedAtWallMs,
    required this.lockedAtElapsedMs,
    required this.boot,
  });

  final Duration duration;
  final int lockedAtWallMs;
  final int lockedAtElapsedMs;
  final int boot;

  factory LockoutRecord.start(Duration duration, ClockSnapshot now) => LockoutRecord(
        duration: duration,
        lockedAtWallMs: now.wallMs,
        lockedAtElapsedMs: now.elapsedMs,
        boot: now.boot,
      );

  /// How much of the cooldown is left at [now].
  ///
  /// * Same boot: only the boot clock counts, so moving the date forward
  ///   doesn't help.
  /// * After a restart the boot clock starts over, so the wall clock is the
  ///   only thing left to go by. It's never allowed to count backwards:
  ///   moving the date back keeps the full cooldown.
  /// * If the boot number isn't known, take the smaller of the two readings.
  Duration remaining(ClockSnapshot now) {
    final monotonicOk = now.elapsedMs >= lockedAtElapsedMs;
    final monotonicPassed = now.elapsedMs - lockedAtElapsedMs;
    final wallPassed = now.wallMs - lockedAtWallMs;

    final int passedMs;
    if (boot != -1 && now.boot == boot && monotonicOk) {
      passedMs = monotonicPassed;
    } else if (boot == -1 && monotonicOk) {
      passedMs = wallPassed < monotonicPassed ? wallPassed : monotonicPassed;
    } else {
      passedMs = wallPassed;
    }
    final left = duration.inMilliseconds - (passedMs < 0 ? 0 : passedMs);
    return left <= 0 ? Duration.zero : Duration(milliseconds: left);
  }

  String toJson() => jsonEncode({
        'dur': duration.inMilliseconds,
        'wall': lockedAtWallMs,
        'elapsed': lockedAtElapsedMs,
        'boot': boot,
      });

  /// Null if [raw] is missing or damaged.
  static LockoutRecord? tryParse(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return LockoutRecord(
        duration: Duration(milliseconds: m['dur'] as int),
        lockedAtWallMs: m['wall'] as int,
        lockedAtElapsedMs: m['elapsed'] as int,
        boot: m['boot'] as int,
      );
    } catch (_) {
      return null;
    }
  }
}
