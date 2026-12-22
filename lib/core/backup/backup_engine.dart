import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../../data/database/database_helper.dart';
import '../../data/database/document_store.dart';
import '../security/vault_security_manager.dart';
import 'backup_codec.dart';
import 'backup_snapshot.dart';
import 'backup_storage.dart';

/// What a restore or merge brought in.
class RestoreSummary {
  const RestoreSummary({required this.cards, required this.bankHouses, required this.documents, required this.missingDocuments});

  final int cards;
  final int bankHouses;
  final int documents;

  /// Documents whose file wasn't in the backup (for example, an upload that
  /// never finished). The rest was restored.
  final int missingDocuments;
}

/// Makes and restores backups.
///
/// Layout in the backup location:
/// * `valey-manifest-<time>.json`: the encrypted vault data plus the wrapped
///   key slots. The latest [BackupCodec.keepVersions] are kept.
/// * `doc-<uuid>.enc`: each attached document, as stored on the phone.
///   Documents never change once saved, so each is uploaded once.
class BackupEngine {
  BackupEngine({
    required this.storage,
    VaultSecurityManager? vault,
    DatabaseHelper? db,
    DocumentStore? docs,
    DateTime Function()? now,
  })  : _vault = vault ?? VaultSecurityManager.instance,
        _db = db ?? DatabaseHelper.instance,
        _docs = docs ?? DocumentStore.instance,
        _now = now ?? DateTime.now;

  final BackupStorage storage;
  final VaultSecurityManager _vault;
  final DatabaseHelper _db;
  final DocumentStore _docs;
  final DateTime Function() _now;

  // --- Backing up -----------------------------------------------------------

  /// Uploads a new backup. The vault must be unlocked, because the data can
  /// only be read (and sealed) with its key. Returns the time of the backup.
  Future<DateTime> backupNow() async {
    if (!_vault.isUnlocked) throw const BackupException('Unlock Valey to make a backup.');
    final slots = await _vault.exportSlotsForBackup();
    if (slots == null) throw const BackupException('This vault has no keys to back up yet.');

    final snapshot = await _db.snapshotForBackup();
    final remote = await storage.list();
    final remoteNames = {for (final o in remote) o.name};

    // Documents first, so a manifest never points at a file that isn't there.
    for (final file in snapshot.documentFiles) {
      if (!BackupCodec.isSafeDocumentFile(file)) continue;
      final object = BackupCodec.documentObject(file);
      if (remoteNames.contains(object)) continue;
      if (!await _docs.hasEncryptedFile(file)) continue; // lost locally; nothing to upload
      await storage.put(object, await _docs.readEncryptedFile(file));
    }

    final at = _now().toUtc();
    final manifest = await BackupCodec.encode(
      snapshot: snapshot,
      slots: slots,
      createdAt: at,
      encrypt: _vault.encryptString,
    );
    final name = BackupCodec.manifestName(at);
    await storage.put(name, manifest);

    await _prune(remote.where((o) => o.name != name).toList(), newestManifest: name, newestBytes: manifest);
    return at;
  }

  /// Keeps the newest [BackupCodec.keepVersions] manifests and removes
  /// document files that none of them uses any more. If anything can't be
  /// read, nothing is deleted.
  Future<void> _prune(List<BackupObject> before, {required String newestManifest, required Uint8List newestBytes}) async {
    try {
      final all = [
        ...before,
        BackupObject(name: newestManifest, size: newestBytes.length, modified: _now()),
      ];
      final manifests = BackupCodec.manifestsNewestFirst(all);
      if (manifests.length <= BackupCodec.keepVersions) return;

      final keep = manifests.take(BackupCodec.keepVersions).toList();
      final drop = manifests.skip(BackupCodec.keepVersions).toList();

      final stillUsed = <String>{};
      for (final m in keep) {
        final bytes = m.name == newestManifest ? newestBytes : await storage.get(m.name);
        stillUsed.addAll(BackupCodec.readHeader(m.name, bytes).documentFiles.map(BackupCodec.documentObject));
      }
      for (final m in drop) {
        await storage.delete(m.name);
      }
      for (final o in all) {
        if (BackupCodec.isDocumentObject(o.name) && !stillUsed.contains(o.name)) {
          await storage.delete(o.name);
        }
      }
    } catch (_) {
      // Tidying up is optional. The backup itself already succeeded.
    }
  }

  // --- Finding backups ---------------------------------------------------------

