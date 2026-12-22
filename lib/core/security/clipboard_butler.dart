import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Snapshot of an active timed sensitive clipboard copy scheduled for auto-wipe.
class ClipboardWipeState {
  final String label;
  final DateTime startedAt;
  final DateTime clearAt;
  final int timeoutSeconds;

  const ClipboardWipeState({
    required this.label,
    required this.startedAt,
    required this.clearAt,
    required this.timeoutSeconds,
  });
}

/// Copies secrets to the clipboard and wipes them again.
///
/// On Android the copy goes through a small native channel that:
/// * flags the clip as sensitive (`EXTRA_IS_SENSITIVE`), so Android 13+ hides
///   it in the copy preview and keyboards are asked not to keep it in their
///   clipboard history, and
/// * tags it as Valey's own, so it can be cleared later even while the app is
///   in the background, where Android won't let apps read the clipboard.
///
/// Elsewhere (tests, desktop) it falls back to the plain Flutter clipboard.
class ClipboardButler {
  ClipboardButler._();
  static final ClipboardButler instance = ClipboardButler._();

  static const MethodChannel _channel = MethodChannel('io.github.niranjan_7.valey/clipboard');

  /// Whether to use the native Android channel. Overridable for tests.
  @visibleForTesting
  static bool useNativeChannel = !kIsWeb && Platform.isAndroid;

  final ValueNotifier<ClipboardWipeState?> status = ValueNotifier(null);

  Timer? _wipeTimer;
  String? _lastCopiedSensitiveText;
  DateTime? _clearAt;

  DateTime? get clearAt => _clearAt;
  bool get hasActiveSensitiveClip => _wipeTimer != null && _wipeTimer!.isActive;

  /// Copies sensitive text (card number, CVV, password) and schedules an
  /// auto-clear in [timeoutSeconds].
  Future<void> copySensitive({
    required String text,
    String label = 'Secret',
    int timeoutSeconds = 30,
    void Function()? onCleared,
  }) async {
    _wipeTimer?.cancel();
    final now = DateTime.now();
    _lastCopiedSensitiveText = text;
    _clearAt = now.add(Duration(seconds: timeoutSeconds));

    status.value = ClipboardWipeState(
      label: label,
      startedAt: now,
      clearAt: _clearAt!,
      timeoutSeconds: timeoutSeconds,
    );

    var copied = false;
    if (useNativeChannel) {
      try {
        await _channel.invokeMethod<void>('copySensitive', {'text': text});
        copied = true;
        if (kDebugMode) debugPrint('Clipboard: copied via native sensitive channel');
      } on MissingPluginException {
        // Fall through to the plain clipboard.
      } on PlatformException {
        // Fall through to the plain clipboard.
      }
    }
    if (!copied) {
      if (kDebugMode) debugPrint('Clipboard: native channel unavailable, plain copy used');
      await Clipboard.setData(ClipboardData(text: text));
    }

    _wipeTimer = Timer(Duration(seconds: timeoutSeconds), () async {
      await clearIfUnchanged();
      onCleared?.call();
    });
  }

  /// Called when the app returns to the foreground: if the wipe was due
  /// while the app was asleep (timers don't always run in the background),
  /// do it now.
  Future<void> onAppResumed() async {
    final due = _clearAt;
    if (due != null && !DateTime.now().isBefore(due)) {
      await clearIfUnchanged();
    }
  }

  /// Clears the clipboard, but only if it still holds what Valey copied.
  Future<void> clearIfUnchanged() async {
    final target = _lastCopiedSensitiveText;
    _lastCopiedSensitiveText = null;
    _clearAt = null;
    _wipeTimer?.cancel();
    _wipeTimer = null;
    status.value = null;

    if (target == null) return;
    try {
      if (useNativeChannel) {
        // Native check: recognises Valey's own clip without reading its
        // text, so it works in the background and never wipes something
        // the user copied elsewhere.
        final cleared = await _channel.invokeMethod<bool>('clearIfMine');
        if (kDebugMode) debugPrint('Clipboard: clearIfMine -> $cleared');
        return;
      }
      final currentData = await Clipboard.getData(Clipboard.kTextPlain);
      if (currentData?.text == target) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      // Best-effort cleanup
    }
  }

  void dispose() {
    _wipeTimer?.cancel();
    status.dispose();
  }
}
