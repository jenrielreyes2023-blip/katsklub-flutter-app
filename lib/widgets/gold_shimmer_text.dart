import 'package:flutter/material.dart';

import '../utils/motion_prefs.dart';
import '../utils/shimmer_clock.dart';

class GoldShimmerText extends StatefulWidget {
  const GoldShimmerText({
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
  State<GoldShimmerText> createState() => _GoldShimmerTextState();
}

class _GoldShimmerTextState extends State<GoldShimmerText> {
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
      SharedShimmerClock.gold.retain();
    } else if (!shouldAnimate && _subscribed) {
      _subscribed = false;
      SharedShimmerClock.gold.release();
    }
  }

  @override
  void dispose() {
    if (_subscribed) {
      _subscribed = false;
      SharedShimmerClock.gold.release();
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
        color: Colors.white, // Overridden by ShaderMask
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
              Color(0xFFD4AF37), // Metallic Gold
              Color(0xFFFFDF73), // Sparkling Golden Yellow
              Color(0xFFFFD700), // Pure Gold
              Color(0xFFD4AF37), // Metallic Gold
            ],
            stops: [0.0, 0.35, 0.65, 1.0],
          ).createShader(bounds);
        },
        child: textWidget,
      );
    }

    final clock = SharedShimmerClock.gold;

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
                  Color(0xFFD4AF37), // Metallic Gold
                  Color(0xFFFFDF73), // Sparkling Golden Yellow
                  Color(0xFFFFD700), // Pure Gold
                  Color(0xFFFFDF73), // Sparkling Golden Yellow
                  Color(0xFFD4AF37), // Metallic Gold
                ],
                stops: const [0.0, 0.35, 0.5, 0.65, 1.0],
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
