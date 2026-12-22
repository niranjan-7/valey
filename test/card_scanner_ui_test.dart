import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valey/data/models/card_item.dart';
import 'package:valey/features/scanner/logic/card_text_parser.dart';
import 'package:valey/features/scanner/logic/scan_session.dart';
import 'package:valey/features/scanner/recognition/card_text_recognizer.dart';
import 'package:valey/features/scanner/recognition/photo_scan.dart';
import 'package:valey/features/scanner/screens/card_scanner_screen.dart';

class FakeRecognizer implements CardTextRecognizer {
  bool closed = false;
  @override
  Future<String> recognizeFrame(CameraImage image, {required int sensorOrientation}) async => '';
  @override
  Future<String> recognizeFile(String path) async => '';
  @override
  Future<void> close() async => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 11, 27);

  group('reading a photo', () {
    test('uses the number, the labelled expiry and the name', () {
      final r = PhotoScan.resultFrom(CardTextParser.read('''
AXIS BANK
5555 5555 5555 4444
MEMBER SINCE 05/19
VALID THRU 03/29
PRIYA SHARMA
''', now: now))!;
      expect(r.number, '5555555555554444');
      expect(r.network, CardNetwork.mastercard);
      expect(r.expiryMonth, 3);
      expect(r.expiryYear, 2029, reason: 'the date next to VALID THRU beats the member-since date');
      expect(r.name, 'PRIYA SHARMA');
    });

    test('a photo with no card number gives nothing, rather than a guess', () {
      expect(PhotoScan.resultFrom(CardTextParser.read('HELLO WORLD\n12/28', now: now)), isNull);
      expect(PhotoScan.resultFrom(const CardTextReading()), isNull);
    });

    test('a number without an expiry is still returned, for the user to complete', () {
      final r = PhotoScan.resultFrom(CardTextParser.read('4111 1111 1111 1111', now: now))!;
      expect(r.number, '4111111111111111');
      expect(r.expiryMonth, isNull);
    });
  });

  group('scanner screen', () {
    testWidgets('without a usable camera it explains and offers a photo or typing it in', (tester) async {
      final recognizer = FakeRecognizer();
      ScanResult? popped = const ScanResult(number: 'unset', network: CardNetwork.other);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => popped = await Navigator.of(context).push<ScanResult>(
                MaterialPageRoute(builder: (_) => CardScannerScreen(recognizer: recognizer)),
              ),
              child: const Text('scan'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('scan'));
      await tester.pump();
      // The camera lookup is a platform call; give it real time to fail (no camera in tests).
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('camera couldn\'t be opened'), findsOneWidget);
      expect(find.text('Choose a photo'), findsOneWidget);
      expect(find.text('Type it in'), findsOneWidget);

      await tester.tap(find.text('Type it in'));
      await tester.pumpAndSettle();
      expect(popped, isNull, reason: 'closing with no result means "I\'ll type it in"');
      expect(recognizer.closed, isTrue, reason: 'the recognizer is released when the screen closes');
    });
  });
}
