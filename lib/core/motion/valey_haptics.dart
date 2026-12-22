import 'package:flutter/services.dart';

/// All haptic feedback goes through here, so the feel is consistent and can
/// be switched off in one place later.
class ValeyHaptics {
  static bool enabled = true;

  /// A tab or chip changing.
  static void select() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// A light confirmation, such as a copy.
  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// A reveal or a saved change.
  static void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  /// A denied or destructive moment.
  static void heavy() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}
