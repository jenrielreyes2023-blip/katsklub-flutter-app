import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:lottie/lottie.dart';
import '../models/voice_room.dart';
import '../services/auth_service.dart';
import '../services/emoji_effect_service.dart';
import '../services/voice_room_controller.dart';
import '../utils/emoji_presentation.dart';
import 'special_name_text.dart';
import 'user_avatar_with_frame.dart';

/// Compact, interactive microphone seat widget with SVG badges and ambient speaking ring
class VoiceSeatWidget extends StatelessWidget {
  const VoiceSeatWidget({
    super.key,
    required this.seat,
    this.isHost = false,
    this.isAway = false,
    this.compact = false,
    this.onTap,
  });

  final VoiceSeat seat;
  final bool isHost;
  final bool isAway;
  final bool compact;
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

    // Continuous wave ripple on the seat of whoever is currently playing music
    final vrCtrl = VoiceRoomController();
    final activeTrack = vrCtrl.roomCdnTrack;
    final activeTrackOwnerId = activeTrack?.addedByUserId?.toString().trim();
    final seatUserId = user?.id.toString().trim();
    final isMusicDjPlaying = user != null &&
        !effectiveAway &&
        vrCtrl.isRoomMusicPlaying &&
        activeTrack != null &&
        ((activeTrackOwnerId != null &&
                activeTrackOwnerId.isNotEmpty &&
                seatUserId == activeTrackOwnerId) ||
            ((activeTrackOwnerId == null || activeTrackOwnerId.isEmpty) && isHost));

    // Host's Zego stream mixes Aux music for the room; when another user is the
    // active music DJ, suppress Aux-polluted host soundLevel ripples so the wave
    // stays strictly on the user who played the track.
    final isHostStreamingOtherDjAux = isHost &&
        vrCtrl.isRoomMusicPlaying &&
        activeTrack != null &&
        !isMusicDjPlaying &&
        activeTrackOwnerId != null &&
        activeTrackOwnerId.isNotEmpty;

    final isSpeaking = user != null &&
        (!effectiveAway) &&
        !seat.isMuted &&
        !isHostStreamingOtherDjAux &&
        seat.soundLevel > 6.0;

    final isWaveActive = isSpeaking || isMusicDjPlaying;
    final shouldForceStopWave = effectiveAway ||
        (!isMusicDjPlaying && (seat.isMuted || isHostStreamingOtherDjAux));

    final avatarSize = compact ? 29.w : (isHost ? 52.w : 42.w);
    final rippleSize = compact
        ? (hasFrame ? 43.w : 39.w)
        : (isHost
            ? (hasFrame ? 84.w : 76.w)
            : (hasFrame ? 68.w : 62.w));

