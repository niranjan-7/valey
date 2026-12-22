import 'package:flutter/material.dart';

/// Colours, spacing and timings used across the app, in one place.
class ValeyColors {
  static const background = Color(0xFF090D16);
  static const surface = Color(0xFF131D31);
  static const bar = Color(0xFF0F172A);
  static const accent = Color(0xFF38BDF8);
  static const hairline = Colors.white10;
}

class ValeySpacing {
  static const xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 24.0;
}

/// Standard animation timings, so the app moves at one consistent pace.
class ValeyDurations {
  static const quick = Duration(milliseconds: 150);
  static const standard = Duration(milliseconds: 250);
  static const slow = Duration(milliseconds: 400);
}

ThemeData buildValeyTheme() {
  const scheme = ColorScheme.dark(
    primary: ValeyColors.accent,
    surface: ValeyColors.surface,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: ValeyColors.background,
    primaryColor: ValeyColors.accent,
    colorScheme: scheme,
    // Android 14+ predictive back (peek at the previous screen while swiping);
    // older versions get the standard Material transition.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
    }),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: ValeyColors.accent),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: ValeyColors.bar,
      surfaceTintColor: Colors.transparent,
      indicatorColor: ValeyColors.accent.withValues(alpha: 0.16),
      height: 66,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? ValeyColors.accent : Colors.white54,
          )),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? ValeyColors.accent : Colors.white54,
          )),
    ),
  );
}
