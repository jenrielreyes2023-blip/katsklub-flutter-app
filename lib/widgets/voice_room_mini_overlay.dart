import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../services/voice_room_controller.dart';
import '../services/auth_service.dart';
import '../screens/voice_room/voice_room_screen.dart';
import '../utils/update_checker.dart';

/// Global floating WePlay-style circular mini-player bubble for Voice Rooms (PIP)
class VoiceRoomMiniOverlay extends StatefulWidget {
  const VoiceRoomMiniOverlay({super.key});

  @override
  State<VoiceRoomMiniOverlay> createState() => _VoiceRoomMiniOverlayState();
}

class _VoiceRoomMiniOverlayState extends State<VoiceRoomMiniOverlay>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<({Offset? pos, bool dragging})> _dragNotifier =
      ValueNotifier((pos: null, dragging: false));
  late final AnimationController _spinController;
  bool _hasDragged = false;
  bool _isOpening = false;
  bool _wasMinimized = false;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    VoiceRoomController.onOpenActiveRoom = _maximizeAndOpenRoom;
    VoiceRoomController().addListener(_onControllerChange);
    _syncSpinState(VoiceRoomController());
  }

  @override
  void dispose() {
    if (VoiceRoomController.onOpenActiveRoom == _maximizeAndOpenRoom) {
      VoiceRoomController.onOpenActiveRoom = null;
    }
    VoiceRoomController().removeListener(_onControllerChange);
    _spinController.dispose();
    _dragNotifier.dispose();
    super.dispose();
  }

  void _syncSpinState(VoiceRoomController controller) {
    final shouldSpin = controller.isMinimized &&
        controller.currentRoom != null &&
        AuthService().currentUser != null;
    if (shouldSpin) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      if (_spinController.isAnimating) {
        _spinController.stop();
      }
    }
  }

  bool _leavingAccountMismatch = false;
  int? _lastRoomId;
  String? _lastCoverUrl;

  void _onControllerChange() {
    if (!mounted) return;
    final controller = VoiceRoomController();
    final isMin = controller.isMinimized;
    final room = controller.currentRoom;
    final roomId = room?.id;
    final coverUrl = room == null
        ? null
        : (room.coverUrl.trim().isNotEmpty
            ? room.coverUrl.trim()
            : room.host.avatarUrl.trim());

    _syncSpinState(controller);

    // Avoid rebuilding when overlay is hidden and stays hidden
    if (!isMin && !_wasMinimized) {
      _lastRoomId = roomId;
      _lastCoverUrl = coverUrl;
      return;
    }

    if (isMin && !_wasMinimized) {
      // Reset position to dock at the right edge when newly minimized
      _dragNotifier.value = (pos: null, dragging: false);
    }

    final changed = isMin != _wasMinimized ||
        roomId != _lastRoomId ||
        coverUrl != _lastCoverUrl;
    _wasMinimized = isMin;
    _lastRoomId = roomId;
    _lastCoverUrl = coverUrl;

    if (changed) {
      setState(() {});
    }
  }

  void _maximizeAndOpenRoom() {
    if (_isOpening) return;
    final controller = VoiceRoomController();
    controller.maximize();
    if (VoiceRoomScreen.isScreenOpen) {
      return;
    }
    _isOpening = true;
    HapticFeedback.lightImpact();

    final nav = UpdateChecker.navigatorKey.currentState;

    if (nav != null) {
      nav.push(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 250),
          pageBuilder: (_, animation, __) => FadeTransition(
            opacity: animation,
            child: const VoiceRoomScreen(),
          ),
        ),
      ).then((_) {
        _isOpening = false;
      });
    } else {
      final ctx = UpdateChecker.navigatorKey.currentContext;
      if (ctx != null && ctx.mounted) {
        controller.maximize();
        Navigator.of(ctx).push(
          PageRouteBuilder<void>(
            opaque: true,
            transitionDuration: const Duration(milliseconds: 250),
            pageBuilder: (_, animation, __) => FadeTransition(
              opacity: animation,
              child: const VoiceRoomScreen(),
            ),
          ),
        ).then((_) {
          _isOpening = false;
        });
      } else {
        _isOpening = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    final authUser = AuthService().currentUser;

    if (authUser == null || !controller.isMinimized || room == null) {
      return const SizedBox.shrink();
    }

    // Safety check: Never show another user's active room if account switched
    if (controller.currentUser != null &&
        authUser.id != null &&
        controller.currentUser!.id.toString() != authUser.id.toString()) {
      if (!_leavingAccountMismatch) {
        _leavingAccountMismatch = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          controller.leaveRoom().whenComplete(() {
            _leavingAccountMismatch = false;
          });
        });
      }
      return const SizedBox.shrink();
    }

    final screenSize = MediaQuery.of(context).size;
    final bubbleBoxSize = 64.r;
    final avatarRingSize = 52.r;
    final defaultX = screenSize.width - bubbleBoxSize - 10.w;
    final defaultY = 135.h;

    final coverUrl = room.coverUrl.trim().isNotEmpty
        ? room.coverUrl.trim()
        : room.host.avatarUrl.trim();
    final hasImage = coverUrl.isNotEmpty;

    final spinningAvatar = RepaintBoundary(
      child: RotationTransition(
        turns: _spinController,
        child: ClipOval(
          child: SizedBox(
            width: avatarRingSize - 5.r,
            height: avatarRingSize - 5.r,
            child: hasImage
                ? CachedNetworkImage(
                    imageUrl: coverUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: 140,
                    memCacheHeight: 140,
                    fadeInDuration: Duration.zero,
                    fadeOutDuration: Duration.zero,
                    placeholder: (_, __) => _buildFallbackAvatar(),
                    errorWidget: (_, __, ___) => _buildFallbackAvatar(),
                  )
                : _buildFallbackAvatar(),
          ),
        ),
      ),
    );

    final bubbleChild = RepaintBoundary(
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: bubbleBoxSize,
          height: bubbleBoxSize,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Subtle breathing live pulse ring (shares single _spinController ticker)
              AnimatedBuilder(
                animation: _spinController,
                builder: (_, __) {
                  // 6 gentle pulses per 12s rotation (2s per breath)
                  final phase = (_spinController.value * 6.0) % 1.0;
                  final scale = 1.0 + (0.22 * phase);
                  final opacity = (1.0 - phase) * 0.42;
                  return Transform.scale(
                    scale: scale,
                    child: Container(
                      width: avatarRingSize,
                      height: avatarRingSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF38BDF8).withValues(alpha: opacity),
                          width: 1.6,
                        ),
                      ),
                    ),
                  );
                },
              ),

              // Main glowing circular frame + spinning room cover
              Container(
                width: avatarRingSize,
                height: avatarRingSize,
                padding: EdgeInsets.all(2.2.r),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF38BDF8),
                      Color(0xFF8B5CF6),
                      Color(0xFFEC4899),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF14131D),
                  ),
                  alignment: Alignment.center,
                  child: spinningAvatar,
                ),
              ),

              // Subtle bottom equalizer indicator pill
              Positioned(
                bottom: 2.r,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.5.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFF121218).withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(8.r),
                    border: Border.all(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
                      width: 0.7,
                    ),
                  ),
                  child: AnimatedBuilder(
                    animation: _spinController,
                    builder: (_, __) {
                      final t = _spinController.value * 24.0 * math.pi;
                      final h1 = 3.5 + 3.0 * (0.5 + 0.5 * math.sin(t));
                      final h2 = 3.5 + 4.0 * (0.5 + 0.5 * math.sin(t + 1.8));
                      final h3 = 3.5 + 3.0 * (0.5 + 0.5 * math.sin(t + 3.4));
                      return SizedBox(
                        height: 8.h,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _buildWaveBar(h1),
                            SizedBox(width: 1.6.w),
                            _buildWaveBar(h2),
                            SizedBox(width: 1.6.w),
                            _buildWaveBar(h3),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),

              // Mini X / Leave badge at top-right
              Positioned(
                top: 0,
                right: 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    controller.leaveRoom();
                  },
                  child: Container(
                    width: 20.r,
                    height: 20.r,
                    decoration: BoxDecoration(
                      color: const Color(0xFF181820).withValues(alpha: 0.92),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                        width: 0.9,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.close_rounded,
                      size: 12.r,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return ValueListenableBuilder<({Offset? pos, bool dragging})>(
      valueListenable: _dragNotifier,
      child: bubbleChild,
      builder: (context, dragState, child) {
        final currentPos = dragState.pos ?? Offset(defaultX, defaultY);
        final clampedX = currentPos.dx.clamp(
          8.0,
          (screenSize.width - bubbleBoxSize - 8.0).clamp(8.0, double.infinity),
        );
        final clampedY = currentPos.dy.clamp(
          60.0,
          (screenSize.height - bubbleBoxSize - 40.0).clamp(60.0, double.infinity),
        );

        return AnimatedPositioned(
          duration: dragState.dragging
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          left: clampedX,
          top: clampedY,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) {
              _hasDragged = false;
              _dragNotifier.value = (pos: _dragNotifier.value.pos, dragging: true);
            },
            onPanUpdate: (details) {
              if (details.delta.dx.abs() > 0.5 || details.delta.dy.abs() > 0.5) {
                _hasDragged = true;
              }
              final activePos = _dragNotifier.value.pos ?? Offset(defaultX, defaultY);
              _dragNotifier.value = (
                pos: Offset(
                  activePos.dx + details.delta.dx,
                  activePos.dy + details.delta.dy,
                ),
                dragging: true,
              );
            },
            onPanEnd: (_) {
              if (!_hasDragged) {
                _dragNotifier.value = (pos: _dragNotifier.value.pos, dragging: false);
                _maximizeAndOpenRoom();
                return;
              }

              final midX = screenSize.width / 2;
              final activePos = _dragNotifier.value.pos ?? Offset(defaultX, defaultY);
              // Magnetically snap to the nearest side edge (left or right)
              final targetX = (activePos.dx + bubbleBoxSize / 2 < midX)
                  ? 10.w
                  : (screenSize.width - bubbleBoxSize - 10.w);
              final targetY = activePos.dy.clamp(
                60.h,
                screenSize.height - bubbleBoxSize - 50.h,
              );
              _dragNotifier.value = (
                pos: Offset(targetX, targetY),
                dragging: false,
              );
            },
            onPanCancel: () {
              _dragNotifier.value = (pos: _dragNotifier.value.pos, dragging: false);
            },
            onTap: _maximizeAndOpenRoom,
            child: child!,
          ),
        );
      },
    );
  }

  Widget _buildWaveBar(double height) {
    return Container(
      width: 1.8.w,
      height: height.h,
      decoration: BoxDecoration(
        color: const Color(0xFF38BDF8),
        borderRadius: BorderRadius.circular(1.r),
      ),
    );
  }

  Widget _buildFallbackAvatar() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2E1A47), Color(0xFF151226)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.graphic_eq_rounded,
        size: 20.r,
        color: const Color(0xFF38BDF8),
      ),
    );
  }
}
