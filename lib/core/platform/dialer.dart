import 'package:flutter/services.dart';

/// Opens the phone's dialer with a number filled in. It uses Android's
/// ACTION_DIAL, so Valey needs no call permission and the user presses call.
class Dialer {
  const Dialer._();
  static const _channel = MethodChannel('io.github.niranjan_7.valey/dialer');

  /// Returns false if no dialer could be opened.
  static Future<bool> dial(String number) async {
    try {
      return await _channel.invokeMethod<bool>('dial', {'number': number}) ?? false;
    } on PlatformException {
      return false;
    }
  }
}
