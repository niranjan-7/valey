import 'package:flutter/material.dart';

/// The Valey mark: a shield with a keyhole cut out of it. The geometry is the
/// same as the Android launcher icon (`ic_launcher_foreground.xml`), so the
/// app and its icon always match.
class ValeyLogo extends StatelessWidget {
  final double size;
  final Color color;

  const ValeyLogo({
    super.key,
    this.size = 28,
    this.color = const Color(0xFF38BDF8),
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _ValeyLogoPainter(color)),
      ),
    );
  }
}

class _ValeyLogoPainter extends CustomPainter {
  final Color color;
  const _ValeyLogoPainter(this.color);

  // The mark occupies x 32..76, y 27..81 of a 108-unit canvas.
  static const _left = 32.0, _top = 27.0, _w = 44.0, _h = 54.0;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / _h < size.width / _w ? size.height / _h : size.width / _w;
    final dx = (size.width - _w * scale) / 2 - _left * scale;
    final dy = (size.height - _h * scale) / 2 - _top * scale;
    canvas.translate(dx, dy);
    canvas.scale(scale);

    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(54, 27)
      ..lineTo(76, 35)
      ..lineTo(76, 54)
      ..cubicTo(76, 67, 67, 76, 54, 81)
      ..cubicTo(41, 76, 32, 67, 32, 54)
      ..lineTo(32, 35)
      ..close()
      ..addOval(Rect.fromCircle(center: const Offset(54, 50), radius: 6))
      ..moveTo(51.5, 56)
      ..lineTo(56.5, 56)
      ..lineTo(58.5, 66)
      ..lineTo(49.5, 66)
      ..close();
    canvas.drawPath(path, Paint()..color = color..isAntiAlias = true);
  }

  @override
  bool shouldRepaint(_ValeyLogoPainter old) => old.color != color;
}
