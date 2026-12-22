import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import '../../core/security/auto_lock_guard.dart';
import '../../core/security/temp_file_hygiene.dart';

/// A file the user chose to attach, held in memory only.
class PickedAttachment {
  const PickedAttachment({required this.name, required this.mimeType, required this.bytes});

  final String name;
  final String mimeType;
  final Uint8List bytes;
}

/// Why a chosen file was refused, worded for the user.
class AttachmentException implements Exception {
  const AttachmentException(this.message);
  final String message;
  @override
  String toString() => 'AttachmentException: $message';
}

/// Chooses a PDF or image, reads it into memory, and removes the picker's
/// unencrypted cache copy before returning.
class AttachmentPicker {
  const AttachmentPicker._();

  static const int maxBytes = 25 * 1024 * 1024;

  /// The real file type from the first bytes, not the file name. Null if it
  /// isn't a PDF, PNG or JPEG.
  static String? detectMime(Uint8List b) {
    bool starts(List<int> sig) {
      if (b.length < sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (b[i] != sig[i]) return false;
      }
      return true;
    }

    if (starts(const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf'; // %PDF
    if (starts(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
    if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    return null;
  }

  static String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  /// Returns null if the user cancelled. Throws [AttachmentException] if
  /// the file is too big or isn't a PDF/PNG/JPEG.
  static Future<PickedAttachment?> pick({bool imagesOnly = false}) async {
    try {
      // Browsing for a file can take longer than the normal 20-second
      // background grace; don't lock the vault under the user's feet.
      final files = await AutoLockGuard.runExtended(
        () => FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: imagesOnly ? const ['png', 'jpg', 'jpeg'] : const ['pdf', 'png', 'jpg', 'jpeg'],
        ),
      );
      if (files.isEmpty) return null;
      final file = files.first;

      final size = await file.xFile.length();
      if (size > maxBytes) {
        throw AttachmentException(
          'That file is ${_mb(size)} MB. Valey accepts files up to ${_mb(maxBytes)} MB.',
        );
      }
      final bytes = await file.xFile.readAsBytes();
      final mime = detectMime(bytes);
      if (mime == null || (imagesOnly && mime == 'application/pdf')) {
        throw AttachmentException(
          imagesOnly
              ? 'That doesn\'t look like a PNG or JPEG image.'
              : 'That doesn\'t look like a PDF, PNG or JPEG file.',
        );
      }
      return PickedAttachment(name: file.name, mimeType: mime, bytes: bytes);
    } finally {
      await TempFileHygiene.clearPickerCache();
    }
  }
}
