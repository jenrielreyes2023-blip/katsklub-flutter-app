import 'package:flutter/material.dart';

import '../../models/user.dart';
import 'embedded_images.dart';
import 'task_page_parts.dart';

/// Picture of a Charm level. There are 30; levels above 21 are not used yet.
ImageProvider charmBadgeImage(int level) {
  if (level <= 20) return AssetImage(User.getCharmBadgeAsset(level));
  return charmBadgeImages[level.clamp(21, 30) - 21];
}

class CharmBadge extends StatelessWidget {
  const CharmBadge({super.key, required this.level, required this.height});

  final int level;
  final double height;

  @override
  Widget build(BuildContext context) => Image(
        image: charmBadgeImage(level),
        height: height,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        semanticLabel: 'Charm level $level',
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
}

/// Hexagon with a paw and the Active level. The colour changes every 10 levels.
class ActiveBadge extends StatelessWidget {
  const ActiveBadge({super.key, required this.level, required this.height});

  final int level;
  final double height;

  static const _colors = [
    Color(0xFF5E9C76),
    Color(0xFF2F8F9D),
    Color(0xFF3E6FD0),
    Color(0xFF8A4FD0),
    Color(0xFFD4477F),
  ];

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Active level $level',
        child: ExcludeSemantics(
          child: CustomPaint(
            size: Size(height * 52 / 21, height),
            painter: _ActiveBadgePainter(
              level,
              _colors[((level - 1) ~/ 10).clamp(0, _colors.length - 1)],
            ),
          ),
        ),
      );
}

class _ActiveBadgePainter extends CustomPainter {
  const _ActiveBadgePainter(this.level, this.color);

  final int level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.height / 21);
    final fill = Paint()..color = color;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        9,
        1.2,
        51,
        19.8,
        topRight: const Radius.circular(6),
        bottomRight: const Radius.circular(6),
      ),
      fill,
    );
    final hexagon = Path()
      ..moveTo(10.5, 0.4)
      ..lineTo(19.6, 5.4)
      ..lineTo(19.6, 15.6)
      ..lineTo(10.5, 20.6)
      ..lineTo(1.4, 15.6)
      ..lineTo(1.4, 5.4)
      ..close();
    canvas.drawPath(hexagon, fill);
    canvas.drawPath(
      hexagon,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    drawPaw(canvas, const Rect.fromLTWH(4.7, 4.6, 11.6, 11.6), Colors.white);
    final number = TextPainter(
      text: TextSpan(
        text: '$level',
        style: const TextStyle(
          fontFamily: 'SF Pro Rounded',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    number.paint(
      canvas,
      Offset(35 - number.width / 2, 11.2 - number.height / 2),
    );
    number.dispose();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ActiveBadgePainter oldDelegate) =>
      oldDelegate.level != level || oldDelegate.color != color;
}
