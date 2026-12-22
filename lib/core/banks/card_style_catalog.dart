import 'dart:convert';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../../data/models/card_item.dart';

/// How a well-known card looks: its two colours and network. Approximate on
/// purpose: hand-picked colours, no logos or artwork, so nothing here is
/// someone else's trademark artwork.
class CardStyle {
  const CardStyle({
    required this.bankId,
    required this.name,
    required this.primary,
    required this.accent,
    required this.network,
  });

  final String bankId;
  final String name;
  final Color primary;
  final Color accent;
  final CardNetwork network;

  factory CardStyle.fromJson(Map<String, dynamic> j) => CardStyle(
        bankId: j['bank'] as String,
        name: j['name'] as String,
        primary: _color(j['primary'] as String),
        accent: _color(j['accent'] as String),
        network: CardNetwork.values.firstWhere(
          (n) => n.name == j['network'],
          orElse: () => CardNetwork.visa,
        ),
      );

  static Color _color(String hex) => Color(0xFF000000 | int.parse(hex.replaceFirst('#', ''), radix: 16));
}

/// The bundled, offline list of card looks, grouped by bank catalog id.
class CardStyleCatalog {
  const CardStyleCatalog._(this._styles);
  final List<CardStyle> _styles;

  static CardStyleCatalog? _cached;

  static Future<CardStyleCatalog> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    return _cached = CardStyleCatalog.parse(await rootBundle.loadString('assets/cards/card_styles.json'));
  }

  factory CardStyleCatalog.parse(String raw) {
    final list = (jsonDecode(raw) as Map<String, dynamic>)['styles'] as List;
    return CardStyleCatalog._([for (final s in list) CardStyle.fromJson(s as Map<String, dynamic>)]);
  }

  /// The styles for one bank, in catalog order. Empty for an unknown bank.
  List<CardStyle> forBank(String? bankId) =>
      bankId == null ? const [] : _styles.where((s) => s.bankId == bankId).toList();

  int get length => _styles.length;
}
