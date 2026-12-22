import 'package:flutter/material.dart';

class CardPalette {
  final Color primary;
  final Color accent;
  final Color glow;
  final Color foil;
  final Color textColor;
  final bool isDark;

  const CardPalette({
    required this.primary,
    required this.accent,
    required this.glow,
    required this.foil,
    required this.textColor,
    required this.isDark,
  });
}

class CardColorEngine {
  /// Calculates optimal card typography and gradient nodes based on primary & accent colors
  static CardPalette derivePalette(Color primary, Color accent) {
    // Calculate luminance
    final luminance = primary.computeLuminance();
    final isDark = luminance < 0.5;

    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final glow = accent.withValues(alpha: 0.28);
    
    // Choose metallic foil tone based on accent hue
    final hsl = HSLColor.fromColor(accent);
    Color foil;
    if (hsl.hue >= 35 && hsl.hue <= 55) {
      // Gold range
      foil = const Color(0xFFFFD700);
    } else if (hsl.saturation < 0.15) {
      // Silver / Platinum / Titanium range
      foil = const Color(0xFFE2E8F0);
    } else {
      foil = accent;
    }

    return CardPalette(
      primary: primary,
      accent: accent,
      glow: glow,
      foil: foil,
      textColor: textColor,
      isDark: isDark,
    );
  }

  /// Curated luxury presets matching popular real-world cards
  static const Map<String, List<Color>> cardBrandPresets = {
    'Amex Gold': [Color(0xFF856514), Color(0xFFFBBF24)],
    'Amex Platinum': [Color(0xFF334155), Color(0xFFCBD5E1)],
    'Chase Sapphire': [Color(0xFF0A2540), Color(0xFF38BDF8)],
    'Apple Card Titanium': [Color(0xFFE2E8F0), Color(0xFF94A3B8)],
    'HDFC Regalia Gold': [Color(0xFF1E293B), Color(0xFF8A6A2E)],
    'HDFC Infinia Metal': [Color(0xFF0B0F1A), Color(0xFF6B6455)],
    'ICICI Amazon Pay': [Color(0xFF0B0B0D), Color(0xFF4B5563)],
    'SBI Cashback': [Color(0xFF0284C7), Color(0xFF0D9488)],
    'Axis Magnus': [Color(0xFF831843), Color(0xFFF43F5E)],
    'Obsidian Black Metal': [Color(0xFF050505), Color(0xFF475569)],
    'Emerald Green': [Color(0xFF064E3B), Color(0xFF10B981)],
  };
}
