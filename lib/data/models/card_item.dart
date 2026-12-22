import 'package:uuid/uuid.dart';

enum CardType { credit, debit, gift, forex, other }
enum CardNetwork { visa, mastercard, amex, rupay, discover, diners, other }

class CardItem {
  final String id;
  final String? institutionId; // Linked bank or null if standalone/gift
  final String cardLabel;
  final CardType cardType;
  final CardNetwork network;
  final String cardNumber;
  final String cardholderName;
  final int expiryMonth; // 1 - 12
  final int expiryYear;  // 2-digit or 4-digit (e.g. 2028)
  final String cvv;
  final String? atmPin;
  final bool isLifetimeFree;
  final bool isPinned;
  /// Comma-separated labels the user chose, e.g. "travel, lounge".
  final String tags;
  /// Card-block helpline for a card with no bank; otherwise the bank's is used.
  final String? helpline;
  final int primaryColor;
  final int accentColor;
  final int glowColor;
  final DateTime createdAt;

  CardItem({
    String? id,
    this.institutionId,
    required this.cardLabel,
    this.cardType = CardType.credit,
    this.network = CardNetwork.visa,
    required this.cardNumber,
    this.cardholderName = '',
    required this.expiryMonth,
    required this.expiryYear,
    required this.cvv,
    this.atmPin,
    this.isLifetimeFree = false,
    this.isPinned = false,
    this.tags = '',
    this.helpline,
    this.primaryColor = 0xFF0F172A, // Slate 900
    this.accentColor = 0xFF38BDF8,  // Sky 400
    this.glowColor = 0x3338BDF8,    // 20% Sky tint glow
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  List<String> get tagList => tags
      .split(',')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList();

  CardItem withInstitution(String? institution) => CardItem(
        id: id,
        institutionId: institution,
        cardLabel: cardLabel,
        cardType: cardType,
        network: network,
        cardNumber: cardNumber,
        cardholderName: cardholderName,
        expiryMonth: expiryMonth,
        expiryYear: expiryYear,
        cvv: cvv,
        atmPin: atmPin,
        isLifetimeFree: isLifetimeFree,
        isPinned: isPinned,
        tags: tags,
        helpline: helpline,
        primaryColor: primaryColor,
        accentColor: accentColor,
        glowColor: glowColor,
        createdAt: createdAt,
      );

  CardItem withHelpline(String? number) => CardItem(
        id: id,
        institutionId: institutionId,
        cardLabel: cardLabel,
        cardType: cardType,
        network: network,
        cardNumber: cardNumber,
        cardholderName: cardholderName,
        expiryMonth: expiryMonth,
        expiryYear: expiryYear,
        cvv: cvv,
        atmPin: atmPin,
        isLifetimeFree: isLifetimeFree,
        isPinned: isPinned,
        tags: tags,
        helpline: number,
        primaryColor: primaryColor,
        accentColor: accentColor,
        glowColor: glowColor,
        createdAt: createdAt,
      );

  CardItem withTagsAndHelpline(String newTags, String? newHelpline) => CardItem(
        id: id,
        institutionId: institutionId,
        cardLabel: cardLabel,
        cardType: cardType,
        network: network,
        cardNumber: cardNumber,
        cardholderName: cardholderName,
        expiryMonth: expiryMonth,
        expiryYear: expiryYear,
        cvv: cvv,
        atmPin: atmPin,
        isLifetimeFree: isLifetimeFree,
        isPinned: isPinned,
        tags: newTags,
        helpline: newHelpline,
        primaryColor: primaryColor,
        accentColor: accentColor,
        glowColor: glowColor,
        createdAt: createdAt,
      );

  CardItem copyWithPinned(bool pinned) => CardItem(
        id: id,
        institutionId: institutionId,
        cardLabel: cardLabel,
        cardType: cardType,
        network: network,
        cardNumber: cardNumber,
        cardholderName: cardholderName,
        expiryMonth: expiryMonth,
        expiryYear: expiryYear,
        cvv: cvv,
        atmPin: atmPin,
        isLifetimeFree: isLifetimeFree,
        isPinned: pinned,
        tags: tags,
        helpline: helpline,
        primaryColor: primaryColor,
        accentColor: accentColor,
        glowColor: glowColor,
        createdAt: createdAt,
      );

  String get lastFourDigits {
    final clean = cardNumber.replaceAll(RegExp(r'\s+'), '');
    if (clean.length < 4) return clean;
    return clean.substring(clean.length - 4);
  }

  String get maskedCardNumber {
    final clean = cardNumber.replaceAll(RegExp(r'\s+'), '');
    if (clean.length < 4) return clean;
    final lastFour = lastFourDigits;
    if (clean.length == 15) {
      // Amex format: **** ****** *1234
      return '•••• •••••• •$lastFour';
    }
    return '•••• •••• •••• $lastFour';
  }

  String get formattedExpiry {
    final m = expiryMonth.toString().padLeft(2, '0');
    final y = (expiryYear > 2000 ? expiryYear % 100 : expiryYear).toString().padLeft(2, '0');
    return '$m/$y';
  }

  DateTime get expiryDate {
    final fullYear = expiryYear < 100 ? 2000 + expiryYear : expiryYear;
    // Card expires at the end of the specified month
    return DateTime(fullYear, expiryMonth + 1, 0, 23, 59, 59);
  }

  int get daysUntilExpiry {
    final diff = expiryDate.difference(DateTime.now()).inDays;
    return diff;
  }

  bool get isExpired => daysUntilExpiry < 0;
  bool get isCriticalExpiry => daysUntilExpiry >= 0 && daysUntilExpiry <= 30;
  bool get isUpcomingExpiry => daysUntilExpiry > 30 && daysUntilExpiry <= 90;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'institution_id': institutionId,
      'card_label': cardLabel,
      'card_type': cardType.name,
      'network': network.name,
      'card_number': cardNumber,
      'cardholder_name': cardholderName,
      'expiry_month': expiryMonth,
      'expiry_year': expiryYear,
      'cvv': cvv,
      'atm_pin': atmPin,
      'is_lifetime_free': isLifetimeFree ? 1 : 0,
      'is_pinned': isPinned ? 1 : 0,
      'tags': tags,
      'helpline': helpline,
      'primary_color': primaryColor,
      'accent_color': accentColor,
      'glow_color': glowColor,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory CardItem.fromMap(Map<String, dynamic> map) {
    return CardItem(
      id: map['id'] as String,
      institutionId: map['institution_id'] as String?,
      cardLabel: map['card_label'] as String,
      cardType: CardType.values.firstWhere(
        (e) => e.name == map['card_type'],
        orElse: () => CardType.credit,
      ),
      network: CardNetwork.values.firstWhere(
        (e) => e.name == map['network'],
        orElse: () => CardNetwork.visa,
      ),
      cardNumber: map['card_number'] as String,
      cardholderName: map['cardholder_name'] as String? ?? '',
      expiryMonth: map['expiry_month'] as int,
      expiryYear: map['expiry_year'] as int,
      cvv: map['cvv'] as String,
      atmPin: map['atm_pin'] as String?,
      isLifetimeFree: (map['is_lifetime_free'] as int? ?? 0) == 1,
      isPinned: (map['is_pinned'] as int? ?? 0) == 1,
      tags: map['tags'] as String? ?? '',
      helpline: map['helpline'] as String?,
      primaryColor: map['primary_color'] as int? ?? 0xFF0F172A,
      accentColor: map['accent_color'] as int? ?? 0xFF38BDF8,
      glowColor: map['glow_color'] as int? ?? 0x3338BDF8,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
