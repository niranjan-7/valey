import 'dart:ui' show Size;
import 'package:camera/camera.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'card_text_recognizer.dart';

/// Text recognition with Google ML Kit, using the Latin-script model that is
/// bundled inside the app. No model is downloaded, and images and recognised
/// text stay on the phone. ML Kit does send Google usage and performance
/// metrics (see docs/THREAT_MODEL.md).
class MlKitCardTextRecognizer implements CardTextRecognizer {
  MlKitCardTextRecognizer() : _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;

  @override
  Future<String> recognizeFrame(CameraImage image, {required int sensorOrientation}) async {
    final input = _toInputImage(image, sensorOrientation);
    if (input == null) return '';
    return (await _recognizer.processImage(input)).text;
  }

  @override
  Future<String> recognizeFile(String path) async {
    return (await _recognizer.processImage(InputImage.fromFilePath(path))).text;
  }

  @override
  Future<void> close() => _recognizer.close();

  /// Wraps an NV21 camera frame for ML Kit. The frame is only referenced for
  /// the duration of the call.
  static InputImage? _toInputImage(CameraImage image, int sensorOrientation) {
    if (image.planes.length != 1) return null; // NV21 arrives as a single plane
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        // The back camera's sensor is mounted rotated; this turns the frame
        // upright for a phone held in portrait.
        rotation: InputImageRotationValue.fromRawValue(sensorOrientation) ?? InputImageRotation.rotation0deg,
        format: InputImageFormat.nv21,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }
}