    final seatWidth = compact ? 34.w : (isHost ? 74.w : 50.w);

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
                // Dual glass-white expanding soundwave ripples (always finishes full wave unless mic is muted/off)
                if (user != null)
                  Positioned(
                    left: (avatarSize - rippleSize) / 2,
                    top: (avatarSize - rippleSize) / 2,
                    width: rippleSize,
                    height: rippleSize,
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: _GlassSoundWaveRipple(
                          isSpeaking: isWaveActive,
                          forceStop: shouldForceStopWave,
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
                                color: isWaveActive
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
                            fontSize: compact ? 8.5.sp : 11.sp,
                            fontWeight: FontWeight.w900,
                            letterSpacing: compact ? 0.6 : 1.2,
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
                    // Ephemeral Google Noto Lottie reaction on this seat's avatar circle
                    ValueListenableBuilder<Map<int, ({String id, String emoji})>>(
                      valueListenable:
                          VoiceRoomController().seatReactionsNotifier,
                      builder: (context, reactions, _) {
                        final seatKey = isHost ? 99 : seat.seatIndex;
                        final active = reactions[seatKey];
                        if (active == null) return const SizedBox.shrink();
                        return IgnorePointer(
                          child: _SeatNotoReactionBadge(
                            key: ValueKey('seat_react_${seatKey}_${active.id}'),
                            emoji: active.emoji,
                            size: avatarSize * 0.95,
                          ),
                        );
                      },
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
                  child: Center(
                    child: Icon(
                      Icons.lock_rounded,
                      color: Colors.white30,
                      size: compact ? 11.5.r : (isHost ? 16.r : 14.5.r),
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
                      size: compact ? 13.5.r : (isHost ? 19.r : 17.5.r),
                    ),
                  ),
                ),

              // Muted Sign Badge (Prominent red circular badge on avatar or muted empty seat)
              // Red mic-off icon ONLY when force-muted by Host or Room Admin (never on self-mute)
              if (seat.isForceMuted && !seat.isLocked)
                Positioned(
                  bottom: -1,
                  right: -1,
                  child: Container(
                    padding: EdgeInsets.all(compact ? 2.0 : (isHost ? 3.5 : 2.5)),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF0F1015),
                        width: compact ? 1.4 : 1.8,
                      ),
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
                      size: compact ? 8.5.r : (isHost ? 12.r : 10.r),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // User Name or Seat Status (WePlay style)
        if (compact) ...[
          if (user != null) ...[
            SizedBox(height: 3.h),
            SizedBox(
              width: seatWidth,
              height: 13.h,
              child: Opacity(
                opacity: effectiveAway ? 0.45 : 1.0,
                child: SpecialNameText(
                  username: user.username,
                  roleTitle: user.roleTitle,
                  displayName:
                      user.fullName.isNotEmpty ? user.fullName : user.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 8.5.sp,
                    fontWeight: FontWeight.w400,
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ] else if (seat.isLocked) ...[
            SizedBox(height: 3.h),
            SizedBox(
              width: seatWidth,
              height: 13.h,
              child: Text(
                'Locked',
                maxLines: 1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 8.5.sp,
                  color: Colors.white30,
                ),
              ),
            ),
          ] else ...[
            SizedBox(width: seatWidth, height: 16.h),
          ],
        ] else if (isHost) ...[
          if (user != null) ...[
            SizedBox(height: 4.h),
            SizedBox(
              width: seatWidth,
              height: 16.h,
              child: Opacity(
                opacity: effectiveAway ? 0.45 : 1.0,
                child: SpecialNameText(
                  username: user.username,
                  roleTitle: user.roleTitle,
                  displayName:
                      user.fullName.isNotEmpty ? user.fullName : user.username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w400,
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ] else ...[
            SizedBox(width: seatWidth, height: 20.h),
          ],
        ] else if (user != null) ...[
          SizedBox(height: 4.h),
          SizedBox(
            width: seatWidth,
            height: 15.h,
            child: SpecialNameText(
              username: user.username,
              roleTitle: user.roleTitle,
              displayName:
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
            width: seatWidth,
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
          SizedBox(width: seatWidth, height: 19.h),
        ],
        ],
      ),
    ),
    ),
    );
  }
}

/// Smooth dual-ring glass-white expanding soundwave ripple for active speakers.
/// Always completes its full wave animation once triggered; only interrupts immediately if mic is muted/off.
class _GlassSoundWaveRipple extends StatefulWidget {
  const _GlassSoundWaveRipple({
    required this.isSpeaking,
    required this.forceStop,
    required this.avatarRadius,
    required this.maxRadius,
  });

  final bool isSpeaking;
  final bool forceStop;
  final double avatarRadius;
  final double maxRadius;

  @override
  State<_GlassSoundWaveRipple> createState() => _GlassSoundWaveRippleState();
}

class _GlassSoundWaveRippleState extends State<_GlassSoundWaveRipple>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _isAnimating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _controller.addStatusListener(_handleStatus);
    if (widget.isSpeaking && !widget.forceStop) {
      _startWave();
    }
  }

  void _startWave() {
    if (!_isAnimating) {
      _isAnimating = true;
    }
    _controller.forward(from: 0.0);
  }

  void _stopImmediately() {
    _controller.stop();
    _controller.reset();
    if (_isAnimating) {
      _isAnimating = false;
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed) {
      if (widget.isSpeaking && !widget.forceStop) {
        // Still detecting sound -> smoothly launch next full wave cycle
        _controller.forward(from: 0.0);
      } else {
        // Sound ended -> hide cleanly now that the wave finished naturally
        setState(() {
          _isAnimating = false;
        });
        _controller.reset();
      }
    }
  }

  @override
  void didUpdateWidget(covariant _GlassSoundWaveRipple oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.forceStop) {
      // Mic turned off / muted -> interrupt immediately
      if (_isAnimating || _controller.isAnimating) {
        _stopImmediately();
      }
      return;
    }
    if (widget.isSpeaking && !_controller.isAnimating) {
      // Any new sound detected -> start a full wave cycle
      _startWave();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAnimating || widget.forceStop) {
      return const SizedBox.shrink();
    }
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

    // Wave 1 runs from t=0.0..0.75, Wave 2 runs staggered from t=0.25..1.0 so both waves
    // start from the avatar edge and fully fade out to 0 by t=1.0 with zero snap!
    const starts = [0.0, 0.25];
    const span = 0.75;
    for (final start in starts) {
      if (t < start || t > start + span) continue;
      final local = ((t - start) / span).clamp(0.0, 1.0);
      final eased = Curves.easeOut.transform(local);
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

/// Ephemeral Google Noto Lottie emoji overlay rendered on top of a Voice Room
/// seat avatar circle. Plays one cycle (non-looping) inside a [RepaintBoundary]
/// with a static glyph fallback while downloading or on 404.
class _SeatNotoReactionBadge extends StatefulWidget {
  const _SeatNotoReactionBadge({
    required this.emoji,
    required this.size,
    super.key,
  });

  final String emoji;
  final double size;

  @override
  State<_SeatNotoReactionBadge> createState() => _SeatNotoReactionBadgeState();
}

class _SeatNotoReactionBadgeState extends State<_SeatNotoReactionBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lottieController;
  File? _file;
  bool _loaded = false;
  bool _hasError = false;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _lottieController = AnimationController(vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
    _resolve();
  }

  @override
  void dispose() {
    _lottieController.dispose();
    super.dispose();
  }

  void _resolve() {
    final service = EmojiEffectService.instance;
    final cached = service.getCachedNotoLottieFileSync(widget.emoji);
    if (cached != null) {
      _file = cached;
      return;
    }
    if (service.isNotoLottieKnownMissing(widget.emoji)) return;
    unawaited(() async {
      final resolved = await service.resolveNotoLottieFile(widget.emoji);
      if (!mounted || resolved == null) return;
      setState(() => _file = resolved);
    }());
  }

  Widget _staticFallback() {
    return Center(
      child: Text(
        ensureEmojiPresentation(widget.emoji),
        style: TextStyle(fontSize: widget.size * 0.68, height: 1.05),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    final mountLottie = file != null && !_hasError;
    return AnimatedScale(
      scale: _visible ? 1.0 : 0.65,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      child: AnimatedOpacity(
        opacity: _visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 160),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.36),
          ),
          alignment: Alignment.center,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!mountLottie || !_loaded) _staticFallback(),
              if (mountLottie)
                RepaintBoundary(
                  child: Lottie.file(
                    file,
                    controller: _lottieController,
                    width: widget.size * 0.88,
                    height: widget.size * 0.88,
                    fit: BoxFit.contain,
                    frameRate: const FrameRate(30),
                    renderCache: RenderCache.raster,
                    repeat: false,
                    animate: false,
                    onLoaded: (composition) {
                      if (!mounted) return;
                      _lottieController.duration = composition.duration;
                      setState(() => _loaded = true);
                      _lottieController.forward(from: 0);
                    },
                    errorBuilder: (_, __, ___) {
                      if (!_hasError) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) setState(() => _hasError = true);
                        });
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
