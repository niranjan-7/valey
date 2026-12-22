import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../logic/card_text_parser.dart';
import '../logic/scan_session.dart';
import '../recognition/card_text_recognizer.dart';
import '../recognition/ml_kit_card_text_recognizer.dart';
import '../recognition/photo_scan.dart';

/// Scans the front of a card with the camera.
///
/// Frames are read on the phone and thrown away; none is ever saved or sent
/// anywhere. A number is accepted only after the same number has been read in
/// several frames. The CVV is never scanned: it's typed on the review screen.
///
/// Pops with a [ScanResult], or null if the user chose to type it in.
class CardScannerScreen extends StatefulWidget {
  const CardScannerScreen({super.key, this.recognizer});

  /// For tests. Defaults to ML Kit.
  final CardTextRecognizer? recognizer;

  @override
  State<CardScannerScreen> createState() => _CardScannerScreenState();
}

class _CardScannerScreenState extends State<CardScannerScreen> with WidgetsBindingObserver {
  late final CardTextRecognizer _recognizer = widget.recognizer ?? MlKitCardTextRecognizer();
  final ScanSession _session = ScanSession();

  CameraController? _camera;
  int _sensorOrientation = 90;
  ScanProgress _progress = const ScanProgress();
  String? _problem;
  String? _photoError;
  bool _torch = false;
  bool _processing = false;
  bool _finishing = false;
  bool _pickingPhoto = false;
  DateTime _lastFrame = DateTime.fromMillisecondsSinceEpoch(0);
  final DateTime _startedAt = DateTime.now();
  Timer? _ticker;

