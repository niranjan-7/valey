/// How long Valey may sit in the background before it locks itself.
///
/// The normal 20 seconds is short on purpose. But when the user deliberately
/// leaves Valey for a system screen, such as the file picker or the share
/// sheet, 20 seconds isn't enough to browse for a file, and locking would
/// throw their work away. [runExtended] gives those flows a longer, still
/// bounded, grace period.
class AutoLockGuard {
  const AutoLockGuard._();

  static const Duration normalGrace = Duration(seconds: 20);
  static const Duration extendedGrace = Duration(minutes: 3);

  /// The user's chosen normal grace (Security settings). Defaults to 20 s.
  static Duration configured = normalGrace;

  static int _holds = 0;

  /// The grace period that applies right now.
  static Duration get currentGrace => _holds > 0 ? (configured > extendedGrace ? configured : extendedGrace) : configured;

  /// Runs [action] (which opens a system screen) with the longer grace.
  /// Safe to nest, and always restores the normal grace afterwards.
  static Future<T> runExtended<T>(Future<T> Function() action) async {
    _holds++;
    try {
      return await action();
    } finally {
      _holds--;
    }
  }
}
