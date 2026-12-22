import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/features/scanner/logic/card_number.dart';
import 'package:valey/features/scanner/logic/card_text_parser.dart';
import 'package:valey/features/scanner/logic/scan_session.dart';

/// A number starting with [prefix], [length] digits long, with a correct check digit.
String luhn(String prefix, int length) {
  final body = prefix.padRight(length - 1, '0');
  for (var check = 0; check < 10; check++) {
    final candidate = '$body$check';
    if (CardNumber.isLuhnValid(candidate)) return candidate;
  }
  throw StateError('unreachable');
}

void main() {
  final now = DateTime(2026, 11, 27);

  group('checksum and networks', () {
    test('well-known test numbers pass the checksum; one wrong digit does not', () {
      for (final n in ['4111111111111111', '5555555555554444', '378282246310005', '6011111111111117', '30569309025904']) {
        expect(CardNumber.isLuhnValid(n), isTrue, reason: n);
      }
      expect(CardNumber.isLuhnValid('4111111111111112'), isFalse);
      expect(CardNumber.isLuhnValid('4111 1111 1111 1111'), isTrue, reason: 'spaces are ignored');
      expect(CardNumber.isLuhnValid('123'), isFalse);
    });

    test('every single-digit misread of a valid number is caught', () {
      const good = '4111111111111111';
      for (var i = 0; i < good.length; i++) {
        for (var d = 0; d < 10; d++) {
          if (good[i] == '$d') continue;
          final bad = good.replaceRange(i, i + 1, '$d');
          expect(CardNumber.isLuhnValid(bad), isFalse, reason: bad);
        }
      }
    });

    test('networks are recognised from the first digits', () {
      final cases = <String, CardNetwork>{
        '4111111111111111': CardNetwork.visa,
        '5105105105105100': CardNetwork.mastercard,
        '2221000000000009': CardNetwork.mastercard,
        '2720990000000007': CardNetwork.mastercard,
        '378282246310005': CardNetwork.amex,
        '341111111111111': CardNetwork.amex,
        '6521000000000000': CardNetwork.rupay,
        '6070000000000000': CardNetwork.rupay,
        '8100000000000000': CardNetwork.rupay,
        '5081000000000000': CardNetwork.rupay, // 508 is RuPay, not Mastercard (51-55)
        '6011111111111117': CardNetwork.discover,
        '6440000000000000': CardNetwork.discover,
        '30569309025904': CardNetwork.diners,
        '3600000000000000': CardNetwork.diners,
        '9999999999999999': CardNetwork.other,
        '': CardNetwork.other,
      };
      cases.forEach((number, network) {
        expect(CardNumber.detectNetwork(number), network, reason: number);
      });
    });

    test('plausible means checksum, a known network and the right length', () {
      expect(CardNumber.isPlausible('4111111111111111'), isTrue);
      expect(CardNumber.isPlausible('378282246310005'), isTrue);
      expect(CardNumber.isPlausible(luhn('34', 16)), isFalse, reason: 'American Express is 15 digits');
      expect(CardNumber.isPlausible(luhn('7', 16)), isFalse, reason: 'no such network');
      expect(CardNumber.isPlausible(luhn('4', 14)), isFalse, reason: 'Visa is 13, 16 or 19');
      expect(CardNumber.isPlausible('4111111111111112'), isFalse);
    });
  });

  group('showing numbers', () {
    test('groups of four, with American Express as 4-6-5', () {
      expect(CardNumber.format('4111111111111111'), '4111 1111 1111 1111');
      expect(CardNumber.format('378282246310005'), '3782 822463 10005');
      expect(CardNumber.format('30569309025904'), '3056 930902 5904');
      expect(CardNumber.format('41111'), '4111 1');
      expect(CardNumber.format(''), '');
      expect(CardNumber.format('4111111111111111234'), '4111 1111 1111 1111 234');
    });

    TextEditingValue type(String text, {int? cursor}) {
      const f = CardNumberInputFormatter();
      return f.formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length)));
    }

    test('as you type: digits only, grouped, capped at 19', () {
      expect(type('4111').text, '4111');
      expect(type('41111').text, '4111 1');
      expect(type('4111-1111 abc 1111').text, '4111 1111 1111');
      expect(type('1' * 30).text.replaceAll(' ', '').length, 19);
    });

    test('the cursor stays after the same digit when a space is inserted', () {
      final v = type('41111', cursor: 5);
      expect(v.selection.baseOffset, 6);
      final mid = type('4111 11111', cursor: 3); // typed in the middle of the first group
      expect(mid.selection.baseOffset, 3);
    });
  });

  group('reading text', () {
    test('a clean front face: number, expiry and name', () {
      final r = CardTextParser.read('''
HDFC BANK
REGALIA GOLD
4111 1111 1111 1111
VALID THRU 11/28
VIKRAM ADITYA
VISA PLATINUM
''', now: now);
      expect(r.numbers, ['4111111111111111']);
      expect(r.expiries.single.month, 11);
      expect(r.expiries.single.year, 2028);
      expect(r.expiries.single.labelled, isTrue);
      expect(r.name, 'VIKRAM ADITYA');
    });

    test('hyphens and odd spacing are fine', () {
      expect(CardTextParser.read('4111-1111-1111-1111', now: now).numbers, ['4111111111111111']);
      expect(CardTextParser.read('4111  1111 1111   1111', now: now).numbers, ['4111111111111111']);
      expect(CardTextParser.read('378282246310005', now: now).numbers, ['378282246310005']);
      expect(CardTextParser.read('3782 822463 10005', now: now).numbers, ['378282246310005']);
    });

    test('look-alike letters inside a number are fixed (O for 0, l and I for 1)', () {
      const real = '4000056655665556'; // valid Visa test number with zeros
      expect(CardNumber.isLuhnValid(real), isTrue);
      expect(CardTextParser.read('4OOO O566 5566 5556', now: now).numbers, [real]);
      expect(CardTextParser.read('4111 1111 1111 111l', now: now).numbers, ['4111111111111111']);
    });

    test('a number with the expiry date on the same line gives both', () {
      final r = CardTextParser.read('4111 1111 1111 1111 12/28', now: now);
      expect(r.numbers, ['4111111111111111']);
      expect(r.expiries.single.month, 12);
      expect(r.expiries.single.year, 2028);
    });

    test('digits inside a card number are never mistaken for a date', () {
      final r = CardTextParser.read('4111-1111-1111-1111\n4111 1111 1111 1111', now: now);
      expect(r.expiries, isEmpty);
    });

    test('phone numbers, account numbers and bad checksums are not card numbers', () {
      expect(CardTextParser.read('CUSTOMER CARE 1800 202 6161', now: now).numbers, isEmpty);
      expect(CardTextParser.read('4111 1111 1111 1112', now: now).numbers, isEmpty);
      expect(CardTextParser.read('1234 5678 9012 3456', now: now).numbers, isEmpty);
      expect(CardTextParser.read('HELLO WORLD OOOOO lllll', now: now).numbers, isEmpty);
    });

    test('the CVV is never picked up from anything', () {
      final r = CardTextParser.read('CVV 123\nSECURITY CODE 4567\nAUTHORIZED SIGNATURE', now: now);
      expect(r.isEmpty, isTrue);
    });

    test('expiry dates: labelled ones are marked; impossible and far-off ones are ignored', () {
      final r = CardTextParser.read('MEMBER SINCE 05/19\nVALID\nTHRU\n03/2030\n13/28\n11/55', now: now);
      expect(r.expiries.map((e) => '$e'), containsAll(['03/2030']));
      expect(r.expiries.firstWhere((e) => e.year == 2030).labelled, isTrue, reason: 'label on an earlier line');
      expect(r.expiries.any((e) => e.month == 13), isFalse);
      expect(r.expiries.any((e) => e.year == 2055), isFalse);
      final since = r.expiries.firstWhere((e) => e.year == 2019);
      expect(since.labelled, isFalse);
    });

    test('a card photo: the bank name above the number is never the cardholder', () {
      final r = CardTextParser.read('ICICI Bonk\nRubyx\n5555 5555 5555 4444\nVALID THRU 08/31\nPRIYA S', now: now);
      expect(r.numbers, ['5555555555554444']);
      expect(r.name, 'PRIYA S');
      final r2 = CardTextParser.read('i ICICI Bank\nRubyx\n5555 5555 5555 4444\nPRIYA S', now: now);
      expect(r2.name, 'PRIYA S');
    });

    test('names: real names pass, card and bank words do not', () {
      String? name(String line) => CardTextParser.read(line, now: now).name;
      expect(name('PRIYA SHARMA'), 'PRIYA SHARMA');
      expect(name('JOHN A. DOE'), 'JOHN A. DOE');
      expect(name("MARY O'BRIEN"), "MARY O'BRIEN");
      expect(name('HDFC BANK'), isNull);
      expect(name('REGALIA GOLD'), isNull);
      expect(name('VISA PLATINUM'), isNull);
      expect(name('LIFETIME FREE'), isNull);
      expect(name('4111 1111 1111 1111'), isNull);
      expect(name('A B'), isNull);
      expect(name('PRIYA S'), 'PRIYA S', reason: 'a trailing initial is normal');
      expect(name('ICICI Bonk'), isNull, reason: 'a misread BANK');
      expect(name('ICICIBank Rubyx'), isNull);
    });

    test('nothing readable gives an empty reading', () {
      expect(CardTextParser.read('', now: now).isEmpty, isTrue);
      expect(CardTextParser.read('   \n \n', now: now).isEmpty, isTrue);
    });
  });

  group('deciding when a scan can be trusted', () {
    CardTextReading frame({List<String> numbers = const [], List<ExpiryCandidate> expiries = const [], String? name}) =>
        CardTextReading(numbers: numbers, expiries: expiries, name: name);

    const good = '4111111111111111';
    const exp = ExpiryCandidate(month: 11, year: 2028, labelled: true);

    test('one frame is never enough, even if it looks perfect', () {
      final s = ScanSession();
      expect(s.add(frame(numbers: [good], expiries: [exp], name: 'VIKRAM ADITYA')), isNull);
      expect(s.isDone, isFalse);
      expect(s.progress.numberSeen, isTrue);
      expect(s.progress.numberConfirmed, isFalse);
    });

    test('the same number in three frames, plus the expiry, finishes the scan', () {
      final s = ScanSession();
      s.add(frame(numbers: [good], expiries: [exp]));
      s.add(frame(numbers: [good]));
      final r = s.add(frame(numbers: [good], expiries: [exp], name: 'VIKRAM ADITYA'));
      expect(r, isNotNull);
      expect(r!.number, good);
      expect(r.network, CardNetwork.visa);
      expect(r.expiryMonth, 11);
      expect(r.expiryYear, 2028);
      expect(r.name, isNull, reason: 'a name seen once is not trusted');
    });

    test('a misread number seen once cannot beat the consistent one', () {
      final s = ScanSession();
      final misread = luhn('4111111111111', 16); // passes the checksum by luck
      expect(misread, isNot(good));
      s.add(frame(numbers: [good], expiries: [exp]));
      s.add(frame(numbers: [misread]));
      s.add(frame(numbers: [good], expiries: [exp]));
      final r = s.add(frame(numbers: [good]));
      expect(r!.number, good);
    });

    test('the same number twice in a single frame counts once', () {
      final s = ScanSession();
      s.add(frame(numbers: [good, good]));
      s.add(frame(numbers: [good, good]));
      expect(s.isDone, isFalse);
    });

    test('a labelled expiry is trusted faster than an unlabelled one', () {
      final s = ScanSession();
      s.add(frame(numbers: [good], expiries: [exp]));
      s.add(frame(numbers: [good]));
      expect(s.add(frame(numbers: [good])), isNotNull, reason: 'one labelled sighting counts double');

      final s2 = ScanSession();
      const unlabelled = ExpiryCandidate(month: 5, year: 2019, labelled: false);
      s2.add(frame(numbers: [good], expiries: [unlabelled]));
      s2.add(frame(numbers: [good]));
      expect(s2.add(frame(numbers: [good])), isNull, reason: 'one unlabelled sighting is not enough');
    });

    test('with no expiry in sight, it waits a few seconds and then finishes without one', () {
      var t = DateTime(2026, 11, 27, 12);
      final s = ScanSession(now: () => t);
      s.add(frame(numbers: [good]));
      s.add(frame(numbers: [good]));
      expect(s.add(frame(numbers: [good])), isNull, reason: 'number confirmed, waiting for the expiry');
      expect(s.progress.numberConfirmed, isTrue);
      expect(s.progress.expiryConfirmed, isFalse);

      t = t.add(const Duration(seconds: 3));
      expect(s.tick(), isNull);
      t = t.add(const Duration(seconds: 3));
      final r = s.tick();
      expect(r, isNotNull);
      expect(r!.number, good);
      expect(r.expiryMonth, isNull);
    });

    test('once finished, the result is final', () {
      final s = ScanSession();
      for (var i = 0; i < 3; i++) {
        s.add(frame(numbers: [good], expiries: [exp]));
      }
      final other = luhn('5', 16);
      for (var i = 0; i < 5; i++) {
        s.add(frame(numbers: [other]));
      }
      expect(s.result!.number, good);
    });
  });
}
