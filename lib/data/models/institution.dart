import 'package:uuid/uuid.dart';

class Institution {
  final String id;
  /// Links to an entry in the bundled bank catalog (Phase 8); null for custom banks.
  final String? catalogId;
  final String name;
  final String countryCode;
  final int primaryColor;
  final int accentColor;
  final String? customerId;
  final String? phoneBankingPin;
  final String? supportPhone;
  final String? portalUrl;
  final DateTime createdAt;

  Institution({
    String? id,
    this.catalogId,
    required this.name,
    this.countryCode = 'IN',
    this.primaryColor = 0xFF1E3A8A, // Default navy
    this.accentColor = 0xFF3B82F6,  // Default royal blue
    this.customerId,
    this.phoneBankingPin,
    this.supportPhone,
    this.portalUrl,
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'catalog_id': catalogId,
      'name': name,
      'country_code': countryCode,
      'primary_color': primaryColor,
      'accent_color': accentColor,
      'customer_id': customerId,
      'phone_banking_pin': phoneBankingPin,
      'support_phone': supportPhone,
      'portal_url': portalUrl,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Institution.fromMap(Map<String, dynamic> map) {
    return Institution(
      id: map['id'] as String,
      catalogId: map['catalog_id'] as String?,
      name: map['name'] as String,
      countryCode: map['country_code'] as String? ?? 'IN',
      primaryColor: map['primary_color'] as int? ?? 0xFF1E3A8A,
      accentColor: map['accent_color'] as int? ?? 0xFF3B82F6,
      customerId: map['customer_id'] as String?,
      phoneBankingPin: map['phone_banking_pin'] as String?,
      supportPhone: map['support_phone'] as String?,
      portalUrl: map['portal_url'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
