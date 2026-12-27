import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import 'special_name_text.dart';
import 'user_avatar_with_frame.dart';
import 'voice_room_gift_jackpot_label.dart';

/// Compact left-side gift banner with a slanted right edge (live-room style).
///
/// Plays its slide-in + fade entrance ONCE when mounted for a (sender, receiver,
/// gift) tuple. Subsequent combo increments update only the popping multiplier
/// on the right while keeping the sender/receiver/avatar card completely steady.
class VoiceRoomSlantedGiftBanner extends StatefulWidget {
  const VoiceRoomSlantedGiftBanner({
    super.key,
    required this.sender,
    required this.receiver,
    required this.gift,
    this.comboCount = 1,
    this.jackpotCoins = 0,
    this.jackpotToken = 0,
  });

  final VoiceRoomUser? sender;
  final VoiceRoomUser? receiver;
  final VoiceRoomGift gift;
  final int comboCount;

  /// Shown beside the combo count when above 0; a new token plays the animation again.
  final int jackpotCoins;
  final int jackpotToken;

  @override
  State<VoiceRoomSlantedGiftBanner> createState() => _VoiceRoomSlantedGiftBannerState();
}

class _VoiceRoomSlantedGiftBannerState extends State<VoiceRoomSlantedGiftBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enterController;
  late final Animation<double> _enterCurve;

  @override
  void initState() {
    super.initState();
    _enterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _enterCurve = CurvedAnimation(
      parent: _enterController,
      curve: Curves.easeOutCubic,
    );
    _enterController.forward();
  }

  @override
  void dispose() {
    _enterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sender = widget.sender;
    final receiver = widget.receiver;
    final gift = widget.gift;
    final senderName = sender?.fullName.isNotEmpty == true
        ? sender!.fullName
        : (sender?.username ?? 'User');
    final receiverName = receiver?.fullName.isNotEmpty == true
        ? receiver!.fullName
        : (receiver?.username ?? 'User');
    final effectiveCombo = widget.comboCount < 1 ? 1 : widget.comboCount;

    final bannerRow = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Isolate the static sender/receiver/gift card so the popping combo
        // multiplier never repaints or jitters the username/avatar.
        RepaintBoundary(
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerRight,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 220.w),
                child: CustomPaint(
                  painter: _SlantedBannerBorderPainter(
                    slant: 14.w,
                    borderColor: const Color(0xFFFFD166).withValues(alpha: 0.45),
                  ),
                  child: ClipPath(
                    clipper: _SlantedBannerClipper(slant: 14.w),
                    child: Container(
                      // Extra right padding reserves space for the gift icon sitting outside ClipPath
                      padding: EdgeInsets.fromLTRB(10.w, 5.h, 42.w, 5.h),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            const Color(0xFF2E1065).withValues(alpha: 0.92),
                            const Color(0xFF701A75).withValues(alpha: 0.88),
                            const Color(0xFF9D174D).withValues(alpha: 0.82),
                          ],
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          UserAvatarWithFrame(
                            avatarUrl: sender?.avatarUrl ?? '',
                            avatarFrame: sender?.avatarFrame,
                            radius: 13.r,
                            preserveLayoutFootprint: true,
                            border: Border.all(
                              color: const Color(0xFFFFD166).withValues(alpha: 0.8),
                              width: 1.0,
                            ),
                            initials: senderName.isNotEmpty
                                ? senderName[0].toUpperCase()
                                : '?',
                          ),
                          SizedBox(width: 6.w),
                          Flexible(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SpecialNameText(
                                  username: sender?.username ?? '',
                                  roleTitle: sender?.roleTitle,
                                  displayName: senderName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w400,
                                    height: 1.15,
                                  ),
                                ),
                                SizedBox(height: 1.h),
                                RichText(
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  text: TextSpan(
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      fontSize: 9.sp,
                                      fontWeight: FontWeight.w400,
                                      height: 1.15,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: 'Sent ',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.82),
                                        ),
                                      ),
                                      if (receiver != null &&
                                          SpecialNameText.isSpecial(
                                              receiver.username))
                                        WidgetSpan(
                                          alignment:
                                              PlaceholderAlignment.baseline,
                                          baseline: TextBaseline.alphabetic,
                                          child: SpecialNameText(
                                            username: receiver.username,
                                            roleTitle: receiver.roleTitle,
                                            displayName: receiverName,
                                            style: TextStyle(
                                              fontFamily: 'SF Pro Rounded',
                                              color: Colors.white,
                                              fontSize: 9.sp,
                                              fontWeight: FontWeight.w400,
                                              height: 1.15,
                                            ),
                                          ),
                                        )
                                      else
                                        TextSpan(
                                          text: receiverName,
                                          style: const TextStyle(
                                            color: Colors.white,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Gift icon rendered OUTSIDE ClipPath so Android Impeller never clips/drops it
              Positioned(
                right: 10.w,
                child: gift.imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: gift.imageUrl,
                        width: 32.r,
                        height: 32.r,
                        fadeInDuration: Duration.zero,
                        fadeOutDuration: Duration.zero,
                        fit: BoxFit.contain,
                        errorWidget: (_, __, ___) => Text(
                          gift.emoji,
                          style: TextStyle(fontSize: 20.sp),
                        ),
                      )
                    : Text(
                        gift.emoji,
                        style: TextStyle(fontSize: 20.sp),
                      ),
              ),
            ],
          ),
        ),
        // Popping combo multiplier right beside the slanted edge (x1, x2, x3...)
        SizedBox(width: 4.w),
        RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            key: ValueKey('combo_pop_$effectiveCombo'),
            tween: Tween<double>(begin: 1.45, end: 1.0),
            duration: const Duration(milliseconds: 300),
            curve: Curves.elasticOut,
            builder: (context, scale, child) {
              return Transform.scale(scale: scale, child: child);
            },
            child: Text(
              'x$effectiveCombo',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFFFFD166),
                fontSize: 17.sp,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                shadows: [
                  Shadow(
                    color: const Color(0xFF9D174D).withValues(alpha: 0.9),
                    blurRadius: 6,
                    offset: const Offset(0, 1.5),
                  ),
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.75),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.jackpotCoins > 0) ...[
          SizedBox(width: 6.w),
          VoiceRoomGiftJackpotLabel(
            key: ValueKey('jackpot_${widget.jackpotToken}'),
            coins: widget.jackpotCoins,
          ),
        ],
      ],
    );

    return AnimatedBuilder(
      animation: _enterCurve,
      child: bannerRow,
      builder: (_, child) {
        final v = _enterCurve.value;
        if (v >= 0.999) return child!;
        return Transform.translate(
          offset: Offset(-60.w * (1.0 - v), 0),
          child: Opacity(opacity: v.clamp(0.0, 1.0), child: child),
        );
      },
    );
  }
}

