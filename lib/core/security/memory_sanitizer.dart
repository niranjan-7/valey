import 'dart:typed_data';

class MemorySanitizer {
  const MemorySanitizer._();

  /// Overwrites a byte buffer with zeros once it's no longer needed, so that
  /// sensitive data doesn't linger in memory longer than necessary.
  static void zeroMemory(Uint8List buffer) {
    for (var i = 0; i < buffer.length; i++) {
      buffer[i] = 0;
    }
  }
}
