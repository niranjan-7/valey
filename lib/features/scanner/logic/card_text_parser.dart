import 'card_number.dart';

/// An expiry date seen in the text.
class ExpiryCandidate {
  const ExpiryCandidate({required this.month, required this.year, required this.labelled});

  final int month;

  /// Four digits.
  final int year;

  /// Next to words like "VALID THRU" or "EXP", so more likely the real
  /// expiry than a "member since" date.
  final bool labelled;

  @override
  bool operator ==(Object other) => other is ExpiryCandidate && other.month == month && other.year == year;

  @override
  int get hashCode => Object.hash(month, year);

  @override
  String toString() => '${month.toString().padLeft(2, '0')}/$year';
}

/// What one look at the card (one camera frame or one photo) found.
class CardTextReading {
  const CardTextReading({this.numbers = const [], this.expiries = const [], this.name});

  /// Digit strings that pass the checksum and look like a card number.
  final List<String> numbers;
  final List<ExpiryCandidate> expiries;
  final String? name;

  bool get isEmpty => numbers.isEmpty && expiries.isEmpty && name == null;
}

/// Finds a card number, expiry and name in recognised text.
///
/// Recognition is noisy, so this is strict about the number (it must pass the
/// checksum and fit a network) and forgiving about spacing and look-alike
/// characters. It never looks for a CVV: that's always typed by hand.
class CardTextParser {
  const CardTextParser._();

  // A run of 13+ digit-like characters, allowing spaces and hyphens between.
  static final RegExp _digitRun = RegExp(r'[0-9OoIl|](?:[ \-]{0,3}[0-9OoIl|]){11,24}');
  static final RegExp _expiry = RegExp(r'(?<!\d)(0[1-9]|1[0-2])\s*[/\-]\s*(\d{4}|\d{2})(?!\d)');

  // On a line with a card number, only a slash counts: hyphens separate the
  // groups of digits in the number itself.
  static final RegExp _expirySlashOnly = RegExp(r'(?<!\d)(0[1-9]|1[0-2])\s*/\s*(\d{4}|\d{2})(?!\d)');
  static final RegExp _expiryLabel = RegExp(r'VALID|THRU|THROUGH|EXP|GOOD|END|MONTH|YEAR');

  static const List<String> _notNameWords = [
    'BANK', 'DEBIT', 'CREDIT', 'PREPAID', 'GIFT', 'VALID', 'THRU', 'THROUGH', 'EXPIRES', 'EXPIRY', 'MONTH', 'YEAR',
    'VISA', 'MASTERCARD', 'MASTER', 'AMEX', 'AMERICAN', 'EXPRESS', 'RUPAY', 'DISCOVER', 'DINERS', 'CLUB', 'MAESTRO',
    'PLATINUM', 'GOLD', 'TITANIUM', 'SIGNATURE', 'INFINITE', 'INFINIA', 'REGALIA', 'RESERVE', 'REWARDS', 'CARD',
    'MEMBER', 'SINCE', 'WORLD', 'ELITE', 'CASHBACK', 'PREMIER', 'LIFETIME', 'FREE', 'CONTACTLESS', 'NATIONAL',
    'INTERNATIONAL', 'CLASSIC', 'BUSINESS', 'CORPORATE', 'TRAVEL', 'SELECT', 'SELECT', 'PAY', 'PLUS', 'ULTIMATE',
    'PREFERRED', 'STANDARD', 'SWIGGY', 'AMAZON', 'FLIPKART', 'HDFC', 'ICICI', 'SBI', 'AXIS', 'KOTAK', 'INDUSIND',
    'CITI', 'CITIBANK', 'HSBC', 'CHASE', 'WELLS', 'FARGO', 'BARCLAYS', 'LIMITED', 'LTD', 'INC', 'CORP',
    // Misreadings of the words above that show up on real cards: the bank
    // name is often stylised, so BANK becomes BANC or BONK and ICICI loses a letter.
    'BANC', 'BANX', 'BONK', 'BAMK', 'BANIK', 'BANKS', 'ICIC', 'ICICL', 'ICICIBANK', 'HDFCBANK', 'AXISBANK',
    'KOTAKBANK', 'SBICARD', 'IDFC', 'IDFCFIRST', 'RBL', 'YES', 'FEDERAL', 'CANARA', 'BARODA', 'BOBCARD', 'RUBYX',
    'SAPPHIRO', 'EMERALDE', 'MAGNUS', 'MILLENNIA', 'SIMPLYCLICK', 'SIMPLYSAVE', 'SIGNIA', 'VENTURE',
    'QUICKSILVER', 'SAPPHIRE', 'SAVINGS', 'ACCOUNT', 'DEBITCARD', 'CREDITCARD',
  ];