/// Floating circular rapid-tap Gift Combo button with a 5-second countdown ring.
class VoiceRoomGiftComboButton extends StatefulWidget {
  const VoiceRoomGiftComboButton({
    super.key,
    required this.gift,
    required this.sessionToken,
    required this.onTap,
  });

  final VoiceRoomGift gift;
  final int sessionToken;
  final VoidCallback onTap;

  @override
  State<VoiceRoomGiftComboButton> createState() => _VoiceRoomGiftComboButtonState();
}

class _VoiceRoomGiftComboButtonState extends State<VoiceRoomGiftComboButton>
    with TickerProviderStateMixin {
  late final AnimationController _countdownController;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _countdownController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
      lowerBound: 0.0,
      upperBound: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant VoiceRoomGiftComboButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sessionToken != oldWidget.sessionToken) {
      _countdownController
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _countdownController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _handleTap() {
    _pulseController.forward(from: 0.0).then((_) {
      if (mounted) _pulseController.reverse();
    });
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final size = 60.w;
    final coinLabel = widget.gift.coins.truncateToDouble() == widget.gift.coins
        ? widget.gift.coins.toInt().toString()
        : widget.gift.coins.toStringAsFixed(0);

    return GestureDetector(
      onTap: _handleTap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_countdownController, _pulseController]),
        builder: (context, child) {
          final scale = 1.0 - (_pulseController.value * 0.12);
          final progress = 1.0 - _countdownController.value;
          return Transform.scale(
            scale: scale,
            child: SizedBox(
              width: size,
              height: size,
              child: CustomPaint(
                painter: _ComboCountdownRingPainter(
                  progress: progress,
                  trackColor: Colors.white.withValues(alpha: 0.18),
                  progressColor: const Color(0xFFFFD166),
                ),
                child: Padding(
                  padding: EdgeInsets.all(3.5.r),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFFF4D8D),
                          Color(0xFFBE185D),
                          Color(0xFF701A75),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFFF4D8D).withValues(alpha: 0.50),
                          blurRadius: 14,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (widget.gift.imageUrl.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: widget.gift.imageUrl,
                            width: 21.r,
                            height: 21.r,
                            fit: BoxFit.contain,
                            errorWidget: (_, __, ___) => Text(
                              widget.gift.emoji,
                              style: TextStyle(fontSize: 16.sp, height: 1.0),
                            ),
                          )
                        else
                          Text(
                            widget.gift.emoji,
                            style: TextStyle(fontSize: 16.sp, height: 1.0),
                          ),
                        SizedBox(height: 1.h),
                        Text(
                          'COMBO',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.white,
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                            height: 1.05,
                          ),
                        ),
                        Text(
                          '🪙$coinLabel',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFFFFD166),
                            fontSize: 8.sp,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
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

class _ComboCountdownRingPainter extends CustomPainter {
  const _ComboCountdownRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 1.8;
    const strokeWidth = 3.0;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ComboCountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Floating 3D image gift animation (used for Red Rose, Cat Fish, and other image-based gifts):
/// Rises smoothly with fade-in to center -> immediately drops with fade-out (never interrupted by combos).
class VoiceRoomFloatingImageGiftOverlay extends StatefulWidget {
  const VoiceRoomFloatingImageGiftOverlay({
    super.key,
    required this.gift,
    this.clearTop,
    this.onCompleted,
  });

  final VoiceRoomGift gift;

  /// Global y the gift stays below, so it does not cover the combo count. Centred without it.
  final double? Function()? clearTop;
  final VoidCallback? onCompleted;

  @override
  State<VoiceRoomFloatingImageGiftOverlay> createState() =>
      _VoiceRoomFloatingImageGiftOverlayState();
}

class _VoiceRoomFloatingImageGiftOverlayState
    extends State<VoiceRoomFloatingImageGiftOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double? _lowered;

  /// How far below the centre the gift plays: under [VoiceRoomFloatingImageGiftOverlay.clearTop],
  /// but on a short screen never down over the buttons at the bottom.
  double _lowerBy() {
    final box = context.findRenderObject();
    final top = widget.clearTop?.call();
    if (top == null || box is! RenderBox || !box.hasSize) return 0;
    final middle = box.size.height / 2;
    final half = 66.w; // of the gift picture at its largest
    final wanted = top - box.localToGlobal(Offset.zero).dy + half + 6.h - middle;
    return wanted.clamp(0.0, math.max(0.0, middle - half - 56.h));
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onCompleted?.call();
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // The first frame is still transparent; the places on the screen are known after it
        if (t > 0) _lowered ??= _lowerBy();

        // Phase 1 (0.00 -> 0.36): Rise smoothly (+66.h -> 0) & fade in (0 -> 1)
        // Phase 2 (0.36 -> 0.44): Brief peak at top
        // Phase 3 (0.44 -> 1.00): Immediately drop downward (0 -> +92.h) & fade out (1 -> 0)
        double dy;
        double opacity;
        double scale;
        double angle;

        if (t < 0.36) {
          final p = Curves.easeOutCubic.transform(t / 0.36);
          dy = 66.h * (1.0 - p);
          opacity = Curves.easeOut.transform((t / 0.28).clamp(0.0, 1.0));
          scale = 0.74 + (0.28 * p); // 0.74 -> 1.02
          angle = -0.09 * (1.0 - p);
        } else if (t < 0.44) {
          final p = (t - 0.36) / 0.08;
          dy = -3.h * math.sin(p * math.pi);
          opacity = 1.0;
          scale = 1.02;
          angle = 0.01 * p;
        } else {
          final p = Curves.easeInCubic.transform((t - 0.44) / 0.56);
          dy = 92.h * p;
          opacity = (1.0 - Curves.easeIn.transform(p)).clamp(0.0, 1.0);
          scale = 1.02 - (0.18 * p);
          angle = 0.01 + (0.14 * p);
        }

        final glowOpacity = (opacity * 0.65).clamp(0.0, 1.0);
        final isRose = widget.gift.id == 'gift_rose';
        final primaryGlow = isRose ? const Color(0xFFFF2E63) : const Color(0xFF38BDF8);
        final secondaryGlow = isRose ? const Color(0xFFFF6B9D) : const Color(0xFFFBBF24);
        final sparkleAlt = isRose ? const Color(0xFFFFB3CE) : const Color(0xFF7DD3FC);

        return Center(
          child: Transform.translate(
            offset: Offset(0, dy + (_lowered ?? 0)),
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.rotate(
                angle: angle,
                child: Transform.scale(
                  scale: scale,
                  child: SizedBox(
                    width: 170.w,
                    height: 170.w,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Soft radial aura behind the gift image
                        Container(
                          width: 150.w,
                          height: 150.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                primaryGlow.withValues(alpha: 0.42 * glowOpacity),
                                secondaryGlow.withValues(alpha: 0.18 * glowOpacity),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.55, 1.0],
                            ),
                          ),
                        ),
                        // Tiny subtle sparkles orbiting the gift
                        for (int i = 0; i < 6; i++)
                          Builder(
                            builder: (_) {
                              final baseAngle = (i * math.pi / 3) + (t * 0.9);
                              final dist = (48.w + (i.isEven ? 12.w : 4.w)) *
                                  (0.8 + 0.25 * math.sin(t * math.pi));
                              final sx = math.cos(baseAngle) * dist;
                              final sy = math.sin(baseAngle) * dist;
                              final sparkleAlpha =
                                  (0.35 + 0.65 * math.sin((t * math.pi * 2) + i).abs()) * opacity;
                              return Transform.translate(
                                offset: Offset(sx, sy),
                                child: Icon(
                                  Icons.auto_awesome_rounded,
                                  size: i.isEven ? 12.r : 9.r,
                                  color: (i.isEven ? const Color(0xFFFFD166) : sparkleAlt)
                                      .withValues(alpha: sparkleAlpha.clamp(0.0, 1.0)),
                                ),
                              );
                            },
                          ),
                        // Gift 3D image centered
                        CachedNetworkImage(
                          imageUrl: widget.gift.imageUrl,
                          width: 124.w,
                          height: 124.w,
                          fit: BoxFit.contain,
                          errorWidget: (_, __, ___) => Text(
                            widget.gift.emoji,
                            style: TextStyle(fontSize: 92.sp, height: 1.0),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SlantedBannerClipper extends CustomClipper<Path> {
  const _SlantedBannerClipper({required this.slant});
  final double slant;

  @override
  Path getClip(Size size) {
    final s = slant.clamp(0.0, size.width * 0.25);
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width - s, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant _SlantedBannerClipper oldClipper) =>
      oldClipper.slant != slant;
}

class _SlantedBannerBorderPainter extends CustomPainter {
  const _SlantedBannerBorderPainter({
    required this.slant,
    required this.borderColor,
  });
  final double slant;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = slant.clamp(0.0, size.width * 0.25);
    // Open on the left edge (no left border line) so it emerges cleanly from the screen side
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width - s, size.height)
      ..lineTo(0, size.height);
    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SlantedBannerBorderPainter oldDelegate) =>
      oldDelegate.slant != slant || oldDelegate.borderColor != borderColor;
}
