import 'package:camera/camera.dart';

/// Reads the text on a card from a camera frame or a photo.
///
/// This is the only seam to a text-recognition engine. The default one is
/// ML Kit's on-device model (see `MlKitCardTextRecognizer`). Builds for stores
/// that don't allow Google's closed-source libraries can supply another
/// implementation, or none, and Valey falls back to typing the card in.
///
/// Implementations must work entirely on the phone and must not keep or
/// write out the images they are given.
abstract class CardTextRecognizer {
  /// All text found in one camera frame.
  Future<String> recognizeFrame(CameraImage image, {required int sensorOrientation});

  /// All text found in the photo at [path].
  Future<String> recognizeFile(String path);

  Future<void> close();
}
