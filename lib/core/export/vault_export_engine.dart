import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:cryptography/cryptography.dart';
import 'package:share_plus/share_plus.dart';
import '../../data/models/card_item.dart';
import '../../data/models/institution.dart';
import '../../data/database/database_helper.dart';
import '../../data/database/document_store.dart';
import '../security/auto_lock_guard.dart';
import '../security/vault_security_manager.dart';

enum ExportType { singleCard, singleBank, fullVault }

class VaultExportEngine {
  static final AesGcm _aesGcm = AesGcm.with256bits();

  // Container format. The 16-byte magic doubles as a version tag, so the KDF
  // cost can be raised later by adding a new magic.
  static const String _magic = 'VALEY_CONTAIN_01'; // PBKDF2-SHA256 600k
  static const int _iterations = 600000;

  static Pbkdf2 _kdfFor(int iterations) => Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      );

  /// Null if the export passphrase is acceptable, otherwise the reason.
  static String? validateExportPassword(String password) =>
      VaultSecurityManager.validatePasscode(password);

  /// Exports an individual card + all its attached application PDFs / LTF proofs
  static Future<ShareResult> exportSingleCard({
    required CardItem card,
    required String exportPassword,
  }) async {
    final docs = await DatabaseHelper.instance.getDocumentsForParent(card.id);

    final List<Map<String, dynamic>> docPayloads = [];
    for (final doc in docs) {
      try {
        final rawFileBytes = await DocumentStore.instance.loadDecryptedDocument(doc);
        docPayloads.add({
          'meta': doc.toMap(),
          'bytes': base64Encode(rawFileBytes),
        });
      } catch (_) {
        // Skip unreadable files
      }
    }

    final exportJson = {
      'valey_version': '1.0',
      'type': ExportType.singleCard.name,
      'exported_at': DateTime.now().toIso8601String(),
      'card': card.toMap(),
      'documents': docPayloads,
    };

    final encryptedBytes = await _encryptExportPayload(
      utf8.encode(jsonEncode(exportJson)),
      exportPassword,
    );

    final fileName = '${card.cardLabel.replaceAll(RegExp(r'\W+'), '_')}_archive.cardvault';
    return AutoLockGuard.runExtended(() => SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              encryptedBytes,
              name: fileName,
              mimeType: 'application/octet-stream',
            ),
          ],
          // XFile.fromData drops `name` on Android, so set the file name here.
          fileNameOverrides: [fileName],
          subject: 'Valey Card Archive: ${card.cardLabel}',
        ),
    ));
  }

  /// Exports all accounts, logins, cards, and documents for an entire banking house
  static Future<void> exportSingleBank({
    required Institution institution,
    required String exportPassword,
  }) async {
    final accs = await DatabaseHelper.instance.getAccountsForInstitution(institution.id);
    final creds = await DatabaseHelper.instance.getCredentialsForInstitution(institution.id);
    final cards = await DatabaseHelper.instance.getCardsForInstitution(institution.id);

    final exportJson = {
      'valey_version': '1.0',
      'type': ExportType.singleBank.name,
      'exported_at': DateTime.now().toIso8601String(),
      'institution': institution.toMap(),
      'accounts': accs.map((a) => a.toMap()).toList(),
      'credentials': creds.map((c) => c.toMap()).toList(),
      'cards': cards.map((c) => c.toMap()).toList(),
    };

    final encryptedBytes = await _encryptExportPayload(
      utf8.encode(jsonEncode(exportJson)),
      exportPassword,
    );

    final fileName = '${institution.name.replaceAll(RegExp(r'\W+'), '_')}_bank.bankvault';
    await AutoLockGuard.runExtended(() => SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              encryptedBytes,
              name: fileName,
              mimeType: 'application/octet-stream',
            ),
          ],
          fileNameOverrides: [fileName],
          subject: 'Valey Bank Archive: ${institution.name}',
        ),
    ));
  }

  /// Full vault backup
  static Future<void> exportFullVault({
    required String exportPassword,
    bool includeAttachments = true,
  }) async {
    final insts = await DatabaseHelper.instance.getAllInstitutions();
    final accs = await DatabaseHelper.instance.getAllAccounts();
    final creds = await DatabaseHelper.instance.getAllCredentials();
    final cards = await DatabaseHelper.instance.getAllCards();
    final docs = await DatabaseHelper.instance.getAllDocuments();

    final List<Map<String, dynamic>> docPayloads = [];
    if (includeAttachments) {
      for (final doc in docs) {
        try {
          final raw = await DocumentStore.instance.loadDecryptedDocument(doc);
          docPayloads.add({
            'meta': doc.toMap(),
            'bytes': base64Encode(raw),
          });
        } catch (_) {}
      }
    }

    final exportJson = {
      'valey_version': '1.0',
      'type': ExportType.fullVault.name,
      'exported_at': DateTime.now().toIso8601String(),
      'institutions': insts.map((i) => i.toMap()).toList(),
      'accounts': accs.map((a) => a.toMap()).toList(),
      'credentials': creds.map((c) => c.toMap()).toList(),
      'cards': cards.map((c) => c.toMap()).toList(),
      'documents': docPayloads,
    };

    final encryptedBytes = await _encryptExportPayload(
      utf8.encode(jsonEncode(exportJson)),
      exportPassword,
    );

    await AutoLockGuard.runExtended(() => SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              encryptedBytes,
              name: 'valey_full_backup.vault',
              mimeType: 'application/octet-stream',
            ),
          ],
          fileNameOverrides: ['valey_full_backup.vault'],
          subject: 'Valey Full Encrypted Vault Backup',
        ),
    ));
  }

  /// Decrypts and restores an imported container (.cardvault, .bankvault, or .vault)
  static Future<Map<String, dynamic>> decryptImportPayload(
    Uint8List containerBytes,
    String importPassword,
  ) async {
    // Envelope: [16 magic] + [16 salt] + [12 nonce] + [16 MAC] + [ciphertext]
    if (containerBytes.length < 60) {
      throw const FormatException('Corrupted or invalid Valey container file.');
    }
    final magic = utf8.decode(containerBytes.sublist(0, 16), allowMalformed: true);
    if (magic != _magic) {
      throw const FormatException('Not a Valey container file.');
    }
    const iterations = _iterations;

    final salt = containerBytes.sublist(16, 32);
    final nonce = containerBytes.sublist(32, 44);
    final mac = containerBytes.sublist(44, 60);
    final cipher = containerBytes.sublist(60);

    final key = await _kdfFor(iterations).deriveKey(
      secretKey: SecretKey(utf8.encode(importPassword)),
      nonce: salt,
    );

    final secretBox = SecretBox(cipher, nonce: nonce, mac: Mac(mac));
    final decryptedBytes = await _aesGcm.decrypt(secretBox, secretKey: key);

    final jsonStr = utf8.decode(decryptedBytes);
    return jsonDecode(jsonStr) as Map<String, dynamic>;
  }

  @visibleForTesting
  static Future<Uint8List> encryptForTesting(List<int> b, String p) =>
      _encryptExportPayload(b, p);

  static Future<Uint8List> _encryptExportPayload(
    List<int> plainBytes,
    String password,
  ) async {
    final problem = validateExportPassword(password);
    if (problem != null) throw ArgumentError(problem);

    final rng = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rng.nextInt(256)));
    final key = await _kdfFor(_iterations).deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );

    final secretBox = await _aesGcm.encrypt(plainBytes, secretKey: key);

    final builder = BytesBuilder();
    builder.add(utf8.encode(_magic)); // 16 bytes Magic / version
    builder.add(salt); // 16 bytes
    builder.add(secretBox.nonce); // 12 bytes
    builder.add(secretBox.mac.bytes); // 16 bytes
    builder.add(secretBox.cipherText);

    return builder.toBytes();
  }
}
