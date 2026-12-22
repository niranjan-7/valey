import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/painting.dart';

/// One issuer in the bundled catalog. There are no phone numbers or logos on
/// purpose: bank logos are trademarks, and helplines go stale.
class CatalogBank {
  final String id;
  final String name;
  final String shortName;
  final int color;
  final List<String> networks;
  final bool top;

  const CatalogBank({
    required this.id,
    required this.name,
    required this.shortName,
    required this.color,
    required this.networks,
    required this.top,
  });

  factory CatalogBank.fromJson(Map<String, dynamic> j) => CatalogBank(
        id: j['id'] as String,
        name: j['name'] as String,
        shortName: j['short'] as String,
        color: _parseColor(j['color'] as String),
        networks: List<String>.from(j['networks'] as List),
        top: j['top'] as bool? ?? false,
      );

  static int _parseColor(String hex) => 0xFF000000 | int.parse(hex.replaceFirst('#', ''), radix: 16);

  /// Up to two initials, shown on the bank's colour in place of a logo.
  String get initials {
    final words = shortName.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final w = words.first;
      return w.length <= 3 ? w : w.substring(0, 2);
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  Color get colorValue => Color(color);
}

/// The offline issuer catalog, updated only through app releases.
class BankCatalog {
  final Map<String, List<CatalogBank>> _byRegion;
  const BankCatalog._(this._byRegion);

  static BankCatalog? _cached;

  static Future<BankCatalog> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final raw = await rootBundle.loadString('assets/banks/catalog.json');
    return _cached = BankCatalog.parse(raw);
  }

  factory BankCatalog.parse(String raw) {
    final regions = (jsonDecode(raw) as Map<String, dynamic>)['regions'] as Map<String, dynamic>;
    return BankCatalog._({
      for (final e in regions.entries)
        e.key: [for (final b in e.value as List) CatalogBank.fromJson(b as Map<String, dynamic>)],
    });
  }

  CatalogBank? byId(String? id) {
    if (id == null) return null;
    for (final list in _byRegion.values) {
      for (final b in list) {
        if (b.id == id) return b;
      }
    }
    return null;
  }

  /// Banks for a region: the top issuers first (in catalog order), then the
  /// rest alphabetically. A non-empty [query] filters by name.
  List<CatalogBank> forRegion(String regionName, {String query = ''}) {
    final all = List<CatalogBank>.of(_byRegion[regionName] ?? const []);
    final q = query.trim().toLowerCase();
    final shown = q.isEmpty
        ? all
        : all.where((b) => b.name.toLowerCase().contains(q) || b.shortName.toLowerCase().contains(q)).toList();
    final top = shown.where((b) => b.top).toList();
    final rest = shown.where((b) => !b.top).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [...top, ...rest];
  }
}