  /// Reads one recognised block of text. [now] is used to reject dates that
  /// can't be an expiry.
  static CardTextReading read(String text, {DateTime? now}) {
    final today = now ?? DateTime.now();
    final lines = text.split(RegExp(r'\r?\n'));

    final numbers = <String>[];
    final numberLines = <int>{};
    for (var i = 0; i < lines.length; i++) {
      for (final n in _numbersIn(lines[i])) {
        if (!numbers.contains(n)) numbers.add(n);
        numberLines.add(i);
      }
    }

    final expiries = <ExpiryCandidate>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].toUpperCase();
      final lineHasNumber = numberLines.contains(i) || RegExp(r'\d').allMatches(line).length >= 12;
      final labelled = _expiryLabel.hasMatch(line) || (i > 0 && _expiryLabel.hasMatch(lines[i - 1].toUpperCase()));
      for (final m in (lineHasNumber ? _expirySlashOnly : _expiry).allMatches(line)) {
        final month = int.parse(m.group(1)!);
        var year = int.parse(m.group(2)!);
        if (year < 100) year += 2000;
        if (year < today.year - 10 || year > today.year + 20) continue;
        final c = ExpiryCandidate(month: month, year: year, labelled: labelled);
        if (!expiries.contains(c)) expiries.add(c);
      }
    }

    return CardTextReading(numbers: numbers, expiries: expiries, name: _nameIn(lines, numberLines));
  }

  /// Card numbers found on one line.
  static List<String> _numbersIn(String line) {
    final found = <String>[];
    for (final m in _digitRun.allMatches(line)) {
      final raw = m.group(0)!;
      if (RegExp(r'[0-9]').allMatches(raw).length < 11) continue; // mostly letters: not a number

      // Where each group of digits starts, so a number followed by other digits
      // on the same line (such as an expiry date) can still be found.
      final starts = <int>[0];
      final cleaned = StringBuffer();
      for (var i = 0; i < raw.length; i++) {
        final ch = raw[i];
        if (ch == ' ' || ch == '-') {
          starts.add(cleaned.length);
        } else {
          if (ch == 'O' || ch == 'o') {
            cleaned.write('0');
          } else if (ch == 'I' || ch == 'l' || ch == '|') {
            cleaned.write('1');
          } else {
            cleaned.write(ch);
          }
        }
      }
      final digits = cleaned.toString();
      for (final start in starts.toSet()) {
        for (final len in const [16, 15, 19, 18, 17, 14, 13]) {
          if (start + len > digits.length) continue;
          final candidate = digits.substring(start, start + len);
          if (CardNumber.isPlausible(candidate)) {
            if (!found.contains(candidate)) found.add(candidate);
            break;
          }
        }
      }
    }
    return found;
  }

  /// The cardholder name. On virtually every card it is printed *below* the
  /// number, while the bank's name and the card's product name are above it.
  /// So when the number is in view, only lines under it are considered; a
  /// stylised bank logo can't be mistaken for a person that way. Without a
  /// number in the text (a frame that caught only the name), position can't
  /// help, and the word lists have to do the work.
  static String? _nameIn(List<String> lines, Set<int> numberLines) {
    final firstNumberLine = numberLines.isEmpty ? -1 : numberLines.reduce((a, b) => a < b ? a : b);
    for (var i = firstNumberLine + 1; i < lines.length; i++) {
      if (numberLines.contains(i)) continue;
      final clean = lines[i].trim().toUpperCase();
      if (clean.length < 5 || clean.length > 26) continue;
      if (RegExp(r'\d').hasMatch(clean)) continue;
      if (!RegExp(r"^[A-Z][A-Z .'\-]+[A-Z.]$").hasMatch(clean)) continue;
      final words = clean.split(RegExp(r'\s+'));
      if (words.length < 2 || words.length > 4) continue;
      // Initials are normal ("PRIYA S"), but a line that is all single
      // letters and fragments is logo noise.
      if (!words.any((w) => w.replaceAll(RegExp(r'[^A-Z]'), '').length >= 3)) continue;
      if (words.any(_notNameWords.contains)) continue;
      return clean;
    }
    return null;
  }
}
