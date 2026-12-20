import 'package:flutter/material.dart';

import '../utils/motion_prefs.dart';
import '../utils/shimmer_clock.dart';

class RainbowShimmerText extends StatefulWidget {
  const RainbowShimmerText({
    super.key,
    required this.text,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign? textAlign;

  @override
  State<RainbowShimmerText> createState() => _RainbowShimmerTextState();
}

class _RainbowShimmerTextState extends State<RainbowShimmerText> {
  bool _reduceMotion = false;
  bool _subscribed = false;
  Size? _measuredSize;
  String? _measuredKey;

  Size _textBounds(double maxWidth, TextScaler textScaler) {
    final key =
        '${widget.text.length}_${widget.text.hashCode}_${maxWidth.round()}_${textScaler.scale(1.0)}';
    if (_measuredKey == key && _measuredSize != null) {
      return _measuredSize!;
    }
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textDirection: TextDirection.ltr,
      maxLines: widget.maxLines,
      ellipsis: widget.overflow == TextOverflow.ellipsis ? '…' : null,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);
    final size = painter.size;
    painter.dispose();
    _measuredKey = key;
    _measuredSize = size;
    return size;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextReduce = shouldReduceMotion(context);
    final shouldAnimate = TickerMode.valuesOf(context).enabled && !nextReduce;
    _reduceMotion = nextReduce;

    if (shouldAnimate && !_subscribed) {
      _subscribed = true;
      SharedShimmerClock.rainbow.retain();
    } else if (!shouldAnimate && _subscribed) {
      _subscribed = false;
      SharedShimmerClock.rainbow.release();
    }
  }

  @override
  void dispose() {
    if (_subscribed) {
      _subscribed = false;
      SharedShimmerClock.rainbow.release();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = SharedShimmerClock.rainbow;

    // Paint the animated gradient straight onto the glyphs via TextStyle.foreground.
    // Unlike ShaderMask this needs no offscreen saveLayer per tick, so several
    // shimmering names visible at once stay smooth while scrolling.
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 300.0;
          final textScaler = MediaQuery.textScalerOf(context);
          final size = _textBounds(maxWidth, textScaler);
          final bounds = Rect.fromLTWH(0, 0, size.width, size.height);

          if (_reduceMotion) {
            return Text(
              widget.text,
              maxLines: widget.maxLines,
              overflow: widget.overflow,
              textAlign: widget.textAlign,
              style: _shimmerStyle(
                widget.style,
                Paint()
                  ..shader = const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFFF2A2A), // Red
                      Color(0xFFFF7A00), // Orange
                      Color(0xFFFFD600), // Yellow
                      Color(0xFF00E575), // Green
                      Color(0xFF00B2FF), // Blue
                      Color(0xFF9E00FF), // Violet
                    ],
                    stops: [0.0, 0.2, 0.4, 0.6, 0.8, 1.0],
                  ).createShader(bounds),
              ),
            );
          }

          return AnimatedBuilder(
            animation: clock,
            builder: (context, _) {
              return Text(
                widget.text,
                maxLines: widget.maxLines,
                overflow: widget.overflow,
                textAlign: widget.textAlign,
                style: _shimmerStyle(
                  widget.style,
                  Paint()
                    ..shader = LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: const [
                        Color(0xFFFF2A2A), // Red
                        Color(0xFFFF7A00), // Orange
                        Color(0xFFFFD600), // Yellow
                        Color(0xFF00E575), // Green
                        Color(0xFF00B2FF), // Blue
                        Color(0xFF9E00FF), // Violet
                        Color(0xFFFF2A2A), // Seamless loop back to Red
                      ],
                      stops: const [0.0, 0.16, 0.33, 0.5, 0.66, 0.83, 1.0],
                      transform: _SlantedGradientTransform(clock.value),
                    ).createShader(bounds),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// copyWith(color: null) does not clear color, so build the style explicitly
// with color left null and the shimmer paint as the foreground.
TextStyle _shimmerStyle(TextStyle style, Paint foreground) {
  return TextStyle(
    inherit: style.inherit,
    backgroundColor: style.backgroundColor,
    fontSize: style.fontSize,
    fontWeight: style.fontWeight,
    fontStyle: style.fontStyle,
    letterSpacing: style.letterSpacing,
    wordSpacing: style.wordSpacing,
    textBaseline: style.textBaseline,
    height: style.height,
    leadingDistribution: style.leadingDistribution,
    locale: style.locale,
    foreground: foreground,
    background: style.background,
    shadows: style.shadows,
    fontFeatures: style.fontFeatures,
    fontVariations: style.fontVariations,
    decoration: style.decoration,
    decorationColor: style.decorationColor,
    decorationStyle: style.decorationStyle,
    decorationThickness: style.decorationThickness,
    debugLabel: style.debugLabel,
    fontFamily: style.fontFamily,
    fontFamilyFallback: style.fontFamilyFallback,
    overflow: style.overflow,
  );
}

class _SlantedGradientTransform extends GradientTransform {
  const _SlantedGradientTransform(this.percent);

  final double percent;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final double width = bounds.width;
    final double translation = -width + (2 * width * percent);
    final Matrix4 matrix = Matrix4.translationValues(translation, 0.0, 0.0);
    matrix.setEntry(0, 1, -0.35); // Slanted skewX(-0.35) shimmer effect
    return matrix;
  }
}
