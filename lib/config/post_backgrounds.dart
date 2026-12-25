import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';

import '../utils/motion_prefs.dart';

/// Maximum character length allowed for colored background text posts.
/// Must match `POST_BACKGROUND_MAX_LENGTH` in `katsklub-backend/src/utils/postBackgrounds.js`.
const int kPostBackgroundMaxLength = 130;

enum PostBackgroundStyle {
  solid,
  gradient,
  illustrated,
}

enum PostBackgroundPattern {
  none,
  hearts,
  stars,
  party,
  tropical,
}

class PostBackgroundPreset {
  const PostBackgroundPreset({
    required this.id,
    required this.label,
    required this.style,
    required this.textColor,
    required this.hintColor,
    this.solidColor,
    this.gradient,
    this.pattern = PostBackgroundPattern.none,
    this.accentEmojis = const <String>[],
    this.patternColor = const Color(0x33FFFFFF),
  }) : assert(solidColor != null || gradient != null);

  final String id;
  final String label;
  final PostBackgroundStyle style;
  final Color? solidColor;
  final LinearGradient? gradient;
  final Color textColor;
  final Color hintColor;
  final PostBackgroundPattern pattern;
  final List<String> accentEmojis;
  final Color patternColor;

  BoxDecoration toDecoration() {
    return BoxDecoration(
      color: gradient == null ? solidColor : null,
      gradient: gradient,
    );
  }
}

/// Shared catalog of 12 background presets used by both the post composer and feed/detail views.
/// Preset IDs MUST stay in sync with `ALLOWED_POST_BACKGROUNDS` on the backend.
const List<PostBackgroundPreset> kPostBackgroundPresets = <PostBackgroundPreset>[
  // 4 Solid colors
  PostBackgroundPreset(
    id: 'solid_coral',
    label: 'Coral',
    style: PostBackgroundStyle.solid,
    solidColor: Color(0xFFE63946),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'solid_cobalt',
    label: 'Cobalt',
    style: PostBackgroundStyle.solid,
    solidColor: Color(0xFF2563EB),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'solid_emerald',
    label: 'Emerald',
    style: PostBackgroundStyle.solid,
    solidColor: Color(0xFF047857),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'solid_charcoal',
    label: 'Charcoal',
    style: PostBackgroundStyle.solid,
    solidColor: Color(0xFF18181B),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xB3FFFFFF),
  ),

  // 4 Gradients
  PostBackgroundPreset(
    id: 'grad_sunset',
    label: 'Sunset',
    style: PostBackgroundStyle.gradient,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFFFF512F), Color(0xFFDD2476)],
    ),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'grad_ocean',
    label: 'Ocean',
    style: PostBackgroundStyle.gradient,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF0284C7), Color(0xFF4F46E5)],
    ),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'grad_aurora',
    label: 'Aurora',
    style: PostBackgroundStyle.gradient,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF0D9488), Color(0xFF2563EB), Color(0xFF7C3AED)],
    ),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'grad_peach',
    label: 'Warm Peach',
    style: PostBackgroundStyle.gradient,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFFFDE68A), Color(0xFFFCA5A5), Color(0xFFF9A8D4)],
    ),
    textColor: Color(0xFF1F1235),
    hintColor: Color(0x991F1235),
  ),

  // 4 Illustrated-style designs (gradients + Flutter-drawn patterns + emoji accents)
  PostBackgroundPreset(
    id: 'illus_hearts',
    label: 'Hearts',
    style: PostBackgroundStyle.illustrated,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFFEC4899), Color(0xFFBE185D)],
    ),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
    pattern: PostBackgroundPattern.hearts,
    accentEmojis: <String>['💖', '✨', '💕'],
    patternColor: Color(0x33FFFFFF),
  ),
  PostBackgroundPreset(
    id: 'illus_stars',
    label: 'Cosmos',
    style: PostBackgroundStyle.illustrated,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF0F172A), Color(0xFF312E81), Color(0xFF581C87)],
    ),
    textColor: Color(0xFFF8FAFC),
    hintColor: Color(0xB3F8FAFC),
    pattern: PostBackgroundPattern.stars,
    accentEmojis: <String>['✨', '🌙', '⭐'],
    patternColor: Color(0x3DFFFFFF),
  ),
  PostBackgroundPreset(
    id: 'illus_party',
    label: 'Party',
    style: PostBackgroundStyle.illustrated,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFFD97706), Color(0xFFEA580C), Color(0xFFDB2777)],
    ),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
    pattern: PostBackgroundPattern.party,
    accentEmojis: <String>['🎉', '🎊', '✨'],
    patternColor: Color(0x38FFFFFF),
  ),
  PostBackgroundPreset(
    id: 'illus_tropical',
    label: 'Tropical',
    style: PostBackgroundStyle.illustrated,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[Color(0xFF065F46), Color(0xFF047857), Color(0xFF0F766E)],
    ),
    textColor: Color(0xFFFFFFFF),
    hintColor: Color(0xCCFFFFFF),
    pattern: PostBackgroundPattern.tropical,
    accentEmojis: <String>['🌴', '🌺', '☀️'],
    patternColor: Color(0x30FFFFFF),
  ),
];

