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
    final textWidget = Text(
      widget.text,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textAlign: widget.textAlign,
      style: widget.style.copyWith(
        color: Colors.white, // Required for ShaderMask to apply fully
      ),
    );

    if (_reduceMotion) {
      return ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) {
          return const LinearGradient(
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
          ).createShader(bounds);
        },
        child: textWidget,
      );
    }

    final clock = SharedShimmerClock.rainbow;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: clock,
        child: textWidget,
        builder: (context, child) {
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) {
              return LinearGradient(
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
              ).createShader(bounds);
            },
            child: child,
          );
        },
      ),
    );
  }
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
