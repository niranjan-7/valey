import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/backup/backup_codec.dart';
import '../../core/backup/backup_engine.dart';
import '../../core/backup/backup_file.dart';
import '../../core/backup/backup_storage.dart';
import '../../core/security/auto_lock_guard.dart';

/// A backup file that has been picked and read, ready to be opened with the
/// passcode (or recovery code) it was made with.
class OpenedBackupFile {
  OpenedBackupFile(this.engine, this.header);

  final BackupEngine engine;
  final BackupHeader header;
}

/// Saving the vault to one encrypted `.valeybackup` file and bringing it back.
/// The data is encrypted exactly like a Google Drive backup, so the file is
/// useless without the passcode or recovery code.
class FileBackup {
  const FileBackup._();

  /// Makes a fresh backup of the unlocked vault and hands it to the system
  /// share sheet, where "Save to Files", Drive, a messenger or a USB drive can
  /// take it. Returns false if the user dismissed the sheet.
  static Future<bool> exportAndShare() async {
    final storage = MemoryBackupStorage();
    final at = await BackupEngine(storage: storage).backupNow();
    final bytes = BackupFile.pack(storage.objects);
    final fileName = BackupFile.fileName(at);
    final result = await AutoLockGuard.runExtended(
      () => SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, name: fileName, mimeType: 'application/octet-stream')],
          // XFile.fromData drops `name` on Android, so set the file name here.
          fileNameOverrides: [fileName],
          subject: 'Valey backup',
        ),
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }

  /// Lets the user pick a backup file. Returns null if they cancel. Throws a
  /// [BackupException] for a file that isn't a (complete) Valey backup.
  static Future<OpenedBackupFile?> pick() async {
    final files = await AutoLockGuard.runExtended(() => FilePicker.pickFiles(type: FileType.any));
    if (files.isEmpty) return null;
    final file = files.first;
    if (await file.xFile.length() > BackupFile.maxBytes) {
      throw const BackupException('That file is too large to be a Valey backup.');
    }
    return open(await file.xFile.readAsBytes());
  }

  static Future<OpenedBackupFile> open(Uint8List bytes) async {
    final engine = BackupEngine(storage: MemoryBackupStorage(BackupFile.unpack(bytes)));
    final header = await engine.latestBackup();
    if (header == null) throw const BackupException('That file isn\'t a Valey backup.');
    return OpenedBackupFile(engine, header);
  }
}
