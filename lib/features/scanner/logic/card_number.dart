import 'package:flutter/services.dart';
import '../../../data/models/card_item.dart';

/// Facts about card numbers: the checksum, which network a number belongs to,
/// how long it should be and how to show it. Pure functions, no camera.
class CardNumber {
  const CardNumber._();

  static const int maxDigits = 19;

  static String digitsOnly(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// The Luhn checksum that every real card number passes. It catches nearly
  /// all single-digit typos and misread digits.
  static bool isLuhnValid(String number) {
    final digits = digitsOnly(number);
    if (digits.length < 12 || digits.length > maxDigits) return false;
    var sum = 0;
    var alternate = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var d = digits.codeUnitAt(i) - 48;
      if (alternate) {
        d *= 2;
        if (d > 9) d -= 9;
      }
      sum += d;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }

  /// The network a number belongs to, from its first digits.
  static CardNetwork detectNetwork(String number) {
    final n = digitsOnly(number);
    if (n.isEmpty) return CardNetwork.other;
    int prefix(int len) => n.length >= len ? int.parse(n.substring(0, len)) : -1;

    if (n.startsWith('4')) return CardNetwork.visa;
    final p2 = prefix(2);
    final p4 = prefix(4);
    if ((p2 >= 51 && p2 <= 55) || (p4 >= 2221 && p4 <= 2720)) return CardNetwork.mastercard;
    if (p2 == 34 || p2 == 37) return CardNetwork.amex;
    // RuPay (India) is checked before Discover, because they share 65.
    final p3 = prefix(3);
    if (p2 == 60 && p4 != 6011) return CardNetwork.rupay;
    if (p2 == 65 || p2 == 81 || p2 == 82 || p3 == 508 || p3 == 353 || p3 == 356) return CardNetwork.rupay;
    if (p4 == 6011 || (p3 >= 644 && p3 <= 649) || (prefix(6) >= 622126 && prefix(6) <= 622925)) {
      return CardNetwork.discover;
    }
    if ((p3 >= 300 && p3 <= 305) || p2 == 36 || p2 == 38 || p2 == 39) return CardNetwork.diners;
    return CardNetwork.other;
  }

  /// Lengths a number of [network] can have.
  static List<int> validLengths(CardNetwork network) => switch (network) {
        CardNetwork.visa => const [13, 16, 19],
        CardNetwork.mastercard => const [16],
        CardNetwork.amex => const [15],
        CardNetwork.rupay => const [16],
        CardNetwork.discover => const [16, 17, 18, 19],
        CardNetwork.diners => const [14, 16, 17, 18, 19],
        CardNetwork.other => const [13, 14, 15, 16, 17, 18, 19],
      };

  /// Looks like a real card number: right checksum, and a length and first
  /// digits that fit a known network. Stricter than [isLuhnValid] alone, so
  /// that other digit strings (account or phone numbers) rarely pass.
  static bool isPlausible(String number) {
    final n = digitsOnly(number);
    if (!isLuhnValid(n)) return false;
    final network = detectNetwork(n);
    if (network == CardNetwork.other) {
      // Unknown networks: only the common 16-digit shape starting 3-6.
      return n.length == 16 && '3456'.contains(n[0]);
    }
    return validLengths(network).contains(n.length);
  }

  /// Groups of digits for display: 4-6-5 for American Express, 4-6-4 for
  /// 14-digit Diners Club, otherwise groups of 4.
  static String format(String number, {CardNetwork? network}) {
    final n = digitsOnly(number);
    final net = network ?? detectNetwork(n);
    final groups = (net == CardNetwork.amex && n.length <= 15)
        ? const [4, 6, 5]
        : (net == CardNetwork.diners && n.length <= 14)
            ? const [4, 6, 4]
            : const [4, 4, 4, 4, 3];
    final out = StringBuffer();
    var i = 0;
    for (final g in groups) {
      if (i >= n.length) break;
      if (i > 0) out.write(' ');
      out.write(n.substring(i, (i + g) > n.length ? n.length : i + g));
      i += g;
    }
    if (i < n.length) out.write(' ${n.substring(i)}');
    return out.toString();
  }
}

/// Keeps only digits, at most 19, and shows them in groups as they're typed.
class CardNumberInputFormatter extends TextInputFormatter {
  const CardNumberInputFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = CardNumber.digitsOnly(newValue.text);
    if (digits.length > CardNumber.maxDigits) digits = digits.substring(0, CardNumber.maxDigits);
    final formatted = CardNumber.format(digits);

    // Keep the cursor after the same number of digits as before.
    final digitsBeforeCursor = CardNumber.digitsOnly(
      newValue.text.substring(0, newValue.selection.baseOffset.clamp(0, newValue.text.length)),
    ).length.clamp(0, digits.length);
    var offset = 0;
    var seen = 0;
    while (offset < formatted.length && seen < digitsBeforeCursor) {
      if (formatted[offset] != ' ') seen++;
      offset++;
    }
    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: offset));
  }
}
