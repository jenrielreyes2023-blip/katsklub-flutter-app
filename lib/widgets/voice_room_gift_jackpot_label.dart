import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// "JACKPOT +2,346" beside the combo count: bursts in with gold sparks, then a light runs over it.
class VoiceRoomGiftJackpotLabel extends StatefulWidget {
  const VoiceRoomGiftJackpotLabel({super.key, required this.coins});

  final int coins;

  @override
  State<VoiceRoomGiftJackpotLabel> createState() => _VoiceRoomGiftJackpotLabelState();
}

class _VoiceRoomGiftJackpotLabelState extends State<VoiceRoomGiftJackpotLabel> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  late final Animation<double> _pop = Tween<double>(begin: 0.2, end: 1).animate(
    CurvedAnimation(parent: _controller, curve: const Interval(0, 0.32, curve: Curves.elasticOut)),
  );
  late final Animation<double> _sparks =
      CurvedAnimation(parent: _controller, curve: const Interval(0.02, 0.45, curve: Curves.easeOutCubic));

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _grouped(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

  @override
  Widget build(BuildContext context) {
    TextStyle style(double size) => TextStyle(
          fontFamily: 'SF Pro Rounded',
          color: Colors.white,
          fontSize: size,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
          height: 1.05,
        );

    // At most what is left beside the banner on a narrow phone
    final text = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 80.w),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        // The slanted letters reach outside their own box: room for them inside the light
        child: Padding(
          padding: EdgeInsets.only(right: 4.w, bottom: 2.5.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('JACKPOT', style: style(11.sp)),
              Text('+${_grouped(widget.coins)}', style: style(16.sp)),
            ],
          ),
        ),
      ),
    );

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: text,
        builder: (_, child) {
          // Two passes of light after the burst
          final light = ((_controller.value - 0.3) / 0.7).clamp(0.0, 1.0) * 2 % 1.0;
          final x = -1.6 + light * 3.2;
          return CustomPaint(
            painter: _SparksPainter(_sparks.value),
            child: Transform.scale(
              scale: _pop.value,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8.r),
                  gradient: const LinearGradient(colors: [Color(0xE6B45309), Color(0xE6BE123C)]),
                  border: Border.all(color: const Color(0xFFFFE08A), width: 1),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(6.w, 2.5.h, 2.w, 0),
                  child: ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (rect) => LinearGradient(
                      begin: Alignment(x - 0.6, -0.3),
                      end: Alignment(x + 0.6, 0.3),
                      colors: const [Color(0xFFFFD84D), Colors.white, Color(0xFFFFD84D)],
                    ).createShader(rect),
                    child: child,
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

/// Gold sparks flying out from behind the label, once.
class _SparksPainter extends CustomPainter {
  _SparksPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final center = size.center(Offset.zero);
    final paint = Paint();
    for (var i = 0; i < 16; i++) {
      final angle = i * math.pi / 8 + (i.isEven ? 0 : 0.12);
      final reach = 0.55 + (i.isEven ? 0.45 : 0.2) * t;
      final offset = Offset(math.cos(angle) * size.width * reach, math.sin(angle) * size.height * (reach + 0.4 * t));
      paint.color = (i % 3 == 0 ? Colors.white : const Color(0xFFFFD84D)).withValues(alpha: 1 - t);
      canvas.drawCircle(center + offset, (i.isEven ? 2.6 : 1.8) * (1 - t * 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_SparksPainter old) => old.t != t;
}
