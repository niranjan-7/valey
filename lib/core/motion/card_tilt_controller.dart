import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Publishes smooth normalized hardware tilt (`[-1.0, 1.0]`) for card reflections.
///
/// Uses an adaptive posture baseline on the accelerometer so reflections react
/// naturally around whichever angle the user is comfortably holding their phone,
/// without gyroscope integration drift or active drain when no cards listen or
/// when the app is backgrounded.
class CardTiltController extends ChangeNotifier
    with WidgetsBindingObserver
    implements ValueListenable<Offset> {
  CardTiltController._();

  static final CardTiltController instance = CardTiltController._();

  Offset _value = Offset.zero;
  int _activeSubscribers = 0;
  StreamSubscription<AccelerometerEvent>? _subscription;
  bool _isPaused = false;
  bool _observerRegistered = false;

  bool _hasBaseline = false;
  double _baseX = 0;
  double _baseY = 0;
  double _smoothX = 0;
  double _smoothY = 0;

  @override
  Offset get value => _value;

  /// Registers a widget that consumes tilt updates, starting the sensor stream
  /// lazily on the first subscriber.
  void acquire() {
    _activeSubscribers++;
    if (!_observerRegistered) {
      WidgetsBinding.instance.addObserver(this);
      _observerRegistered = true;
    }
    if (_activeSubscribers == 1 && !_isPaused) {
      _startListening();
    }
  }

  /// Unregisters a widget consumer and stops hardware sensors once zero remain.
  void release() {
    if (_activeSubscribers > 0) {
      _activeSubscribers--;
    }
    if (_activeSubscribers == 0) {
      _stopListening();
      if (_observerRegistered) {
        WidgetsBinding.instance.removeObserver(this);
        _observerRegistered = false;
      }
      _value = Offset.zero;
      _hasBaseline = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only listen while in the foreground: `hidden` and `detached` must not
    // restart the sensor.
    final shouldPause = state != AppLifecycleState.resumed;
    if (shouldPause && !_isPaused) {
      _isPaused = true;
      _stopListening();
    } else if (!shouldPause && _isPaused) {
      _isPaused = false;
      _hasBaseline = false;
      if (_activeSubscribers > 0) {
        _startListening();
      }
    }
  }

  void _startListening() {
    if (_subscription != null) return;
    try {
      _subscription =
          accelerometerEventStream(
            samplingPeriod: SensorInterval.uiInterval,
          ).listen(
            _handleAccelerometer,
            onError: (_) => _stopListening(),
            cancelOnError: true,
          );
    } catch (_) {
      // Safe fallback on simulators / desktop / test runners without sensors.
      _subscription = null;
    }
  }

  void _handleAccelerometer(AccelerometerEvent event) {
    final gx = (event.x / 9.81).clamp(-1.0, 1.0);
    final gy = (event.y / 9.81).clamp(-1.0, 1.0);

    if (!_hasBaseline) {
      _hasBaseline = true;
      _baseX = gx;
      _baseY = gy;
      _smoothX = gx;
      _smoothY = gy;
      return;
    }

    // Fast filter for crisp wrist responsiveness + slow baseline adaptation.
    _smoothX = _smoothX * 0.78 + gx * 0.22;
    _smoothY = _smoothY * 0.78 + gy * 0.22;
    _baseX = _baseX * 0.985 + gx * 0.015;
    _baseY = _baseY * 0.985 + gy * 0.015;

    final dx = (-(_smoothX - _baseX) * 3.6).clamp(-1.0, 1.0);
    final dy = ((_smoothY - _baseY) * 3.6).clamp(-1.0, 1.0);
    final next = Offset(dx, dy);

    if ((next.dx - _value.dx).abs() > 0.008 ||
        (next.dy - _value.dy).abs() > 0.008) {
      _value = next;
      notifyListeners();
    }
  }

  void _stopListening() {
    _subscription?.cancel();
    _subscription = null;
  }
}
