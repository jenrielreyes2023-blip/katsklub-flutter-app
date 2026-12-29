import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'embedded_images.dart';

/// Look of three Charm levels in a row. Every third level gets a new icon.
class _CharmLook {
  const _CharmLook(this.aspect, this.pill, this.edge);

  /// Width of the icon for a height of 1.
  final double aspect;
  final Color pill;

  /// Around the level number.
  final Color edge;

  static const _all = [
    _CharmLook(1.10, Color(0xFF3FD0F7), Color(0xFF1A5F95)), // Paw
    _CharmLook(1.01, Color(0xFFFFB02E), Color(0xFF8F4F08)), // Star
    _CharmLook(0.95, Color(0xFF8B7BFF), Color(0xFF3A2A9C)), // Moon
    _CharmLook(1.17, Color(0xFFEE6FD0), Color(0xFF8A1F74)), // Diamond
    _CharmLook(1.06, Color(0xFFFF8A3C), Color(0xFF94400A)), // Trophy
    _CharmLook(1.21, Color(0xFFF0487A), Color(0xFF8A1238)), // Crown
    _CharmLook(1.71, Color(0xFF5A3FD6), Color(0xFF24127A)), // Winged crown
  ];

  static int indexOf(int level) => ((level - 1) ~/ 3).clamp(0, _all.length - 1);

  static _CharmLook of(int level) => _all[indexOf(level)];
}

/// The 3D icon of a Charm level with the level in its corner.
class CharmBadge extends StatelessWidget {
  const CharmBadge({super.key, required this.level, required this.height});

  final int level;

  /// Room it takes in a row. The icon itself is drawn a bit taller.
  final double height;

  static const _scale = 1.45;

  static double _widthFor(int level, double height) => math.min(
        height * _scale * _CharmLook.of(level).aspect,
        height * _maxWidth,
      );

  static const _maxWidth = 2.05;

  @override
  Widget build(BuildContext context) {
    final look = _CharmLook.of(level);
    final width = _widthFor(level, height);
    final tall = height * _scale;
    final style = TextStyle(
      fontFamily: 'SF Pro Rounded',
      fontSize: tall * .47,
      fontWeight: FontWeight.w900,
      height: 1,
      letterSpacing: tall * -.01,
    );
    return Semantics(
      label: 'Charm level $level',
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: height,
          child: OverflowBox(
            maxHeight: tall,
            minHeight: tall,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Image(
                    image: charmIconImages[_CharmLook.indexOf(level)],
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: tall * -.04,
                  child: Stack(
                    children: [
                      Text(
                        '$level',
                        textScaler: TextScaler.noScaling,
                        style: style.copyWith(
                          foreground: Paint()
                            ..style = PaintingStyle.stroke
                            ..strokeWidth = tall * .13
                            ..strokeJoin = StrokeJoin.round
                            ..color = look.edge,
                        ),
                      ),
                      Text(
                        '$level',
                        textScaler: TextScaler.noScaling,
                        style: style.copyWith(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Charm icon on a coloured pill with all Charm points, for the profile.
class CharmPill extends StatelessWidget {
  const CharmPill({
    super.key,
    required this.level,
    required this.points,
    required this.height,
  });

  final int level;
  final int points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final icon = CharmBadge._widthFor(level, height);
    return Semantics(
      label: '$points Charm',
      child: SizedBox(
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              height: height,
              margin: EdgeInsets.only(left: icon * .32),
              padding:
                  EdgeInsets.only(left: icon * .68 + height * .2, right: height * .36),
              decoration: BoxDecoration(
                color: _CharmLook.of(level).pill,
                borderRadius: BorderRadius.circular(height * .3),
              ),
              child: Center(
                widthFactor: 1,
                child: ExcludeSemantics(
                  child: Text(
                    '$points',
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: height * .7,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: CharmBadge(level: level, height: height),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hexagon with a lightning bolt and the Active level. The colour changes every 10 levels.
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
    final bolt = Path()
      ..moveTo(12.1, 4)
      ..lineTo(5.9, 11.7)
      ..lineTo(9.9, 11.7)
      ..lineTo(8.8, 17)
      ..lineTo(15.1, 9.2)
      ..lineTo(11.1, 9.2)
      ..close();
    canvas.drawPath(bolt, Paint()..color = Colors.white);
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