  static const Duration _minFrameGap = Duration(milliseconds: 300);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    _startCamera();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []);
    _stopCamera();
    _recognizer.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Release the camera whenever the app isn't in front.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _stopCamera();
    } else if (state == AppLifecycleState.resumed && _camera == null && !_finishing && !_pickingPhoto && _problem == null) {
      _startCamera();
    }
  }

  Future<void> _startCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('noCamera', 'No camera');
      final back = cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cameras.first);
      final controller = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _sensorOrientation = back.sensorOrientation;
      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (_) {
        // Fixed-focus cameras have nothing to set.
      }
      await controller.startImageStream(_onFrame);
      setState(() {
        _camera = controller;
        _problem = null;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _problem = e.code.toLowerCase().contains('denied')
            ? 'Camera access is turned off for Valey. You can allow it in Android Settings → Apps → Valey → Permissions, or choose a photo of your card instead.'
            : 'The camera couldn\'t be opened. You can choose a photo of your card instead, or type the details in.';
      });
    } catch (_) {
      // Anything else (a missing plugin, an unexpected platform error) is handled the same way.
      if (!mounted) return;
      setState(() {
        _problem = 'The camera couldn\'t be opened. You can choose a photo of your card instead, or type the details in.';
      });
    }
  }

  Future<void> _stopCamera() async {
    final c = _camera;
    _camera = null;
    if (c == null) return;
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    try {
      await c.dispose();
    } catch (_) {}
  }

  Future<void> _onFrame(CameraImage image) async {
    final now = DateTime.now();
    if (_processing || _finishing || now.difference(_lastFrame) < _minFrameGap) return;
    _processing = true;
    _lastFrame = now;
    try {
      final text = await _recognizer.recognizeFrame(image, sensorOrientation: _sensorOrientation);
      final result = _session.add(CardTextParser.read(text));
      if (!mounted) return;
      setState(() => _progress = _session.progress);
      if (result != null) await _finish(result);
    } catch (_) {
      // A frame that can't be read is simply skipped.
    } finally {
      _processing = false;
    }
  }

  /// Once a second: lets the scan finish without an expiry if none turns up.
  void _onTick() {
    if (_finishing || !mounted) return;
    final result = _session.tick();
    if (result != null) {
      _finish(result);
    } else {
      setState(() {}); // refreshes the hint as time passes
    }
  }

  Future<void> _finish(ScanResult result) async {
    if (_finishing) return;
    _finishing = true;
    ValeyHaptics.medium();
    await _stopCamera();
    if (mounted) Navigator.of(context).pop(result);
  }

  Future<void> _toggleTorch() async {
    final c = _camera;
    if (c == null) return;
    try {
      await c.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      setState(() => _torch = !_torch);
    } catch (_) {
      // No torch on this phone.
    }
  }

  Future<void> _choosePhoto() async {
    setState(() {
      _pickingPhoto = true;
      _photoError = null;
    });
    await _stopCamera();
    try {
      final result = await PhotoScan.pickAndRead(_recognizer);
      if (result != null) {
        _finishing = true;
        if (mounted) Navigator.of(context).pop(result);
        return;
      }
    } on PhotoScanException catch (e) {
      _photoError = e.message;
    } catch (e) {
      // The picker or recogniser can fail in other ways; the screen has to stay usable.
      debugPrint('Photo scan failed: ${e.runtimeType}');
      _photoError = "Couldn't read that photo. Try another one, or type the number in.";
    }
    if (!mounted) return;
    setState(() => _pickingPhoto = false);
    if (_problem == null) await _startCamera();
  }

  String get _hint {
    if (_progress.numberConfirmed && !_progress.expiryConfirmed) return 'Got the number. Looking for the expiry date…';
    final seconds = DateTime.now().difference(_startedAt).inSeconds;
    if (_progress.numberSeen) return 'Hold steady…';
    if (seconds > 25) return 'Still nothing? Try a photo, or type the number in.';
    if (seconds > 10) return 'Move closer, avoid glare, and keep the card flat.';
    return 'Put the front of your card inside the frame.';
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (camera != null && camera.value.isInitialized)
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: camera.value.previewSize!.height,
                  height: camera.value.previewSize!.width,
                  child: CameraPreview(camera),
                ),
              ),
            ),
          if (camera != null) const CustomPaint(painter: _CardFramePainter()),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      const Text('Scan card front', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      const Spacer(),
                      IconButton(
                        icon: Icon(_torch ? Icons.flashlight_on : Icons.flashlight_off, color: camera == null ? Colors.white24 : Colors.white),
                        tooltip: 'Torch',
                        onPressed: camera == null ? null : _toggleTorch,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (_problem != null) _panel(_problem!) else _checklist(),
                const SizedBox(height: 12),
                if (_photoError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(_photoError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.amberAccent, fontSize: 13)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white38),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          icon: const Icon(Icons.photo_outlined, size: 18),
                          label: const Text('Choose a photo'),
                          onPressed: _pickingPhoto ? null : _choosePhoto,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(foregroundColor: Colors.white70, padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Type it in'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(String text) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(14)),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
      );

  Widget _checklist() => Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(14)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _step('Number', _progress.numberConfirmed, seen: _progress.numberSeen),
                _step('Expiry', _progress.expiryConfirmed),
                _step('Name', _progress.nameFound),
              ],
            ),
            const SizedBox(height: 10),
            Text(_hint, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 13)),
            const SizedBox(height: 4),
            const Text(
              'Nothing is saved or sent. The CVV is typed on the next screen.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _step(String label, bool done, {bool seen = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            done ? Icons.check_circle : (seen ? Icons.autorenew : Icons.radio_button_unchecked),
            size: 18,
            color: done ? Colors.greenAccent : (seen ? Colors.lightBlueAccent : Colors.white38),
          ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: done ? Colors.white : Colors.white70, fontSize: 13)),
        ],
      );
}

/// Dims everything except a card-shaped window, so the user knows where to
/// hold the card.
class _CardFramePainter extends CustomPainter {
  const _CardFramePainter();

  static const double cardRatio = 1.586; // ISO card width / height

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * 0.88;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(size.width / 2, size.height * 0.40), width: width, height: width / cardRatio),
      const Radius.circular(18),
    );
    final scrim = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(scrim, Paint()..color = Colors.black.withValues(alpha: 0.55));
    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