  /// Backups found, newest first (clear parts only; nothing is decrypted).
  Future<List<BackupHeader>> listBackups({int limit = BackupCodec.keepVersions}) async {
    final manifests = BackupCodec.manifestsNewestFirst(await storage.list()).take(limit);
    final headers = <BackupHeader>[];
    for (final m in manifests) {
      try {
        headers.add(BackupCodec.readHeader(m.name, await storage.get(m.name)));
      } on BackupException {
        // A damaged version is skipped; older ones may still be fine.
      }
    }
    return headers;
  }

  Future<BackupHeader?> latestBackup() async {
    final headers = await listBackups(limit: 3);
    return headers.isEmpty ? null : headers.first;
  }

  /// Whether [passcode] or [recoveryPhrase] opens this backup's key. Used to
  /// make people prove they know it before a backup file is merged in.
  Future<bool> canOpen(BackupHeader header, {String? passcode, String? recoveryPhrase}) async =>
      await _vault.unwrapBackupKey(header.slots, passcode: passcode, recoveryPhrase: recoveryPhrase) != null;

  // --- Restoring ---------------------------------------------------------------

  /// Restores a backup on a phone with no vault yet (a new phone or a
  /// reinstall). Needs the passcode or the recovery code. Replaces everything
  /// and unlocks the restored vault.
  Future<RestoreSummary> restoreOnNewPhone(
    BackupHeader header, {
    String? passcode,
    String? recoveryPhrase,
  }) async {
    final dek = await _vault.unwrapBackupKey(header.slots, passcode: passcode, recoveryPhrase: recoveryPhrase);
    if (dek == null) {
      throw BackupException(
        recoveryPhrase != null
            ? 'That recovery code doesn\'t match this backup.'
            : 'That passcode doesn\'t match this backup. If you changed it after this backup was made, use an older version or your recovery code.',
      );
    }
    final BackupSnapshot snapshot;
    try {
      snapshot = await BackupCodec.decodeBody(header, (env) => _vault.decryptTextWith(dek, env));
    } on SecretBoxAuthenticationError {
      throw const BackupException('This backup is damaged and can\'t be opened.');
    }

    final missing = await _downloadDocuments(snapshot);
    try {
      await _db.replaceAllWith(snapshot);
      await _docs.deleteFilesNotIn(snapshot.documentFiles);
      await _vault.adoptRestoredVault(dek, header.slots);
    } catch (_) {
      await _db.replaceAllWith(BackupSnapshot.empty); // don't leave half a vault behind
      rethrow;
    }
    return _summary(snapshot, missing);
  }

  /// Merges a backup into the vault that's already open on this phone, using
  /// the key it already has. The newer version of each item wins.
  Future<RestoreSummary> mergeIntoThisVault(BackupHeader header) async {
    if (!_vault.isUnlocked) throw const BackupException('Unlock Valey first.');
    final BackupSnapshot remote;
    try {
      remote = await BackupCodec.decodeBody(header, _vault.decryptString);
    } on SecretBoxAuthenticationError {
      throw const BackupException(
        'This backup belongs to a different vault, so it can\'t be merged here. '
        'To use it, reinstall Valey and choose "Restore from a backup file" or "Restore from Google Drive".',
      );
    }
    final merged = BackupMerge.merge(await _db.snapshotForBackup(), remote);
    final missing = await _downloadDocuments(merged);
    await _db.replaceAllWith(merged);
    await _docs.deleteFilesNotIn(merged.documentFiles);
    return _summary(merged, missing);
  }

  /// Fetches the document files [snapshot] needs that aren't on the phone.
  /// Returns how many couldn't be found in the backup.
  Future<int> _downloadDocuments(BackupSnapshot snapshot) async {
    var missing = 0;
    for (final file in snapshot.documentFiles) {
      if (!BackupCodec.isSafeDocumentFile(file)) {
        missing++;
        continue;
      }
      if (await _docs.hasEncryptedFile(file)) continue;
      try {
        await _docs.writeEncryptedFile(file, await storage.get(BackupCodec.documentObject(file)));
      } on BackupException catch (e) {
        if (e.needsSignIn) rethrow;
        missing++;
      }
    }
    return missing;
  }

  RestoreSummary _summary(BackupSnapshot s, int missing) => RestoreSummary(
        cards: s.rows('cards').length,
        bankHouses: s.rows('institutions').length,
        documents: s.rows('vault_documents').length,
        missingDocuments: missing,
      );
}