final Map<String, PostBackgroundPreset> _presetById =
    <String, PostBackgroundPreset>{
  for (final preset in kPostBackgroundPresets) preset.id: preset,
};

PostBackgroundPreset? findPostBackgroundPreset(String? id) {
  if (id == null) return null;
  final normalized = id.trim();
  if (normalized.isEmpty) return null;
  return _presetById[normalized];
}

bool canUsePostBackground({
  required String text,
  required bool hasMedia,
  bool isSpecialPost = false,
}) {
  if (hasMedia || isSpecialPost) return false;
  return text.length <= kPostBackgroundMaxLength &&
      text.trim().length <= kPostBackgroundMaxLength;
}

/// Scales the centered bold font size smoothly down as text gets longer
/// so short posts look punchy and ~130-char posts remain readable without cramping.
double computePostBackgroundFontSize(String text, {bool compact = false}) {
  final trimmed = text.trim();
  final lineCount = '\n'.allMatches(trimmed).length + 1;
  final effectiveLength = trimmed.length + (lineCount - 1) * 14;

  if (compact) {
    if (effectiveLength <= 35) return 21.0;
    if (effectiveLength <= 65) return 18.5;
    if (effectiveLength <= 95) return 16.5;
    return 15.0;
  }

  if (effectiveLength <= 35) return 32.0;
  if (effectiveLength <= 65) return 27.0;
  if (effectiveLength <= 95) return 23.5;
  return 20.5;
}

/// Height of a full-bleed background post: it grows with the screen width so
/// the block keeps the same shape on every phone.
double postBackgroundMinHeight(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * 0.8).clamp(260.0, 420.0);

/// Renders the shared Facebook-style colored background card for feed, profile,
/// post detail, and compact repost previews. Static (no animation), respecting reduceMotion.
class PostBackgroundCard extends StatelessWidget {
  const PostBackgroundCard({
    required this.preset,
    required this.text,
    this.compact = false,
    super.key,
  });

  final PostBackgroundPreset preset;
  final String text;

  /// Smaller version for the repost preview.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // Explicitly observe reduceMotion preference; card rendering stays static with no animation.
    shouldReduceMotion(context);

    final minHeight = compact ? 168.0 : postBackgroundMinHeight(context);
    final fontSize = computePostBackgroundFontSize(text, compact: compact);
    final isLightText = preset.textColor.computeLuminance() > 0.5;

