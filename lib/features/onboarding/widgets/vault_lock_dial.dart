import 'package:valey/core/motion/valey_haptics.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';

enum VaultDialState { locked, authenticating, error, unlocked }

/// Animated concentric cryptographic security dial used on the unlock screen.
class VaultLockDial extends StatefulWidget {
  final VaultDialState state;
  final double size;

  const VaultLockDial({
    super.key,
    required this.state,
    this.size = 112,
  });

  @override
  State<VaultLockDial> createState() => _VaultLockDialState();
}

class _VaultLockDialState extends State<VaultLockDial>
    with TickerProviderStateMixin {
  late final AnimationController _orbitController;
  late final AnimationController _shakeController;
  late final AnimationController _unlockController;

  @override
  void initState() {
    super.initState();
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _unlockController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: widget.state == VaultDialState.unlocked ? 1.0 : 0.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!reduceMotion && widget.state != VaultDialState.unlocked) {
      if (!_orbitController.isAnimating) {
        _orbitController.repeat();
      }
    } else {
      _orbitController.stop();
    }
  }

  @override
  void didUpdateWidget(covariant VaultLockDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (widget.state == VaultDialState.error &&
        oldWidget.state != VaultDialState.error) {
      ValeyHaptics.heavy();
      if (!reduceMotion) {
        _shakeController.forward(from: 0.0);
      }
    }

    if (widget.state == VaultDialState.unlocked &&
        oldWidget.state != VaultDialState.unlocked) {
      ValeyHaptics.medium();
      _orbitController.stop();
      if (reduceMotion) {
        _unlockController.value = 1.0;
      } else {
        _unlockController.forward(from: 0.0);
      }
    } else if (widget.state != VaultDialState.unlocked &&
        oldWidget.state == VaultDialState.unlocked) {
      _unlockController.value = 0.0;
      if (!reduceMotion) {
        _orbitController.repeat();
      }
    }
  }

  @override
  void dispose() {
    _orbitController.dispose();
    _shakeController.dispose();
    _unlockController.dispose();
    super.dispose();
  }

  Color _ringColorForState() {
    switch (widget.state) {
      case VaultDialState.error:
        return Colors.redAccent;
      case VaultDialState.unlocked:
        return const Color(0xFF10B981);
      case VaultDialState.authenticating:
        return Colors.cyanAccent;
      case VaultDialState.locked:
        return Colors.lightBlueAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _ringColorForState();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return AnimatedBuilder(
      animation: Listenable.merge([
        _orbitController,
        _shakeController,
        _unlockController,
      ]),
      builder: (context, _) {
        final shakeT = _shakeController.value;
        final shakeDx = !reduceMotion && _shakeController.isAnimating
            ? math.sin(shakeT * math.pi * 5.0) * (1.0 - shakeT) * 14.0
            : 0.0;

        final unlockT = _unlockController.value;
        final scale = 1.0 + (unlockT * 0.08);
        final orbitAngle = _orbitController.value * 2 * math.pi;

        return Transform.translate(
          offset: Offset(shakeDx, 0),
          child: Transform.scale(
            scale: scale,
            child: SizedBox(
              width: widget.size,
              height: widget.size,
              child: CustomPaint(
                painter: _VaultDialPainter(
                  orbitAngle: orbitAngle,
                  unlockProgress: unlockT,
                  accent: accent,
                  isAuthenticating:
                      widget.state == VaultDialState.authenticating,
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    child: Icon(
                      widget.state == VaultDialState.unlocked
                          ? Icons.verified_user_rounded
                          : widget.state == VaultDialState.error
                              ? Icons.gpp_bad_rounded
                              : Icons.shield_outlined,
                      key: ValueKey<VaultDialState>(widget.state),
                      color: accent,
                      size: widget.size * 0.34,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VaultDialPainter extends CustomPainter {
  final double orbitAngle;
  final double unlockProgress;
  final Color accent;
  final bool isAuthenticating;

  _VaultDialPainter({
    required this.orbitAngle,
    required this.unlockProgress,
    required this.accent,
    required this.isAuthenticating,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = (size.width / 2) - 4;
    final innerRadius = outerRadius - 12;

    // 1. Subtle radial security halo
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accent.withValues(alpha: 0.18 + unlockProgress * 0.14),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: outerRadius));
    canvas.drawCircle(center, outerRadius, glowPaint);

    // 2. Outer rotating 36-tick cryptographic dial
    const tickCount = 36;
    for (int i = 0; i < tickCount; i++) {
      final angle = orbitAngle + (i * (2 * math.pi / tickCount));
      final isMajor = i % 6 == 0;
      final tickLen = isMajor ? 7.0 : 3.5;
      final tickAlpha = isMajor ? 0.65 : 0.24;

      final p1 = Offset(
        center.dx + math.cos(angle) * (outerRadius - tickLen),
        center.dy + math.sin(angle) * (outerRadius - tickLen),
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * outerRadius,
        center.dy + math.sin(angle) * outerRadius,
      );

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = accent.withValues(alpha: tickAlpha)
          ..strokeWidth = isMajor ? 1.8 : 1.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // 3. Inner counter-rotating arc ring (snaps into full locked circle on unlock)
    final arcPaint = Paint()
      ..color = accent.withValues(alpha: isAuthenticating ? 0.9 : 0.55)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final sweep =
        (math.pi * 0.65) + (unlockProgress * (math.pi * 1.35));
    final speedMul = isAuthenticating ? -2.2 : -1.2;
    final start1 = orbitAngle * speedMul;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: innerRadius),
      start1,
      sweep,
      false,
      arcPaint,
    );
    if (unlockProgress < 0.95) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: innerRadius),
        start1 + math.pi,
        math.pi * 0.55,
        false,
        arcPaint..color = accent.withValues(alpha: 0.35),
      );
    }

    // 4. Inner glass disc backing the shield
    canvas.drawCircle(
      center,
      innerRadius - 8,
      Paint()..color = accent.withValues(alpha: 0.08),
    );
  }

  @override
  bool shouldRepaint(covariant _VaultDialPainter oldDelegate) =>
      oldDelegate.orbitAngle != orbitAngle ||
      oldDelegate.unlockProgress != unlockProgress ||
      oldDelegate.accent != accent ||
      oldDelegate.isAuthenticating != isAuthenticating;
}
