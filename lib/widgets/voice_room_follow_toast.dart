import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';

/// Floating WePlay-style "Follow room" prompt card shown once after 2 minutes
/// in a voice room for non-hosts who haven't followed the room yet.
class VoiceRoomFollowToast extends StatefulWidget {
  const VoiceRoomFollowToast({
    super.key,
    required this.room,
    required this.onFollow,
    required this.onDismiss,
  });

  final VoiceRoom room;
  final VoidCallback onFollow;
  final VoidCallback onDismiss;

  @override
  State<VoiceRoomFollowToast> createState() => _VoiceRoomFollowToastState();
}

class _VoiceRoomFollowToastState extends State<VoiceRoomFollowToast>
    with TickerProviderStateMixin {
  static const Color _cyan = Color(0xFF2CC5F8);
  static const Color _textDark = Color(0xFF1F2329);

  late final AnimationController _enterController;
  late final AnimationController _timerController;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _enterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..forward();

    _timerController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _triggerDismiss();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _enterController.dispose();
    _timerController.dispose();
    super.dispose();
  }

  void _triggerDismiss() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    widget.onDismiss();
  }

  void _triggerFollow() {
    if (_dismissed || !mounted) return;
    _dismissed = true;
    HapticFeedback.lightImpact();
    widget.onFollow();
  }

  Widget _buildHostAvatar() {
    final hostUrl = widget.room.host.avatarUrl.trim();
    final coverUrl = widget.room.coverUrl.trim();
    final imageUrl = hostUrl.isNotEmpty ? hostUrl : coverUrl;
    final hostName = widget.room.host.fullName.trim().isNotEmpty
        ? widget.room.host.fullName.trim()
        : widget.room.host.username.trim();
    final initial =
        hostName.isNotEmpty ? hostName.characters.first.toUpperCase() : 'H';

    Widget fallback() => Container(
          width: 36.w,
          height: 36.w,
          color: const Color(0xFFE5E7EB),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              color: const Color(0xFF4B5563),
              fontSize: 13.sp,
              fontWeight: FontWeight.w500,
            ),
          ),
        );

    return ClipOval(
      child: SizedBox(
        width: 36.w,
        height: 36.w,
        child: imageUrl.isNotEmpty && imageUrl.startsWith('http')
            ? CachedNetworkImage(
                imageUrl: imageUrl,
                width: 36.w,
                height: 36.w,
                memCacheWidth: 96,
                memCacheHeight: 96,
                fit: BoxFit.cover,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, __) => fallback(),
                errorWidget: (_, __, ___) => fallback(),
              )
            : fallback(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _enterController, curve: Curves.easeOutCubic),
    );

    return FadeTransition(
      opacity: _enterController,
      child: SlideTransition(
        position: slideAnim,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _triggerDismiss,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14.r),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14.r),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top thin progress bar depleting left-to-right over 5 seconds
                  SizedBox(
                    height: 3.5.h,
                    width: double.infinity,
                    child: AnimatedBuilder(
                      animation: _timerController,
                      builder: (_, __) {
                        final remaining =
                            (1.0 - _timerController.value).clamp(0.0, 1.0);
                        return Align(
                          alignment: Alignment.centerRight,
                          child: FractionallySizedBox(
                            widthFactor: remaining,
                            heightFactor: 1.0,
                            child: ColoredBox(
                              color: _cyan.withValues(alpha: 0.45),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 11.h),
                    child: Row(
                      children: [
                        _buildHostAvatar(),
                        SizedBox(width: 10.w),
                        Expanded(
                          child: Text(
                            "You've been here for a while. Follow me!",
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _textDark,
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w400,
                              height: 1.25,
                            ),
                          ),
                        ),
                        SizedBox(width: 10.w),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _triggerFollow,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 14.w,
                              vertical: 6.h,
                            ),
                            decoration: BoxDecoration(
                              color: _cyan,
                              borderRadius: BorderRadius.circular(20.r),
                            ),
                            child: Text(
                              'Follow',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w500,
                                height: 1.1,
                              ),
                            ),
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
    );
  }
}
