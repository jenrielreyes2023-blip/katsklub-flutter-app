import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../services/auth_service.dart';
import 'user_avatar_with_frame.dart';

/// Compact, interactive microphone seat widget with SVG badges and ambient speaking ring
class VoiceSeatWidget extends StatelessWidget {
  const VoiceSeatWidget({
    super.key,
    required this.seat,
    this.isHost = false,
    this.isAway = false,
    this.onTap,
  });

  final VoiceSeat seat;
  final bool isHost;
  final bool isAway;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final user = seat.user;
    final currentUser = AuthService().currentUser;
    final isMe = currentUser != null && currentUser.id.toString() == user?.id.toString();
    // The local user on their own active device is never away/OUT
    final effectiveAway = isAway && !isMe;
    final effectiveAvatarFrame = (user?.avatarFrame != null && user!.avatarFrame!.isNotEmpty)
        ? user.avatarFrame
        : (isMe ? currentUser.avatarFrame : null);
    final hasFrame = effectiveAvatarFrame != null && effectiveAvatarFrame.isNotEmpty;

    final isSpeaking = user != null && (!effectiveAway) && !seat.isMuted && seat.soundLevel > 6.0;

    final avatarSize = isHost ? 58.w : 46.w;
    final rippleSize = isHost
        ? (hasFrame ? 92.w : 84.w)
        : (hasFrame ? 74.w : 68.w);

    final seatWidth = isHost ? 84.w : 54.w;

    return RepaintBoundary(
      child: SizedBox(
        width: seatWidth,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
          // Avatar or Empty Slot with sound wave ripple (Fixed footprint prevents layout shift)
          SizedBox(
            width: avatarSize,
            height: avatarSize,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Dual glass-white expanding soundwave ripples (works cleanly on any VR theme color)
                if (isSpeaking)
                  Positioned(
                    left: (avatarSize - rippleSize) / 2,
                    top: (avatarSize - rippleSize) / 2,
                    width: rippleSize,
                    height: rippleSize,
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: _GlassSoundWaveRipple(
                          avatarRadius: avatarSize / 2,
                          maxRadius: rippleSize / 2,
                        ),
                      ),
                    ),
                  ),

              // Main Avatar or Empty Seat
              if (user != null)
                Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Opacity(
                      opacity: isHost && effectiveAway ? 0.35 : 1.0,
                      child: UserAvatarWithFrame(
                        avatarUrl: user.avatarUrl,
                        avatarFrame: effectiveAvatarFrame,
                        radius: avatarSize / 2,
                        preserveLayoutFootprint: true,
                        border: isHost
                            ? null
                            : Border.all(
                                color: isSpeaking
                                    ? Colors.white.withValues(alpha: 0.72)
                                    : Colors.white.withValues(alpha: 0.2),
                                width: 1.5,
                              ),
                        initials: user.fullName.isNotEmpty
                            ? user.fullName[0].toUpperCase()
                            : (user.username.isNotEmpty
                                ? user.username[0].toUpperCase()
                                : '?'),
                      ),
                    ),
                    if (isHost && effectiveAway)
                      Container(
                        width: avatarSize,
                        height: avatarSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.58),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'OUT',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.white.withValues(alpha: 0.95),
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                            shadows: const [
                              Shadow(
                                color: Colors.black,
                                blurRadius: 6,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                )
              else if (seat.isLocked)
                Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF26272C),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.1),
                      width: 1.0,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.lock_rounded,
                      color: Colors.white30,
                      size: 16,
                    ),
                  ),
                )
              else
                Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF26272C),
                    border: Border.all(
                      color: const Color(0xFFC4A484),
                      width: 1.2,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                      size: 20.r,
                    ),
                  ),
                ),

              // Muted Sign Badge (Prominent red circular badge on avatar)
              if (seat.isMuted && user != null)
                Positioned(
                  bottom: -1,
                  right: -1,
                  child: Container(
                    padding: EdgeInsets.all(isHost ? 3.5 : 2.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF0F1015), width: 1.8),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.55),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.mic_off_rounded,
                      color: Colors.white,
                      size: isHost ? 12.r : 10.r,
                    ),
                  ),
                ),
            ],
          ),
        ),

        // User Name or Seat Status (WePlay style)
        if (isHost) ...[
          if (user != null) ...[
            SizedBox(height: 4.h),
            SizedBox(
              width: seatWidth,
              height: 16.h,
              child: Text(
                user.fullName.isNotEmpty ? user.fullName : user.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w400,
                  fontFamily: 'SF Pro Rounded',
                  color: effectiveAway ? Colors.white38 : Colors.white,
                ),
              ),
            ),
          ] else ...[
            SizedBox(width: seatWidth, height: 20.h),
          ],
        ] else if (user != null) ...[
          SizedBox(height: 4.h),
          SizedBox(
            width: 54.w,
            height: 15.h,
            child: Text(
              user.fullName.isNotEmpty ? user.fullName : user.username,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.sp,
                fontWeight: FontWeight.w400,
                color: Colors.white,
              ),
            ),
          ),
        ] else if (seat.isLocked) ...[
          SizedBox(height: 4.h),
          SizedBox(
            width: 54.w,
            height: 15.h,
            child: Text(
              'Locked',
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.sp,
                color: Colors.white30,
              ),
            ),
          ),
        ] else ...[
          // Empty seats in WePlay style do not have text underneath to keep UI pristine (Fixed footprint prevents layout shift)
          SizedBox(width: 54.w, height: 19.h),
        ],
        ],
      ),
    ),
    ),
    );
  }
}

/// Smooth dual-ring glass-white expanding soundwave ripple for active speakers.
class _GlassSoundWaveRipple extends StatefulWidget {
  const _GlassSoundWaveRipple({
    required this.avatarRadius,
    required this.maxRadius,
  });

  final double avatarRadius;
  final double maxRadius;

  @override
  State<_GlassSoundWaveRipple> createState() => _GlassSoundWaveRippleState();
}

class _GlassSoundWaveRippleState extends State<_GlassSoundWaveRipple>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GlassWavePainter(
        animation: _controller,
        baseRadius: widget.avatarRadius,
        maxRadius: widget.maxRadius,
      ),
    );
  }
}

class _GlassWavePainter extends CustomPainter {
  _GlassWavePainter({
    required this.animation,
    required this.baseRadius,
    required this.maxRadius,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final double baseRadius;
  final double maxRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final t = animation.value;

    // Two staggered concentric glass-white waves (phase 0.0 and 0.5)
    for (int i = 0; i < 2; i++) {
      final rawPhase = (t + i * 0.5) % 1.0;
      final eased = Curves.easeOut.transform(rawPhase);
      final radius = baseRadius + (maxRadius - baseRadius) * eased;
      final fade = (1.0 - eased).clamp(0.0, 1.0);

      // Soft frosted glass-white aura fill
      final fillPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.10 * fade)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, radius, fillPaint);

      // Crisp glass-white wave ring stroke
      final strokePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.58 * fade)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawCircle(center, radius, strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlassWavePainter oldDelegate) =>
      oldDelegate.baseRadius != baseRadius || oldDelegate.maxRadius != maxRadius;
}
