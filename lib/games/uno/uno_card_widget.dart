import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'uno_assets.dart';
import 'uno_models.dart';

/// Studio-rendered glossy UNO Card widget (both face-up and R2-cached royal card back).
class UnoCardWidget extends StatelessWidget {
  const UnoCardWidget({
    required this.card,
    this.width = 76,
    this.height = 114,
    this.faceDown = false,
    this.playable = false,
    this.dimmed = false,
    this.highlighted = false,
    this.localCardBackFile,
    this.activeWildColor,
    super.key,
  });

  final UnoCard? card;
  final double width;
  final double height;
  final bool faceDown;
  final bool playable;
  final bool dimmed;
  final bool highlighted;
  final File? localCardBackFile;

  /// Optional tint badge when a Wild card sits on top of the discard pile.
  final UnoColor? activeWildColor;

  @override
  Widget build(BuildContext context) {
    final radius = (width * 0.145).clamp(5.0, 14.0);

    if (faceDown || card == null) {
      return _buildCardBack(radius);
    }

    final c = card!;
    final primary = unoPrimaryColor(c.color);
    final light = unoLightColor(c.color);
    final dark = unoDarkColor(c.color);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: dimmed ? 0.56 : 1.0,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: const Color(0xFFFAF8F5),
          border: Border.all(
            color: highlighted
                ? const Color(0xFFFDE047)
                : (playable
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.85)),
            width: highlighted ? 2.4 : (width >= 60 ? 2.0 : 1.2),
          ),
          boxShadow: [
            BoxShadow(
              color: highlighted
                  ? const Color(0xFFFACC15).withValues(alpha: 0.62)
                  : (playable
                      ? light.withValues(alpha: 0.45)
                      : Colors.black.withValues(alpha: 0.42)),
              blurRadius: highlighted ? 16 : (playable ? 10 : 7),
              offset: Offset(0, playable ? 5 : 3),
            ),
          ],
        ),
        padding: EdgeInsets.all((width * 0.058).clamp(2.5, 5.2)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular((radius - 2.5).clamp(3.0, 11.0)),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [light, primary, dark],
                stops: const [0.0, 0.48, 1.0],
              ),
            ),
            child: Stack(
              children: [
                // Subtle diagonal specular gloss on top half
                Positioned(
                  top: -height * 0.25,
                  left: -width * 0.2,
                  right: -width * 0.2,
                  height: height * 0.62,
                  child: Transform.rotate(
                    angle: -0.22,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: 0.22),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Classic tilted inner UNO oval
                Center(
                  child: Transform.rotate(
                    angle: -0.44,
                    child: Container(
                      width: width * 0.76,
                      height: height * 0.56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(width * 0.5),
                        color: c.isWild
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.white.withValues(alpha: 0.92),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: c.isWild ? 0.85 : 0.95),
                          width: width >= 60 ? 2.0 : 1.1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.16),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Center emblem (Number / Action / Wild quad-oval)
                Center(child: _buildCenterGlyph(c)),

                // Top-left corner pip
                Positioned(
                  top: width * 0.055,
                  left: width * 0.08,
                  child: _buildCornerPip(c),
                ),

                // Bottom-right mirrored corner pip
                Positioned(
                  bottom: width * 0.055,
                  right: width * 0.08,
                  child: Transform.rotate(
                    angle: math.pi,
                    child: _buildCornerPip(c),
                  ),
                ),

                // If this Wild card sits on the discard pile, show the chosen active color badge
                if (c.isWild &&
                    activeWildColor != null &&
                    activeWildColor != UnoColor.wild)
                  Positioned(
                    top: width * 0.06,
                    right: width * 0.07,
                    child: Container(
                      width: width * 0.20,
                      height: width * 0.20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: unoPrimaryColor(activeWildColor!),
                        border: Border.all(color: Colors.white, width: 1.6),
                        boxShadow: [
                          BoxShadow(
                            color: unoLightColor(activeWildColor!)
                                .withValues(alpha: 0.8),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCardBack(double radius) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: const Color(0xFFFDE68A).withValues(alpha: 0.65),
          width: width >= 54 ? 1.5 : 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.44),
            blurRadius: 7,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: localCardBackFile != null && localCardBackFile!.existsSync()
          ? Image.file(localCardBackFile!, fit: BoxFit.cover)
          : CachedNetworkImage(
              imageUrl: UnoAssets.cardBackUrl,
              fit: BoxFit.cover,
              placeholder: (_, __) => _fallbackCardBack(),
              errorWidget: (_, __, ___) => _fallbackCardBack(),
            ),
    );
  }

  Widget _fallbackCardBack() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1F1C2C), Color(0xFF0E0D15)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Transform.rotate(
          angle: -0.42,
          child: Container(
            width: width * 0.72,
            height: height * 0.44,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFEF4444), Color(0xFFB91C1C)],
              ),
              borderRadius: BorderRadius.circular(width * 0.5),
              border: Border.all(color: const Color(0xFFF5B237), width: 1.6),
            ),
            alignment: Alignment.center,
            child: Transform.rotate(
              angle: 0.16,
              child: Text(
                'UNO',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: (width * 0.21).clamp(7.0, 20.0),
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCornerPip(UnoCard c) {
    final fontSize = (width * 0.21).clamp(9.0, 18.0);
    return Text(
      c.cornerLabel,
      style: TextStyle(
        color: Colors.white,
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        height: 1.0,
        shadows: const [
          Shadow(
            color: Color(0xAA000000),
            offset: Offset(1, 1.5),
            blurRadius: 2,
          ),
        ],
      ),
    );
  }

  Widget _buildCenterGlyph(UnoCard c) {
    final primary = unoPrimaryColor(c.color);
    final dark = unoDarkColor(c.color);

    switch (c.type) {
      case UnoCardType.number:
        final val = '${c.value ?? 0}';
        final fs = (width * 0.48).clamp(16.0, 44.0);
        return Stack(
          alignment: Alignment.center,
          children: [
            Transform.translate(
              offset: const Offset(1.5, 2.2),
              child: Text(
                val,
                style: TextStyle(
                  fontSize: fs,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  color: dark.withValues(alpha: 0.55),
                  height: 1.0,
                ),
              ),
            ),
            Text(
              val,
              style: TextStyle(
                fontSize: fs,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                color: primary,
                height: 1.0,
                decoration: (c.value == 6 || c.value == 9)
                    ? TextDecoration.underline
                    : TextDecoration.none,
                decorationThickness: 2.0,
              ),
            ),
          ],
        );

      case UnoCardType.skip:
        return Icon(
          Icons.block_rounded,
          color: primary,
          size: (width * 0.48).clamp(18.0, 42.0),
        );

      case UnoCardType.reverse:
        return Icon(
          Icons.sync_rounded,
          color: primary,
          size: (width * 0.50).clamp(18.0, 44.0),
        );

      case UnoCardType.drawTwo:
        return SizedBox(
          width: width * 0.52,
          height: height * 0.36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: width * 0.04,
                top: height * 0.04,
                child: _miniCardChip(primary, dark),
              ),
              Positioned(
                right: width * 0.04,
                bottom: height * 0.04,
                child: _miniCardChip(primary, dark),
              ),
            ],
          ),
        );

      case UnoCardType.wild:
        return _buildWildQuadOval(width * 0.54, height * 0.38);

      case UnoCardType.wildDrawFour:
        return Stack(
          alignment: Alignment.center,
          children: [
            _buildWildQuadOval(width * 0.54, height * 0.38),
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: width * 0.08,
                vertical: height * 0.02,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white, width: 1.2),
              ),
              child: Text(
                '+4',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: (width * 0.24).clamp(10.0, 22.0),
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
            ),
          ],
        );
    }
  }

  Widget _miniCardChip(Color primary, Color dark) {
    return Container(
      width: width * 0.24,
      height: height * 0.22,
      decoration: BoxDecoration(
        color: primary,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: dark.withValues(alpha: 0.45),
            blurRadius: 3,
            offset: const Offset(1, 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildWildQuadOval(double w, double h) {
    return Transform.rotate(
      angle: -0.44,
      child: ClipOval(
        child: SizedBox(
          width: w,
          height: h,
          child: const CustomPaint(
            painter: _WildQuadPainter(),
          ),
        ),
      ),
    );
  }
}

class _WildQuadPainter extends CustomPainter {
  const _WildQuadPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final hw = size.width / 2;
    final hh = size.height / 2;
    canvas.drawRect(
        Rect.fromLTWH(0, 0, hw, hh), Paint()..color = const Color(0xFFE53935));
    canvas.drawRect(
        Rect.fromLTWH(hw, 0, hw, hh), Paint()..color = const Color(0xFF1E88E5));
    canvas.drawRect(
        Rect.fromLTWH(0, hh, hw, hh), Paint()..color = const Color(0xFFF5B21A));
    canvas.drawRect(
        Rect.fromLTWH(hw, hh, hw, hh), Paint()..color = const Color(0xFF2E9F4E));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
