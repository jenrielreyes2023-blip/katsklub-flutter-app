import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../services/voice_room_controller.dart';
import 'custom_icons.dart';

/// Sleek WePlay-style bottom action bar for Voice Room
/// (Speaker, Mic, Type input, Quick Emoji, Gift, Voice Effects, Room Tools).
class VoiceRoomBottomBar extends StatelessWidget {
  const VoiceRoomBottomBar({
    super.key,
    required this.room,
    required this.controller,
    required this.onToggleSpeaker,
    required this.onToggleMute,
    required this.onTapChatInput,
    required this.onTapQuickEmoji,
    required this.onTapGift,
    required this.onTapVoiceEffects,
    required this.onTapTools,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;
  final VoidCallback onToggleSpeaker;
  final VoidCallback onToggleMute;
  final VoidCallback onTapChatInput;
  final VoidCallback onTapQuickEmoji;
  final VoidCallback onTapGift;
  final VoidCallback onTapVoiceEffects;
  final VoidCallback onTapTools;

  @override
  Widget build(BuildContext context) {
    final isStaff = controller.isHost ||
        room.isUserHostOrAdmin(
          int.tryParse(controller.currentUser?.id ?? ''),
        );
    final isRoomInactive = controller.isRoomInactiveForNormalUser;
    final chatDisabled = (room.banTextChat && !isStaff) || isRoomInactive;

    return Container(
      padding: EdgeInsets.only(
        left: 8.w,
        right: 8.w,
        top: 5.h,
        bottom: 6.h,
      ),
      child: Row(
        children: [
          // 1. Speaker Pill Button (Audio Output)
          _CircleActionButton(
            onTap: () {
              HapticFeedback.lightImpact();
              onToggleSpeaker();
            },
            child: Icon(
              controller.isSpeakerMuted
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              color: controller.isSpeakerMuted
                  ? Colors.white.withValues(alpha: 0.45)
                  : Colors.white,
              size: 17.r,
            ),
          ),
          SizedBox(width: 5.w),

          // 2. Microphone Pill Button (shown only when seated / on mic)
          if (controller.isOnMic) ...[
            _CircleActionButton(
              onTap: () {
                HapticFeedback.lightImpact();
                onToggleMute();
              },
              child: controller.isMuted
                  ? CustomIcons.micOffParty(
                      color: Colors.white.withValues(alpha: 0.45),
                      size: 17.r,
                    )
                  : CustomIcons.micParty(
                      color: Colors.white,
                      size: 17.r,
                    ),
            ),
            SizedBox(width: 5.w),
          ],

          // 3. Type message... Pill Input (Takes flex)
          Expanded(
            child: GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                onTapChatInput();
              },
              child: Container(
                height: 30.r,
                padding: EdgeInsets.symmetric(horizontal: 11.w),
                decoration: BoxDecoration(
                  color: const Color(0xFF212227),
                  borderRadius: BorderRadius.circular(15.r),
                ),
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    Text(
                      chatDisabled ? 'Chat disabled' : 'Type...',
                      style: TextStyle(
                        color: chatDisabled ? Colors.white24 : Colors.white38,
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(width: 5.w),

          // 4. Emoji Reaction Pill Button (shown only when seated / on mic)
          if (controller.isOnMic) ...[
            _CircleActionButton(
              onTap: () {
                HapticFeedback.lightImpact();
                onTapQuickEmoji();
              },
              child: Icon(
                Icons.sentiment_satisfied_alt_rounded,
                color: Colors.white,
                size: 17.r,
              ),
            ),
            SizedBox(width: 5.w),
          ],

          // 5. Gift Pill Button
          _CircleActionButton(
            onTap: () {
              HapticFeedback.lightImpact();
              onTapGift();
            },
            child: CustomIcons.giftBox(
              color: const Color(0xFFFF7A45),
              size: 17.r,
            ),
          ),
          SizedBox(width: 5.w),

          // 6. Voice Effects Pill Button
          _CircleActionButton(
            onTap: () {
              HapticFeedback.lightImpact();
              onTapVoiceEffects();
            },
            child: CustomIcons.sparkles(
              color: const Color(0xFFA78BFA),
              size: 17.r,
            ),
          ),
          SizedBox(width: 5.w),

          // 7. Grid / Tools Pill Button
          _CircleActionButton(
            onTap: () {
              HapticFeedback.lightImpact();
              onTapTools();
            },
            child: Icon(
              Icons.grid_view_rounded,
              color: controller.isMusicEnabled
                  ? const Color(0xFFFF7A45)
                  : Colors.white,
              size: 17.r,
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.onTap,
    required this.child,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 30.r,
        height: 30.r,
        decoration: const BoxDecoration(
          color: Color(0xFF212227),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}
