import '../data/database/database_helper.dart';
import 'motion/valey_haptics.dart';
import 'security/auto_lock_guard.dart';

/// Per-device preferences: how long Valey waits before locking, and whether
/// taps buzz. They aren't secret, so they live in the plain settings table.
class AppPreferences {
  const AppPreferences._();

  static const autoLockKey = 'auto_lock_seconds';
  static const hapticsKey = 'haptics_enabled';

  /// The choices offered for the auto-lock delay, in seconds.
  static const autoLockChoices = [20, 60, 300];

  static Future<void> load([DatabaseHelper? db]) async {
    final helper = db ?? DatabaseHelper.instance;
    final secs = int.tryParse(await helper.getSetting(autoLockKey) ?? '');
    AutoLockGuard.configured =
        Duration(seconds: secs != null && autoLockChoices.contains(secs) ? secs : 20);
    ValeyHaptics.enabled = (await helper.getSetting(hapticsKey)) != 'false';
  }

  static Future<void> setAutoLock(int seconds) async {
    await DatabaseHelper.instance.setSetting(autoLockKey, '$seconds');
    AutoLockGuard.configured = Duration(seconds: seconds);
  }

  static Future<void> setHaptics(bool on) async {
    await DatabaseHelper.instance.setSetting(hapticsKey, '$on');
    ValeyHaptics.enabled = on;
  }
}
