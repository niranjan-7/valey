import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import '../../../core/security/auto_lock_guard.dart';
import '../../../core/security/temp_file_hygiene.dart';
import '../../documents/attachment_picker.dart';
import '../logic/card_number.dart';
import '../logic/card_text_parser.dart';
import '../logic/scan_session.dart';
import 'card_text_recognizer.dart';

/// Why a photo couldn't be used, worded for the user.
class PhotoScanException implements Exception {
  const PhotoScanException(this.message);
  final String message;
  @override
  String toString() => 'PhotoScanException: $message';
}

/// The fallback to live scanning: pick a photo of the card and read it.
///
/// Used when the camera isn't available or allowed, or the user prefers it.
/// Unlike live scanning there's only one image to go by, so the result is
/// shown on the review screen for the user to check.
class PhotoScan {
  const PhotoScan._();

  /// Turns one reading into a result. Null if no card number was found. The
  /// expiry next to "VALID THRU" is preferred over other dates.
  static ScanResult? resultFrom(CardTextReading reading) {
    if (reading.numbers.isEmpty) return null;
    final number = reading.numbers.first;
    ExpiryCandidate? expiry;
    for (final e in reading.expiries) {
      if (e.labelled) {
        expiry = e;
        break;
      }
    }
    expiry ??= reading.expiries.isEmpty ? null : reading.expiries.first;
    return ScanResult(
      number: number,
      network: CardNumber.detectNetwork(number),
      expiryMonth: expiry?.month,
      expiryYear: expiry?.year,
      name: reading.name,
    );
  }

  /// Lets the user choose a photo, reads it, and removes the file picker's
  /// copy of it. Returns null if they cancelled. Throws [PhotoScanException]
  /// if the photo can't be used or has no card number in it.
  static Future<ScanResult?> pickAndRead(CardTextRecognizer recognizer) async {
    try {
      final files = await AutoLockGuard.runExtended(() => FilePicker.pickFiles(type: FileType.image));
      if (files.isEmpty) return null;
      final file = files.first;
      final path = file.path;
      if (path == null) throw const PhotoScanException('That photo can\'t be opened.');

      if (await file.xFile.length() > AttachmentPicker.maxBytes) {
        throw const PhotoScanException('That photo is too large.');
      }
      final head = await File(path).openRead(0, 16).expand((c) => c).toList();
      final mime = AttachmentPicker.detectMime(Uint8List.fromList(head));
      if (mime != 'image/png' && mime != 'image/jpeg') {
        throw const PhotoScanException('Choose a JPEG or PNG photo.');
      }

      final text = await recognizer.recognizeFile(path);
      final result = resultFrom(CardTextParser.read(text));
      if (result == null) {
        throw const PhotoScanException(
          'Couldn\'t find a card number in that photo. Try a clear, straight-on, well-lit photo of the front, or type the number in.',
        );
      }
      return result;
    } finally {
      await TempFileHygiene.clearPickerCache(); // the picker keeps its own copy of the photo
    }
  }
}
