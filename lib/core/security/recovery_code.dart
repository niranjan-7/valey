import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Why a typed recovery code was rejected, worded for the user.
class RecoveryCodeException implements Exception {
  const RecoveryCodeException(this.message);
  final String message;
  @override
  String toString() => 'RecoveryCodeException: $message';
}

/// 24-word recovery code (BIP39 encoding of 256 random bits + 8-bit checksum).
///
/// The checksum catches typos and swapped words before any decryption is
/// attempted. Words can be typed in full or by their first 4 letters, which
/// are unique in the BIP39 list.
class RecoveryCode {
  RecoveryCode._(this.words, this.entropy);

  static const int wordCount = 24;
  static const int entropyBytes = 32;
  static const String wordlistAsset = 'assets/wordlists/bip39_english.txt';

  final List<String> words;

  /// The 32 secret bytes the words encode. Never store or log this.
  final Uint8List entropy;

  String get phrase => words.join(' ');

  static List<String>? _cachedWordlist;

  static Future<List<String>> loadWordlist() async {
    final cached = _cachedWordlist;
    if (cached != null) return cached;
    final raw = await rootBundle.loadString(wordlistAsset);
    final list = raw.split('\n').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
    if (list.length != 2048) {
      throw StateError('Recovery wordlist is corrupt (${list.length} words).');
    }
    return _cachedWordlist = list;
  }

  /// A fresh code from a cryptographically secure RNG.
  static Future<RecoveryCode> generate({List<String>? wordlist}) async {
    final rng = Random.secure();
    final entropy = Uint8List.fromList(List.generate(entropyBytes, (_) => rng.nextInt(256)));
    return fromEntropy(entropy, wordlist: wordlist);
  }

  static Future<RecoveryCode> fromEntropy(Uint8List entropy, {List<String>? wordlist}) async {
    if (entropy.length != entropyBytes) {
      throw ArgumentError('Recovery entropy must be $entropyBytes bytes');
    }
    final list = wordlist ?? await loadWordlist();
    final checksum = (await Sha256().hash(entropy)).bytes.first;
    final bits = StringBuffer();
    for (final b in [...entropy, checksum]) {
      bits.write(b.toRadixString(2).padLeft(8, '0'));
    }
    final s = bits.toString(); // 264 bits = 24 x 11
    final words = <String>[
      for (var i = 0; i < wordCount; i++) list[int.parse(s.substring(i * 11, i * 11 + 11), radix: 2)],
    ];
    return RecoveryCode._(List.unmodifiable(words), entropy);
  }

  /// Parses what the user typed. Throws [RecoveryCodeException] with a
  /// user-facing reason if it isn't a valid code.
  static Future<RecoveryCode> parse(String input, {List<String>? wordlist}) async {
    final list = wordlist ?? await loadWordlist();
    final typed = input
        .toLowerCase()
        .split(RegExp(r'[\s,]+'))
        .map((w) => w.replaceAll(RegExp(r'[^a-z]'), ''))
        .where((w) => w.isNotEmpty)
        .toList();
    if (typed.length != wordCount) {
      throw RecoveryCodeException(
        'A recovery code has $wordCount words. You entered ${typed.length}.',
      );
    }

    final indexes = <int>[];
    for (var i = 0; i < typed.length; i++) {
      final idx = _lookup(typed[i], list);
      if (idx == null) {
        throw RecoveryCodeException('Word ${i + 1} ("${typed[i]}") isn\'t a recovery word. Check the spelling.');
      }
      indexes.add(idx);
    }

    final bits = indexes.map((i) => i.toRadixString(2).padLeft(11, '0')).join();
    final bytes = Uint8List(entropyBytes + 1);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(bits.substring(i * 8, i * 8 + 8), radix: 2);
    }
    final entropy = Uint8List.sublistView(bytes, 0, entropyBytes);
    final expected = (await Sha256().hash(entropy)).bytes.first;
    if (bytes.last != expected) {
      throw const RecoveryCodeException(
        'These words don\'t form a valid code. A word may be wrong or out of order.',
      );
    }
    return RecoveryCode._(
      List.unmodifiable(indexes.map((i) => list[i])),
      Uint8List.fromList(entropy),
    );
  }

  /// Exact match, or a typed abbreviation (4+ letters) that is the start of
  /// exactly one word. Extra or wrong letters are never "corrected".
  static int? _lookup(String word, List<String> list) {
    final exact = list.indexOf(word);
    if (exact >= 0) return exact;
    if (word.length < 4) return null;
    final matches = <int>[
      for (var i = 0; i < list.length; i++)
        if (list[i].startsWith(word)) i,
    ];
    return matches.length == 1 ? matches.first : null;
  }
}
