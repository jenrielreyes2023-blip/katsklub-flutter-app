import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../services/voice_room_controller.dart';
import '../services/auth_service.dart';
import '../screens/voice_room/voice_room_screen.dart';
import '../utils/update_checker.dart';
import 'voice_room_chat_toast.dart';

/// Global floating black minimalist compact pill overlay for Voice Rooms (PIP)
class VoiceRoomMiniOverlay extends StatefulWidget {
  const VoiceRoomMiniOverlay({super.key});

  @override
  State<VoiceRoomMiniOverlay> createState() => _VoiceRoomMiniOverlayState();
}

class _VoiceRoomMiniOverlayState extends State<VoiceRoomMiniOverlay> {
  // Remember the user's last pill position across open/minimize cycles
  static Offset? _savedPos;

  late final ValueNotifier<({Offset? pos, bool dragging})> _dragNotifier =
      ValueNotifier((pos: _savedPos, dragging: false));
  bool _hasDragged = false;
  bool _isOpening = false;
  bool _wasMinimized = false;

  static const String _powerOffSvg =
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M12 2V10" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>'
      '<path d="M18.36 6.64A9 9 0 1 1 5.64 6.64" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>'
      '</svg>';

  @override
  void initState() {
    super.initState();
    VoiceRoomController.onOpenActiveRoom = _maximizeAndOpenRoom;
    _lastForcedExitToken = VoiceRoomController().forcedExitToken;
    VoiceRoomController().addListener(_onControllerChange);
  }

  @override
  void dispose() {
    if (VoiceRoomController.onOpenActiveRoom == _maximizeAndOpenRoom) {
      VoiceRoomController.onOpenActiveRoom = null;
    }
    VoiceRoomController().removeListener(_onControllerChange);
    _dragNotifier.dispose();
    super.dispose();
  }

  bool _leavingAccountMismatch = false;
  int _lastForcedExitToken = 0;
  int? _lastRoomId;
  String? _lastRoomTitle;
  String? _lastCoverUrl;

