import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'lockout_policy.dart';

/// Reads the real clocks: on Android, the boot clock and boot counter from
/// the system (see `DeviceClock.kt`). Elsewhere, such as in tests, a
/// stopwatch started with the app stands in for the boot clock.
class PlatformDeviceClock implements DeviceClock {
  PlatformDeviceClock();

  static const MethodChannel _channel = MethodChannel('io.github.niranjan_7.valey/clock');
  static final Stopwatch _processClock = Stopwatch()..start();

  @override
  Future<ClockSnapshot> now() async {
    final wall = DateTime.now().millisecondsSinceEpoch;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final r = await _channel.invokeMapMethod<String, int>('snapshot');
        if (r != null) {
          return ClockSnapshot(wallMs: wall, elapsedMs: r['elapsed']!, boot: r['boot'] ?? -1);
        }
      } on MissingPluginException {
        // Fall through to the stopwatch.
      } on PlatformException {
        // Fall through to the stopwatch.
      }
    }
    return ClockSnapshot(wallMs: wall, elapsedMs: _processClock.elapsedMilliseconds, boot: -1);
  }
}
