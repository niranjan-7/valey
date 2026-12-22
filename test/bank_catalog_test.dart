import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/banks/bank_catalog.dart';
import 'package:valey/core/banks/card_style_catalog.dart';
import 'package:valey/data/models/card_item.dart';

void main() {
  phase8bTests();
  cardStyleTests();
  final catalog = BankCatalog.parse(File('assets/banks/catalog.json').readAsStringSync());

  test('India lists six pinned top issuers first, then the rest A to Z', () {
    final banks = catalog.forRegion('india');
    expect(banks.take(6).every((b) => b.top), isTrue);
    expect(banks.take(6).map((b) => b.shortName).first, 'HDFC');
    final rest = banks.skip(6).map((b) => b.name.toLowerCase()).toList();
    expect(rest, [...rest]..sort());
    expect(banks.skip(6).any((b) => b.top), isFalse);
  });

  test('search filters by name and short name', () {
    expect(catalog.forRegion('india', query: 'axis').single.id, 'in-axis');
    expect(catalog.forRegion('india', query: 'zzzz'), isEmpty);
  });

  test('ids are unique and every region has banks', () {
    final seen = <String>{};
    for (final r in ['india', 'unitedStates', 'unitedKingdom', 'europeanUnion']) {
      final list = catalog.forRegion(r);
      expect(list, isNotEmpty);
      for (final b in list) {
        expect(seen.add(b.id), isTrue, reason: b.id);
      }
    }
    expect(catalog.byId('in-hdfc')?.name, 'HDFC Bank');
  });

  test('initials come from the short name', () {
    expect(catalog.byId('in-idfc')!.initials, 'IF');
    expect(catalog.byId('in-hdfc')!.initials, 'HD');
    expect(catalog.byId('in-au')!.initials, 'AU');
  });

  test('pinned survives a map round trip', () {
    final c = CardItem(cardLabel: 'x', cardNumber: '4111111111111111', expiryMonth: 1, expiryYear: 2030, cvv: '123');
    expect(CardItem.fromMap(c.copyWithPinned(true).toMap()).isPinned, isTrue);
    expect(CardItem.fromMap(c.toMap()).isPinned, isFalse);
  });
}

void phase8bTests() {
  test('tags and helpline survive a map round trip and pinning', () {
    final c = CardItem(
      cardLabel: 'x',
      cardNumber: '4111111111111111',
      expiryMonth: 1,
      expiryYear: 2030,
      cvv: '123',
      tags: 'travel, lounge',
      helpline: '1800 000 000',
    );
    final back = CardItem.fromMap(c.copyWithPinned(true).toMap());
    expect(back.tagList, ['travel', 'lounge']);
    expect(back.helpline, '1800 000 000');
    expect(CardItem.fromMap(c.withHelpline(null).toMap()).helpline, isNull);
  });
}

void cardStyleTests() {
  final banks = BankCatalog.parse(File('assets/banks/catalog.json').readAsStringSync());
  final styles = CardStyleCatalog.parse(File('assets/cards/card_styles.json').readAsStringSync());

  test('every card style belongs to a bank in the bank catalog', () {
    expect(styles.length, greaterThan(40));
    for (final id in {'in-hdfc', 'in-sbi-card', 'in-icici', 'in-axis', 'in-idfc', 'in-kotak'}) {
      expect(styles.forBank(id), isNotEmpty, reason: id);
    }
    final all = [
      for (final id in ['in-hdfc', 'in-sbi-card', 'in-icici', 'in-axis', 'in-idfc', 'in-kotak', 'in-amex', 'in-indusind', 'in-rbl',
        'us-chase', 'us-amex', 'us-capone', 'us-citi', 'us-boa', 'us-wells', 'us-discover', 'us-apple', 'uk-barclaycard', 'uk-amex'])
        ...styles.forBank(id),
    ];
    expect(all.length, styles.length, reason: 'a style points at a bank id that does not exist');
    for (final s in all) {
      expect(banks.byId(s.bankId), isNotNull, reason: s.bankId);
    }
  });

  test('names are unique within a bank and unknown banks have none', () {
    for (final id in ['in-hdfc', 'in-icici', 'in-axis']) {
      final names = styles.forBank(id).map((s) => s.name).toList();
      expect(names.toSet().length, names.length, reason: id);
    }
    expect(styles.forBank('nope'), isEmpty);
    expect(styles.forBank(null), isEmpty);
    final rubyx = styles.forBank('in-icici').firstWhere((s) => s.name == 'Rubyx');
    expect(rubyx.network.name, 'mastercard');
  });
}
