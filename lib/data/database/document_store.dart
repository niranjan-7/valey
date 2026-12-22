import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/backup/backup_codec.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../../core/security/vault_security_manager.dart';
import '../models/vault_document.dart';
import 'database_helper.dart';

class DocumentStore {
  DocumentStore._() : _fixedDir = null;

  /// A store that keeps its files in [dir], for tests.
  @visibleForTesting
  DocumentStore.forTesting(Directory dir) : _fixedDir = dir;

  static final DocumentStore instance = DocumentStore._();

  static const String _docSubDir = 'valey_encrypted_docs';

  final Directory? _fixedDir;

  Future<Directory> _getDocsDirectory() async {
    final fixed = _fixedDir;
    if (fixed != null) {
      if (!await fixed.exists()) await fixed.create(recursive: true);
      return fixed;
    }
    final appDir = await getApplicationDocumentsDirectory();
    final docsDir = Directory(p.join(appDir.path, _docSubDir));
    if (!await docsDir.exists()) {
      await docsDir.create(recursive: true);
    }
    return docsDir;
  }

  /// Encrypts raw document bytes (PDF or screenshot) and saves into the sandboxed vault
  Future<VaultDocument> saveDocument({
    required String parentType, // 'card', 'account', 'institution'
    required String parentId,
    required String title,
    required DocumentCategory category,
    required String mimeType,
    required Uint8List rawBytes,
    String? notes,
  }) async {
    final docsDir = await _getDocsDirectory();
    final docId = const Uuid().v4();
    final fileName = '$docId.enc';
    final fullPath = p.join(docsDir.path, fileName);

    // Encrypt file bytes with AES-256-GCM
    final encryptedBytes = await VaultSecurityManager.instance.encryptBytes(rawBytes);
    final file = File(fullPath);
    await file.writeAsBytes(encryptedBytes, flush: true);

    final doc = VaultDocument(
      id: docId,
      parentType: parentType,
      parentId: parentId,
      title: title,
      category: category,
      mimeType: mimeType,
      fileSizeBytes: rawBytes.length,
      encryptedFilePath: fileName,
      notes: notes,
    );

    await DatabaseHelper.instance.upsertDocument(doc);
    return doc;
  }

  /// Streams and decrypts the document directly into in-memory RAM
  Future<Uint8List> loadDecryptedDocument(VaultDocument doc) async {
    final docsDir = await _getDocsDirectory();
    final fullPath = p.join(docsDir.path, doc.encryptedFilePath);
    final file = File(fullPath);

    if (!await file.exists()) {
      throw FileSystemException('Encrypted document file not found', fullPath);
    }

    final encryptedBytes = await file.readAsBytes();
    // Decrypt directly into volatile memory
    return await VaultSecurityManager.instance.decryptBytes(encryptedBytes);
  }

  /// Removes physical encrypted file and database record
  Future<void> deleteDocument(VaultDocument doc) async {
    try {
      final docsDir = await _getDocsDirectory();
      final fullPath = p.join(docsDir.path, doc.encryptedFilePath);
      final file = File(fullPath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort file removal
    }
    await DatabaseHelper.instance.deleteDocument(doc.id);
  }

  // --- Raw encrypted files, for backup and restore ------------------------

  Future<bool> hasEncryptedFile(String fileName) async {
    if (!BackupCodec.isSafeDocumentFile(fileName)) return false;
    return File(p.join((await _getDocsDirectory()).path, fileName)).exists();
  }

  /// The file exactly as stored on the phone (already encrypted).
  Future<Uint8List> readEncryptedFile(String fileName) async {
    if (!BackupCodec.isSafeDocumentFile(fileName)) throw ArgumentError('Unexpected document file name');
    return File(p.join((await _getDocsDirectory()).path, fileName)).readAsBytes();
  }

  Future<void> writeEncryptedFile(String fileName, Uint8List bytes) async {
    if (!BackupCodec.isSafeDocumentFile(fileName)) throw ArgumentError('Unexpected document file name');
    await File(p.join((await _getDocsDirectory()).path, fileName)).writeAsBytes(bytes, flush: true);
  }

  /// Deletes encrypted files nothing refers to any more.
  Future<void> deleteFilesNotIn(Set<String> keep) async {
    final dir = await _getDocsDirectory();
    await for (final entity in dir.list()) {
      if (entity is File && !keep.contains(p.basename(entity.path))) {
        try {
          await entity.delete();
        } catch (_) {
          // Best effort.
        }
      }
    }
  }

  /// Deletes every encrypted document file. Used when the vault is erased.
  Future<void> wipeAll() async {
    final dir = await _getDocsDirectory();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// Removes every document (file and row) attached to [parentId].
  Future<void> deleteDocumentsForParent(String parentId) async {
    final docs = await DatabaseHelper.instance.getDocumentsForParent(parentId);
    for (final doc in docs) {
      await deleteDocument(doc);
    }
  }

  /// Deletes a card and its attached documents, so no orphaned encrypted
  /// files are left behind.
  Future<void> deleteCardWithDocuments(String cardId) async {
    await deleteDocumentsForParent(cardId);
    await DatabaseHelper.instance.deleteCard(cardId);
  }
}