    // Square edges on purpose: the background runs to both sides of its parent
    return Container(
      width: double.infinity,
      clipBehavior: Clip.hardEdge,
      constraints: BoxConstraints(minHeight: minHeight),
      decoration: preset.toDecoration(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (preset.pattern != PostBackgroundPattern.none)
            Positioned.fill(
              child: _PostBackgroundIllustrationLayer(
                preset: preset,
                compact: compact,
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 20 : 30,
              vertical: compact ? 26 : 44,
            ),
            child: Text(
              text.trim(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                height: 1.28,
                letterSpacing: -0.2,
                color: preset.textColor,
                shadows: isLightText
                    ? const <Shadow>[
                        Shadow(
                          color: Color(0x28000000),
                          blurRadius: 6,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Editable composer canvas that renders the live colored background preview
/// directly behind the centered bold TextField.
class PostBackgroundComposerCanvas extends StatelessWidget {
  const PostBackgroundComposerCanvas({
    required this.preset,
    required this.controller,
    this.focusNode,
    this.enabled = true,
    this.hintText = 'Share your thoughts...',
    this.inputFormatters,
    this.sideInset = 16.0,
    super.key,
  });

  final PostBackgroundPreset preset;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled;
  final String hintText;
  final List<TextInputFormatter>? inputFormatters;

  /// Space between the parent's right edge and the screen edge. The canvas
  /// ignores the parent's width and covers the full screen width.
  final double sideInset;

  @override
  Widget build(BuildContext context) {
    shouldReduceMotion(context);

    final fontSize = computePostBackgroundFontSize(controller.text);
    final isLightText = preset.textColor.computeLuminance() > 0.5;
    final screenWidth = MediaQuery.sizeOf(context).width;

    final canvas = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        focusNode?.requestFocus();
      },
      child: ClipRect(
        child: Container(
          width: double.infinity,
          constraints: BoxConstraints(
            minHeight: postBackgroundMinHeight(context),
          ),
          decoration: preset.toDecoration(),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (preset.pattern != PostBackgroundPattern.none)
                Positioned.fill(
                  child: _PostBackgroundIllustrationLayer(
                    preset: preset,
                    compact: false,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 30,
                  vertical: 44,
                ),
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  inputFormatters: inputFormatters,
                  maxLines: null,
                  minLines: 1,
                  textAlign: TextAlign.center,
                  textAlignVertical: TextAlignVertical.center,
                  cursorColor: preset.textColor,
                  textInputAction: TextInputAction.newline,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    height: 1.28,
                    letterSpacing: -0.2,
                    color: preset.textColor,
                    shadows: isLightText
                        ? const <Shadow>[
                            Shadow(
                              color: Color(0x28000000),
                              blurRadius: 6,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  decoration: InputDecoration(
                    hintText: hintText,
                    hintStyle: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: preset.hintColor,
                    ),
                    border: InputBorder.none,
                    isDense: true,
                    counterText: '',
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Transform.translate(
      offset: Offset(sideInset, 0),
      child: OverflowBox(
        minWidth: screenWidth,
        maxWidth: screenWidth,
        alignment: Alignment.centerRight,
        fit: OverflowBoxFit.deferToChild,
        child: canvas,
      ),
    );
  }
}

/// Horizontal swatch picker row shown inside the composer when text <= 130 chars
/// and no media is attached. Includes a None/Plain option first.
class PostBackgroundSwatchRow extends StatelessWidget {
  const PostBackgroundSwatchRow({
    required this.selectedId,
    required this.onSelected,
    this.enabled = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    super.key,
  });

  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    shouldReduceMotion(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedRingColor = const Color(0xFFFF7A45);
    final unselectedBorderColor =
        isDark ? const Color(0xFF3A3B3C) : const Color(0xFFD1D5DB);

    return SizedBox(
      height: 50,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: kPostBackgroundPresets.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            final isSelected = selectedId == null;
            return Semantics(
              label: 'Plain background',
              button: true,
              selected: isSelected,
              child: GestureDetector(
                onTap: enabled ? () => onSelected(null) : null,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF242526) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? selectedRingColor
                          : unselectedBorderColor,
                      width: isSelected ? 2.5 : 1.2,
                    ),
                  ),
                  child: Icon(
                    Icons.format_color_reset_rounded,
                    size: 18,
                    color: isSelected
                        ? selectedRingColor
                        : (isDark
                            ? const Color(0xFFD1D5DB)
                            : const Color(0xFF4B5563)),
                  ),
                ),
              ),
            );
          }

          final preset = kPostBackgroundPresets[index - 1];
          final isSelected = selectedId == preset.id;

          return Semantics(
            label: '${preset.label} background',
            button: true,
            selected: isSelected,
            child: GestureDetector(
              onTap: enabled ? () => onSelected(preset.id) : null,
              child: Container(
                width: 36,
                height: 36,
                padding: isSelected ? const EdgeInsets.all(2) : EdgeInsets.zero,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected
                        ? selectedRingColor
                        : unselectedBorderColor,
                    width: isSelected ? 2.5 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(isSelected ? 7 : 9),
                  child: Container(
                    decoration: preset.toDecoration(),
                    alignment: Alignment.center,
                    child: preset.accentEmojis.isNotEmpty
                        ? Text(
                            preset.accentEmojis.first,
                            style: const TextStyle(fontSize: 15, height: 1),
                          )
                        : (isSelected
                            ? Icon(
                                Icons.check_rounded,
                                size: 17,
                                color: preset.textColor,
                              )
                            : null),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PostBackgroundIllustrationLayer extends StatelessWidget {
  const _PostBackgroundIllustrationLayer({
    required this.preset,
    required this.compact,
  });

  final PostBackgroundPreset preset;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final emojiSize = compact ? 20.0 : 32.0;
    final secondarySize = compact ? 16.0 : 26.0;
    final emojis = preset.accentEmojis;

    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _PostBackgroundPatternPainter(
                pattern: preset.pattern,
                color: preset.patternColor,
              ),
            ),
            if (emojis.isNotEmpty)
              Positioned(
                top: compact ? 12 : 20,
                left: compact ? 14 : 20,
                child: Opacity(
                  opacity: 0.78,
                  child: Text(
                    emojis[0],
                    style: TextStyle(fontSize: emojiSize, height: 1),
                  ),
                ),
              ),
            if (emojis.length > 1)
              Positioned(
                top: compact ? 14 : 24,
                right: compact ? 16 : 24,
                child: Opacity(
                  opacity: 0.72,
                  child: Text(
                    emojis[1],
                    style: TextStyle(fontSize: secondarySize, height: 1),
                  ),
                ),
              ),
            if (emojis.length > 2)
              Positioned(
                bottom: compact ? 12 : 20,
                right: compact ? 14 : 20,
                child: Opacity(
                  opacity: 0.78,
                  child: Text(
                    emojis[2],
                    style: TextStyle(fontSize: emojiSize, height: 1),
                  ),
                ),
              ),
            if (emojis.isNotEmpty)
              Positioned(
                bottom: compact ? 14 : 24,
                left: compact ? 16 : 26,
                child: Opacity(
                  opacity: 0.55,
                  child: Text(
                    emojis[emojis.length > 1 ? 1 : 0],
                    style: TextStyle(fontSize: secondarySize - 2, height: 1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PostBackgroundPatternPainter extends CustomPainter {
  const _PostBackgroundPatternPainter({
    required this.pattern,
    required this.color,
  });

  final PostBackgroundPattern pattern;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    switch (pattern) {
      case PostBackgroundPattern.none:
        return;
      case PostBackgroundPattern.hearts:
        _paintHearts(canvas, size);
      case PostBackgroundPattern.stars:
        _paintStars(canvas, size);
      case PostBackgroundPattern.party:
        _paintParty(canvas, size);
      case PostBackgroundPattern.tropical:
        _paintTropical(canvas, size);
    }
  }

  void _paintHearts(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final softStroke = Paint()
      ..color = color.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    canvas.drawCircle(
      Offset(size.width * 0.14, size.height * 0.22),
      size.height * 0.18,
      softStroke,
    );
    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.78),
      size.height * 0.22,
      softStroke,
    );

    _drawHeart(canvas, Offset(size.width * 0.84, size.height * 0.24), 16, fill);
    _drawHeart(canvas, Offset(size.width * 0.16, size.height * 0.76), 14, fill);
    _drawHeart(canvas, Offset(size.width * 0.28, size.height * 0.14), 9, fill);
    _drawHeart(canvas, Offset(size.width * 0.72, size.height * 0.86), 10, fill);
  }

  void _drawHeart(Canvas canvas, Offset center, double r, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy + r * 0.7)
      ..cubicTo(
        center.dx - r * 1.2,
        center.dy + r * 0.1,
        center.dx - r * 1.0,
        center.dy - r * 0.8,
        center.dx,
        center.dy - r * 0.25,
      )
      ..cubicTo(
        center.dx + r * 1.0,
        center.dy - r * 0.8,
        center.dx + r * 1.2,
        center.dy + r * 0.1,
        center.dx,
        center.dy + r * 0.7,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  void _paintStars(Canvas canvas, Size size) {
    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    const points = <List<double>>[
      [0.10, 0.30, 2.2],
      [0.24, 0.14, 3.0],
      [0.42, 0.10, 1.8],
      [0.64, 0.12, 2.5],
      [0.82, 0.26, 2.0],
      [0.90, 0.48, 2.8],
      [0.12, 0.68, 2.6],
      [0.26, 0.86, 2.0],
      [0.54, 0.90, 2.2],
      [0.78, 0.82, 3.0],
      [0.88, 0.68, 1.8],
    ];

    for (final pt in points) {
      canvas.drawCircle(
        Offset(size.width * pt[0], size.height * pt[1]),
        pt[2],
        dotPaint,
      );
    }

    // Subtle 4-point sparkles in perimeter zones
    _drawSparkle(
      canvas,
      Offset(size.width * 0.20, size.height * 0.28),
      8,
      dotPaint,
    );
    _drawSparkle(
      canvas,
      Offset(size.width * 0.80, size.height * 0.72),
      9,
      dotPaint,
    );
  }

  void _drawSparkle(Canvas canvas, Offset center, double r, Paint paint) {
    final path = Path()
      ..moveTo(center.dx, center.dy - r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - r)
      ..close();
    canvas.drawPath(path, paint);
  }

  void _paintParty(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final ribbon = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    const pieces = <List<double>>[
      [0.12, 0.34, 10, 4, 0.4],
      [0.24, 0.12, 12, 4, -0.5],
      [0.74, 0.14, 11, 4, 0.7],
      [0.88, 0.36, 10, 4, -0.3],
      [0.14, 0.72, 12, 4, -0.6],
      [0.32, 0.88, 10, 4, 0.3],
      [0.70, 0.86, 11, 4, -0.4],
      [0.86, 0.68, 10, 4, 0.5],
    ];

    for (final p in pieces) {
      canvas.save();
      canvas.translate(size.width * p[0], size.height * p[1]);
      canvas.rotate(p[4]);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: p[2], height: p[3]),
          const Radius.circular(2),
        ),
        fill,
      );
      canvas.restore();
    }

    // Perimeter dots
    canvas.drawCircle(Offset(size.width * 0.45, size.height * 0.10), 3.5, fill);
    canvas.drawCircle(Offset(size.width * 0.56, size.height * 0.90), 3.5, fill);

    // Subtle corner wave arcs
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(size.width * 0.05, size.height * 0.52),
        radius: 26,
      ),
      -math.pi / 3,
      math.pi * 0.65,
      false,
      ribbon,
    );
    canvas.drawArc(
      Rect.fromCircle(
        center: Offset(size.width * 0.95, size.height * 0.48),
        radius: 26,
      ),
      math.pi * 0.7,
      math.pi * 0.65,
      false,
      ribbon,
    );
  }

  void _paintTropical(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    // Soft translucent organic corner arcs
    canvas.drawCircle(
      Offset(-size.width * 0.04, size.height * 0.92),
      size.height * 0.34,
      fill,
    );
    canvas.drawCircle(
      Offset(size.width * 1.04, size.height * 0.08),
      size.height * 0.30,
      fill,
    );

    // Stylized leaf ribs in bottom-left and top-right corners
    for (var i = 0; i < 3; i++) {
      final offset = i * 14.0;
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(size.width * 0.04, size.height * 0.94),
          radius: size.height * 0.26 + offset,
        ),
        -math.pi * 0.48,
        math.pi * 0.42,
        false,
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PostBackgroundPatternPainter oldDelegate) {
    return oldDelegate.pattern != pattern || oldDelegate.color != color;
  }
}
