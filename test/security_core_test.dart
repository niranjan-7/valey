import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/data/models/vault_document.dart';
import 'package:valey/data/models/region_config.dart';
import 'package:cryptography/cryptography.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 1: Cryptographic Engine Tests', () {
    final aesGcm = AesGcm.with256bits();
    final kdf = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 1000, // Faster for unit tests
      bits: 256,
    );

    test('Derives key and securely encrypts & decrypts sensitive card CVV & PIN', () async {
      const passcode = 'MySecurePasscode@2026';
      final salt = Uint8List.fromList(List.generate(32, (i) => i));

      // Derive key
      final secretKey = await kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(passcode)),
        nonce: salt,
      );

      const rawCardCvv = '842';
      final plainBytes = utf8.encode(rawCardCvv);

      // Encrypt
      final secretBox1 = await aesGcm.encrypt(plainBytes, secretKey: secretKey);
      final secretBox2 = await aesGcm.encrypt(plainBytes, secretKey: secretKey);

      // Verify Nonce uniqueness (different ciphertexts for identical plaintext)
      expect(secretBox1.nonce, isNot(equals(secretBox2.nonce)));
      expect(secretBox1.cipherText, isNot(equals(secretBox2.cipherText)));

      // Decrypt
      final decryptedBytes = await aesGcm.decrypt(secretBox1, secretKey: secretKey);
      final decryptedText = utf8.decode(decryptedBytes);
      expect(decryptedText, equals(rawCardCvv));
    });

    test('Encrypts and decrypts binary document buffer (PDF / Proof screenshot)', () async {
      const passcode = 'VaultPass#99';
      final salt = Uint8List.fromList(List.generate(32, (i) => 255 - i));

      final secretKey = await kdf.deriveKey(
        secretKey: SecretKey(utf8.encode(passcode)),
        nonce: salt,
      );

      // Create dummy PDF byte stream: %PDF-1.4 ...
      final dummyPdfBytes = Uint8List.fromList(
        utf8.encode('%PDF-1.4 Mock Application Form for Lifetime Free Credit Card Approval'),
      );

      final secretBox = await aesGcm.encrypt(dummyPdfBytes, secretKey: secretKey);
      final decrypted = await aesGcm.decrypt(secretBox, secretKey: secretKey);

      expect(Uint8List.fromList(decrypted), equals(dummyPdfBytes));
    });
  });

  group('Phase 1: Data Model Tests', () {
    test('CardItem formats masked number and expiry correctly', () {
      final card = CardItem(
        cardLabel: 'HDFC Regalia Gold',
        cardType: CardType.credit,
        network: CardNetwork.visa,
        cardNumber: '4111222233334444',
        cardholderName: 'JOHN DOE',
        expiryMonth: 11,
        expiryYear: 2028,
        cvv: '123',
        isLifetimeFree: true,
      );

      expect(card.maskedCardNumber, equals('•••• •••• •••• 4444'));
      expect(card.formattedExpiry, equals('11/28'));
      expect(card.isLifetimeFree, isTrue);
      expect(card.isExpired, isFalse);
    });

    test('VaultDocument formats file sizes and metadata properly', () {
      final doc = VaultDocument(
        parentType: 'card',
        parentId: 'card-uuid-1',
        title: 'LTF Approval Confirmation Mail',
        category: DocumentCategory.ltfProof,
        mimeType: 'application/pdf',
        fileSizeBytes: 2048 * 1024, // 2MB
        encryptedFilePath: 'vault_docs/doc_1.enc',
      );

      expect(doc.formattedFileSize, equals('2.00 MB'));
      expect(doc.isPdf, isTrue);
      expect(doc.isImage, isFalse);
      expect(doc.category.badgeEmoji, equals('💎'));
    });

    test('RegionConfig displays accurate banking labels per region', () {
      expect(CountryRegion.india.routingCodeLabel, equals('IFSC Code'));
      expect(CountryRegion.india.secondaryIdentifierLabel, equals('UPI ID (VPA)'));
      expect(CountryRegion.unitedStates.routingCodeLabel, equals('Routing Number (ABA)'));
      expect(CountryRegion.unitedKingdom.routingCodeLabel, equals('Sort Code (6-digit)'));
      expect(CountryRegion.europeanUnion.secondaryIdentifierLabel, equals('IBAN'));
    });
  });
}