  void _onControllerChange() {
    if (!mounted) return;
    final controller = VoiceRoomController();

    if (controller.forcedExitToken != _lastForcedExitToken) {
      _lastForcedExitToken = controller.forcedExitToken;
      final overlay = UpdateChecker.navigatorKey.currentState?.overlay;
      if (overlay != null) {
        VoiceRoomChatToast.showOn(overlay, controller.forcedExitMessage);
      }
    }

    final isMin = controller.isMinimized;
    final room = controller.currentRoom;
    final roomId = room?.id;
    final roomTitle = room?.title;
    final coverUrl = room == null
        ? null
        : (room.coverUrl.trim().isNotEmpty
            ? room.coverUrl.trim()
            : room.host.avatarUrl.trim());

    // Avoid rebuilding when overlay is hidden and stays hidden
    if (!isMin && !_wasMinimized) {
      _lastRoomId = roomId;
      _lastRoomTitle = roomTitle;
      _lastCoverUrl = coverUrl;
      return;
    }

    // Preserve last position when re-minimizing (only ensure dragging flag is false)
    if (isMin && !_wasMinimized && _dragNotifier.value.dragging) {
      _dragNotifier.value = (pos: _savedPos ?? _dragNotifier.value.pos, dragging: false);
    }

    final changed = isMin != _wasMinimized ||
        roomId != _lastRoomId ||
        roomTitle != _lastRoomTitle ||
        coverUrl != _lastCoverUrl;
    _wasMinimized = isMin;
    _lastRoomId = roomId;
    _lastRoomTitle = roomTitle;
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
    final pillWidth = 114.w;
    final edgeMargin = 2.w; // Super close to screen edge
    final defaultX = screenSize.width - pillWidth - edgeMargin;
    final defaultY = 130.h;

    final coverUrl = room.coverUrl.trim().isNotEmpty
        ? room.coverUrl.trim()
        : room.host.avatarUrl.trim();
    final hasImage = coverUrl.isNotEmpty;
    final displayTitle = _formatShortTitle(room.title);

    final pillChild = RepaintBoundary(
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(20.r),
        color: Colors.transparent,
        child: Container(
          width: pillWidth,
          padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 4.h),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF343842).withValues(alpha: 0.94),
                const Color(0xFF23262E).withValues(alpha: 0.95),
              ],
            ),
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(
              color: const Color(0xFF4B505E).withValues(alpha: 0.72),
              width: 0.9,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              // 1. Room Cover Photo
              Container(
                width: 24.r,
                height: 24.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF2E323B),
                  border: Border.all(
                    color: const Color(0xFF5A6070).withValues(alpha: 0.8),
                    width: 0.9,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: hasImage
                    ? CachedNetworkImage(
                        imageUrl: coverUrl,
                        fit: BoxFit.cover,
                        memCacheWidth: 96,
                        memCacheHeight: 96,
                        fadeInDuration: Duration.zero,
                        fadeOutDuration: Duration.zero,
                        placeholder: (_, __) => _buildFallbackIcon(),
                        errorWidget: (_, __, ___) => _buildFallbackIcon(),
                      )
                    : _buildFallbackIcon(),
              ),
              SizedBox(width: 5.w),

              // 2. Short Room Title (max 5 chars + ... when longer)
              Expanded(
                child: Text(
                  displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: TextStyle(
                    color: const Color(0xFFF3F4F6),
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
              SizedBox(width: 4.w),

              // 3. Minimalist Leave Button
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.lightImpact();
                  controller.leaveRoom();
                },
                child: Container(
                  width: 22.r,
                  height: 22.r,
                  decoration: const BoxDecoration(
                    color: Color(0xFF3B404C),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: SvgPicture.string(
                    _powerOffSvg,
                    width: 11.5.r,
                    height: 11.5.r,
                    colorFilter: const ColorFilter.mode(
                      Color(0xFFD6DAE3),
                      BlendMode.srcIn,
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
      child: pillChild,
      builder: (context, dragState, child) {
        final currentPos = dragState.pos ?? _savedPos ?? Offset(defaultX, defaultY);
        final maxX = (screenSize.width - pillWidth - edgeMargin)
            .clamp(edgeMargin, double.infinity);
        final clampedX = currentPos.dx.clamp(edgeMargin, maxX);
        final clampedY = currentPos.dy.clamp(
          60.0,
          (screenSize.height - 100.0).clamp(60.0, double.infinity),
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
              _dragNotifier.value = (
                pos: _dragNotifier.value.pos ?? _savedPos ?? Offset(defaultX, defaultY),
                dragging: true,
              );
            },
            onPanUpdate: (details) {
              if (details.delta.dx.abs() > 0.5 || details.delta.dy.abs() > 0.5) {
                _hasDragged = true;
              }
              final activePos =
                  _dragNotifier.value.pos ?? _savedPos ?? Offset(defaultX, defaultY);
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
              final activePos =
                  _dragNotifier.value.pos ?? _savedPos ?? Offset(defaultX, defaultY);
              // Magnetically snap super close to the nearest side edge (left or right)
              final targetX = (activePos.dx + pillWidth / 2 < midX)
                  ? edgeMargin
                  : (screenSize.width - pillWidth - edgeMargin);
              final targetY = activePos.dy.clamp(60.h, screenSize.height - 110.h);
              final snapped = Offset(targetX, targetY);
              _savedPos = snapped;
              _dragNotifier.value = (
                pos: snapped,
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

  String _formatShortTitle(String raw) {
    final trimmed = raw.trim();
    final chars = trimmed.characters;
    if (chars.length <= 5) return trimmed;
    final head = chars.take(5).toString().trimRight();
    return '$head...';
  }

  Widget _buildFallbackIcon() {
    return Center(
      child: Icon(
        Icons.graphic_eq_rounded,
        size: 13.r,
        color: const Color(0xFFD1D5DB),
      ),
    );
  }
}
