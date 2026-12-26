import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Rich royal midnight-crimson casino velvet backdrop for Kats UNO Lobby & Matchmaking,
/// featuring subtle tilted UNO symbol watermarks and golden-white 4-point sparkles.
class UnoRoyalBackdrop extends StatelessWidget {
  const UnoRoyalBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.0, -0.45),
              radius: 1.25,
              colors: [
                Color(0xFF4B1D5C),
                Color(0xFF28123F),
                Color(0xFF100A1F),
              ],
              stops: [0.0, 0.52, 1.0],
            ),
          ),
        ),
        const IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _UnoWatermarkPainter(),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _UnoWatermarkPainter extends CustomPainter {
  const _UnoWatermarkPainter();

  static const _glyphs = ['+2', '⇄', '⊘', '+4', '7'];

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(202626);
    const cols = 5;
    const rows = 8;
    final cellW = size.width / cols;
    final cellH = size.height / rows;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final g = _glyphs[(r * cols + c + rng.nextInt(3)) % _glyphs.length];
        final x = (c + 0.2 + rng.nextDouble() * 0.6) * cellW;
        final y = (r + 0.2 + rng.nextDouble() * 0.6) * cellH;
        final angle = (rng.nextDouble() - 0.5) * 0.65;
        final fontSize = 18.0 + rng.nextDouble() * 12.0;

        final tp = TextPainter(
          text: TextSpan(
            text: g,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.045),
              fontSize: fontSize,
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(angle);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }

    for (int i = 0; i < 28; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final isGold = i % 3 == 0;
      final alpha = 0.14 + rng.nextDouble() * 0.28;
      final color = isGold
          ? const Color(0xFFFDE68A).withValues(alpha: alpha)
          : Colors.white.withValues(alpha: alpha);

      if (i % 2 == 0) {
        final r = 3.0 + rng.nextDouble() * 4.5;
        final path = Path()
          ..moveTo(x, y - r)
          ..quadraticBezierTo(x, y, x + r, y)
          ..quadraticBezierTo(x, y, x, y + r)
          ..quadraticBezierTo(x, y, x - r, y)
          ..quadraticBezierTo(x, y, x, y - r)
          ..close();
        canvas.drawPath(path, Paint()..color = color);
      } else {
        canvas.drawCircle(
          Offset(x, y),
          0.9 + rng.nextDouble() * 1.4,
          Paint()..color = color,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
