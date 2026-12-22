import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Removes copies of user files that plugins leave in the app's cache.
///
/// * `file_picker` (Android) copies every picked file, unencrypted, to
///   `cache/file_picker/<time>/<name>` and never deletes it.
/// * `share_plus` stages shared files in `cache/share_plus/` until the next
///   share. Valey only shares already-encrypted containers, but there's no
///   reason to keep them.
///
/// Everything here is best effort and never throws.
class TempFileHygiene {
  const TempFileHygiene._();

  /// Deletes the file picker's cache copies. Call right after reading a
  /// picked file.
  static Future<void> clearPickerCache() async {
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (_) {
      // Best effort.
    }
  }

  /// Deletes the file picker cache and the share staging folder.
  ///
  /// Call at app start and after unlocking, never straight after starting a
  /// share: the share sheet may still be reading its staged file.
  static Future<void> sweep() async {
    await clearPickerCache();
    try {
      final tmp = await getTemporaryDirectory();
      final shareDir = Directory(p.join(tmp.path, 'share_plus'));
      if (await shareDir.exists()) await shareDir.delete(recursive: true);
    } catch (_) {
      // Best effort.
    }
  }
}
