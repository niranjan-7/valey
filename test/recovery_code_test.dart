import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/security/recovery_code.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled wordlist is the standard BIP39 English list', () async {
    final raw = await rootBundle.loadString(RecoveryCode.wordlistAsset);
    final digest = await Sha256().hash(utf8.encode(raw));
    expect(
      digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      '2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda',
    );
  });

  test('matches the official BIP39 test vector for all-zero entropy', () async {
    final code = await RecoveryCode.fromEntropy(Uint8List(32));
    expect(code.phrase, '${List.filled(23, 'abandon').join(' ')} art');
  });

  test('matches the official BIP39 test vector for all-0xFF entropy', () async {
    final code = await RecoveryCode.fromEntropy(Uint8List.fromList(List.filled(32, 0xff)));
    expect(code.phrase, '${List.filled(23, 'zoo').join(' ')} vote');
  });

  test('generate → parse round-trips the entropy', () async {
    final code = await RecoveryCode.generate();
    final parsed = await RecoveryCode.parse(code.phrase);
    expect(parsed.entropy, code.entropy);
    expect(parsed.words, code.words);
  });

  test('unknown word is reported with its position', () async {
    final code = await RecoveryCode.generate();
    final words = [...code.words]..[4] = 'notaword';
    await expectLater(
      RecoveryCode.parse(words.join(' ')),
      throwsA(isA<RecoveryCodeException>().having((e) => e.message, 'message', contains('Word 5'))),
    );
  });
}
