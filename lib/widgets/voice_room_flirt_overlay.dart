import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Floating heart burst + rose banner overlay when someone sends a Flirt in the room.
class VoiceRoomFlirtOverlay extends StatefulWidget {
  const VoiceRoomFlirtOverlay({
    super.key,
    required this.senderName,
    required this.receiverName,
  });

  final String senderName;
  final String receiverName;

  @override
  State<VoiceRoomFlirtOverlay> createState() => _VoiceRoomFlirtOverlayState();
}

class _VoiceRoomFlirtOverlayState extends State<VoiceRoomFlirtOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const _heartCount = 14;
  late final List<_HeartParticle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    _particles = List.generate(_heartCount, (i) {
      return _HeartParticle(
        startX: 0.15 + rng.nextDouble() * 0.70,
        driftX: (rng.nextDouble() - 0.5) * 0.18,
        delay: rng.nextDouble() * 0.32,
        size: 16.0 + rng.nextDouble() * 18.0,
        rotation: (rng.nextDouble() - 0.5) * 0.6,
        color: i.isEven ? const Color(0xFFFF4D8D) : const Color(0xFFFF85B3),
      );
    });

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // Banner fades in quickly, stays visible, then fades out cleanly
        final bannerOpacity = t < 0.12
            ? (t / 0.12)
            : (t > 0.80 ? ((1.0 - t) / 0.20).clamp(0.0, 1.0) : 1.0);
        final bannerScale = t < 0.15
            ? Curves.easeOutBack.transform((t / 0.15).clamp(0.0, 1.0))
            : 1.0;

        return Stack(
          children: [
            // Floating hearts rising from lower-mid screen
            for (final p in _particles)
              Builder(
                builder: (_) {
                  final localT =
                      ((t - p.delay) / (1.0 - p.delay)).clamp(0.0, 1.0);
                  if (localT <= 0.0 || localT >= 1.0) {
                    return const SizedBox.shrink();
                  }
                  final y = size.height * (0.72 - localT * 0.52);
                  final x = size.width *
                      (p.startX + math.sin(localT * math.pi * 2) * p.driftX);
                  final opacity = localT < 0.18
                      ? localT / 0.18
                      : (1.0 - ((localT - 0.55) / 0.45).clamp(0.0, 1.0));
                  final scale = 0.65 + Curves.easeOut.transform(localT) * 0.55;

                  return Positioned(
                    left: x - p.size / 2,
                    top: y - p.size / 2,
                    child: Opacity(
                      opacity: opacity.clamp(0.0, 1.0),
                      child: Transform.rotate(
                        angle: p.rotation,
                        child: Transform.scale(
                          scale: scale,
                          child: Icon(
                            Icons.favorite_rounded,
                            color: p.color,
                            size: p.size,
                            shadows: [
                              Shadow(
                                color: p.color.withValues(alpha: 0.6),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Top floating flirt pill banner
            Positioned(
              top: 108.h,
              left: 24.w,
              right: 24.w,
              child: Center(
                child: Opacity(
                  opacity: bannerOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: bannerScale,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14.w,
                        vertical: 8.h,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF831843), Color(0xFFBE185D), Color(0xFFEC4899)],
                        ),
                        borderRadius: BorderRadius.circular(24.r),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF4D8D).withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 16.r,
                          ),
                          SizedBox(width: 6.w),
                          Flexible(
                            child: Text(
                              '${widget.senderName} flirted with ${widget.receiverName}!',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeartParticle {
  final double startX;
  final double driftX;
  final double delay;
  final double size;
  final double rotation;
  final Color color;

  const _HeartParticle({
    required this.startX,
    required this.driftX,
    required this.delay,
    required this.size,
    required this.rotation,
    required this.color,
  });
}
