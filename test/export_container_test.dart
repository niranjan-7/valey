import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/core/export/vault_export_engine.dart';

void main() {
  group('Granular encrypted container', () {
    test('a truncated or foreign file is refused with a format error', () async {
      const password = 'StrongArchivePassword!99';
      expect(
        () => VaultExportEngine.decryptImportPayload(Uint8List(20), password),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
