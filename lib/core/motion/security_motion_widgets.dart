import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../security/clipboard_butler.dart';

/// Displays [maskedText] when locked and runs a brief cryptographic digit
/// scramble settling left-to-right into [text] when [revealed] turns true.
class CipherRevealText extends StatefulWidget {
  final String text;
  final String maskedText;
  final bool revealed;
  final TextStyle? style;

  const CipherRevealText({
    super.key,
    required this.text,
    required this.maskedText,
    required this.revealed,
    this.style,
  });

  @override
  State<CipherRevealText> createState() => _CipherRevealTextState();
}

class _CipherRevealTextState extends State<CipherRevealText>
    with SingleTickerProviderStateMixin {
  static const _digits = '7391508246';
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: widget.revealed ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant CipherRevealText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.revealed && widget.revealed) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    } else if (oldWidget.revealed && !widget.revealed) {
      // Mask immediately when re-locked so secrets never linger.
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _scrambleAt(double progress) {
    if (progress >= 1.0 || widget.text.isEmpty) return widget.text;
    final settledCount = (progress * widget.text.length).floor();
    final tick = (progress * 14).floor();
    final buffer = StringBuffer();
    for (int i = 0; i < widget.text.length; i++) {
      final ch = widget.text[i];
      if (i < settledCount || ch == ' ' || ch == '-') {
        buffer.write(ch);
      } else {
        final glyphIdx = (tick + i * 3 + ch.codeUnitAt(0)) % _digits.length;
        buffer.write(_digits[glyphIdx]);
      }
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.revealed) {
      return Text(
        widget.maskedText,
        style: widget.style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Text(
          _scrambleAt(_controller.value),
          style: widget.style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// Live countdown banner tracking [ClipboardButler]'s self-destruct timer with
/// a crisp progress ring and one-tap early wipe control.
class ClipboardCountdownBanner extends StatefulWidget {
  const ClipboardCountdownBanner({super.key});

  @override
  State<ClipboardCountdownBanner> createState() =>
      _ClipboardCountdownBannerState();
}

class _ClipboardCountdownBannerState extends State<ClipboardCountdownBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _countdownController;
  ClipboardWipeState? _activeState;

  @override
  void initState() {
    super.initState();
    _countdownController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30),
    );
    ClipboardButler.instance.status.addListener(_onClipboardStatusChanged);
    _syncFromStatus(ClipboardButler.instance.status.value);
  }

  void _onClipboardStatusChanged() {
    _syncFromStatus(ClipboardButler.instance.status.value);
  }

  void _syncFromStatus(ClipboardWipeState? next) {
    if (!mounted) return;
    if (next == null) {
      _countdownController.stop();
      setState(() => _activeState = null);
      return;
    }

    final remainingMs =
        next.clearAt.difference(DateTime.now()).inMilliseconds;
    if (remainingMs <= 0) {
      _countdownController.stop();
      setState(() => _activeState = null);
      return;
    }

    final totalMs = math.max(1000, next.timeoutSeconds * 1000);
    _countdownController.duration = Duration(milliseconds: totalMs);
    final startFraction = (remainingMs / totalMs).clamp(0.0, 1.0);
    setState(() => _activeState = next);
    _countdownController.reverse(from: startFraction);
  }

  @override
  void dispose() {
    ClipboardButler.instance.status.removeListener(_onClipboardStatusChanged);
    _countdownController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _activeState;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: state == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: AnimatedBuilder(
                animation: _countdownController,
                builder: (context, _) {
                  final progress = _countdownController.value.clamp(0.0, 1.0);
                  final remainingSecs =
                      (progress * state.timeoutSeconds).ceil();
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF172554).withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.lightBlueAccent.withValues(alpha: 0.38),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: CustomPaint(
                            painter: _CountdownRingPainter(progress: progress),
                            child: Center(
                              child: Text(
                                '$remainingSecs',
                                style: const TextStyle(
                                  color: Colors.lightBlueAccent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${state.label} copied to clipboard',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Auto-wiping in ${remainingSecs}s',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: const Size(48, 48),
                            foregroundColor: Colors.amberAccent,
                          ),
                          onPressed: () {
                            ValeyHaptics.light();
                            ClipboardButler.instance.clearIfUnchanged();
                          },
                          child: const Text(
                            'Wipe Now',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  final double progress;

  _CountdownRingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 2;

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, trackPaint);

    final activePaint = Paint()
      ..color = progress < 0.25 ? Colors.amberAccent : Colors.lightBlueAccent
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
