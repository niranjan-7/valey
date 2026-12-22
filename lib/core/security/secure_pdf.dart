import 'package:flutter/services.dart';

/// A PDF that's open in the native viewer, held in memory only.
///
/// See `SecurePdf.kt`: the decrypted bytes are never written to a named
/// file, unlike packages such as `pdfx`, which stage the PDF in the cache.
class SecurePdfSession {
  SecurePdfSession._(this._id, this.pageCount);

  static const MethodChannel _channel = MethodChannel('io.github.niranjan_7.valey/pdf');

  final int _id;
  final int pageCount;
  bool _closed = false;

  /// Opens [bytes]. Throws [PdfOpenException] with a user-facing message if
  /// the file can't be read as a PDF.
  static Future<SecurePdfSession> open(Uint8List bytes) async {
    try {
      final r = await _channel.invokeMapMethod<String, int>('open', {'bytes': bytes});
      return SecurePdfSession._(r!['id']!, r['pageCount']!);
    } on PlatformException {
      throw const PdfOpenException('This PDF can\'t be opened. It may be damaged or password-protected.');
    } on MissingPluginException {
      throw const PdfOpenException('PDF viewing isn\'t available on this device.');
    }
  }

  /// Renders page [index] (0-based) as a PNG about [widthPx] wide.
  Future<Uint8List> renderPage(int index, int widthPx) async {
    if (_closed) throw StateError('PDF is closed');
    final png = await _channel.invokeMethod<Uint8List>('render', {
      'id': _id,
      'page': index,
      'width': widthPx,
    });
    return png!;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _channel.invokeMethod<void>('close', {'id': _id});
    } catch (_) {
      // Closing is best effort.
    }
  }
}

class PdfOpenException implements Exception {
  const PdfOpenException(this.message);
  final String message;
  @override
  String toString() => 'PdfOpenException: $message';
}
