import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:zego_express_engine/zego_express_engine.dart';
import '../models/voice_room.dart';
import '../services/voice_room_controller.dart';
import '../services/zego_voice_service.dart';
import 'custom_icons.dart';
import 'smooth_bottom_sheet.dart';

/// Isolated bottom sheets for Voice Room chat input, quick reactions, voice effects, and exit menu.
class VoiceRoomActionSheets {
  static void showChatInput(
    BuildContext context, {
    required TextEditingController textController,
    required VoidCallback onPickImage,
    required VoidCallback onPickGif,
  }) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    final myId = int.tryParse(controller.currentUser?.id ?? '');
    final isStaff = room != null &&
        (controller.isHost || room.isUserHostOrAdmin(myId));

    if (room != null && room.banTextChat && !isStaff) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Text chatting is currently disabled in this room'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final hideImages = room != null && room.noImages && !isStaff;

    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black26,
        barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        transitionDuration: const Duration(milliseconds: 100),
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (ctx, _, __) => Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: const Color(0xFF101012),
            borderRadius: BorderRadius.zero,
            clipBehavior: Clip.antiAlias,
            child: _VoiceRoomChatInputSheet(
              textController: textController,
              hideImages: hideImages,
              onPickImage: onPickImage,
              onPickGif: onPickGif,
            ),
          ),
        ),
      ),
    );
  }

  static const List<({String emoji, String label})> _quickSeatReactions = [
    (emoji: '❤️', label: 'Love'),
    (emoji: '👍', label: 'Like'),
    (emoji: '😂', label: 'Haha'),
    (emoji: '😮', label: 'Whoa'),
    (emoji: '😢', label: 'Cry'),
    (emoji: '🔥', label: 'Fire'),
    (emoji: '👏', label: 'Clap'),
    (emoji: '🎉', label: 'Party'),
    (emoji: '✨', label: 'Sparkle'),
    (emoji: '💯', label: '100'),
    (emoji: '😍', label: 'Crush'),
    (emoji: '🥰', label: 'Adore'),
    (emoji: '😘', label: 'Kiss'),
    (emoji: '😭', label: 'Sob'),
    (emoji: '😡', label: 'Mad'),
    (emoji: '🤯', label: 'Mind'),
    (emoji: '🤔', label: 'Think'),
    (emoji: '🙌', label: 'Yay'),
    (emoji: '🙏', label: 'Please'),
    (emoji: '💔', label: 'Broken'),
    (emoji: '😎', label: 'Cool'),
    (emoji: '🥳', label: 'Bday'),
    (emoji: '🤣', label: 'ROFL'),
    (emoji: '🥺', label: 'Plead'),
    (emoji: '😱', label: 'Shock'),
    (emoji: '🤩', label: 'Starry'),
    (emoji: '😴', label: 'Sleepy'),
    (emoji: '🤡', label: 'Clown'),
    (emoji: '💀', label: 'Dead'),
    (emoji: '👻', label: 'Ghost'),
    (emoji: '👀', label: 'Eyes'),
    (emoji: '💪', label: 'Strong'),
    (emoji: '🌹', label: 'Rose'),
    (emoji: '⚡', label: 'Zap'),
    (emoji: '👑', label: 'King'),
  ];

  static void showQuickEmoji(BuildContext context) {
    showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomQuickReactionsSheet',
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (dialogContext, __, ___) {
        final bottomPad = MediaQuery.paddingOf(dialogContext).bottom;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.only(
                left: 10.w,
                right: 10.w,
                top: 8.h,
                bottom: bottomPad + 12.h,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF121216),
                borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.7,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 34.w,
                      height: 3.5.h,
                      margin: EdgeInsets.only(bottom: 8.h),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(left: 4.w, bottom: 8.h),
                    child: Text(
                      'Quick Reactions',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white,
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 232.h,
                    child: GridView.builder(
                      padding: EdgeInsets.only(bottom: 6.h),
                      physics: const BouncingScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 6,
                        mainAxisSpacing: 8.h,
                        crossAxisSpacing: 6.w,
                        childAspectRatio: 0.82,
                      ),
                      itemCount: _quickSeatReactions.length,
                      itemBuilder: (context, index) {
                        final item = _quickSeatReactions[index];
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            Navigator.of(dialogContext).pop();
                            VoiceRoomController().sendSeatReaction(item.emoji);
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(12.r),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.06),
                                width: 0.6,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  item.emoji,
                                  style: TextStyle(
                                    fontSize: 22.sp,
                                    height: 1.1,
                                  ),
                                ),
                                SizedBox(height: 3.h),
                                Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 9.sp,
                                    fontWeight: FontWeight.w500,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static void showVoiceEffects(BuildContext context) {
    Widget effectChip(String label, VoidCallback onTap) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(
              color: const Color(0xFF2C2C2E),
              width: 0.8,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: Colors.white,
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    }

    KatsBottomSheet.showCustom(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(left: 4.w, bottom: 10.h),
            child: Row(
              children: [
                CustomIcons.sparkles(color: const Color(0xFFA78BFA), size: 18),
                SizedBox(width: 8.w),
                Text(
                  'Voice Effects & Audio Filter',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(14.r),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xFF1E1E20),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 14.h),
                child: Wrap(
                  spacing: 8.w,
                  runSpacing: 8.h,
                  children: [
                    effectChip('Normal Voice', () {
                      ZegoVoiceService()
                          .setVoiceChanger(ZegoVoiceChangerPreset.None);
                      ZegoVoiceService().setReverb(ZegoReverbPreset.None);
                      Navigator.pop(context);
                    }),
                    effectChip('Chipmunk', () {
                      ZegoVoiceService()
                          .setVoiceChanger(ZegoVoiceChangerPreset.MenToChild);
                      Navigator.pop(context);
                    }),
                    effectChip('Robot', () {
                      ZegoVoiceService()
                          .setVoiceChanger(ZegoVoiceChangerPreset.OptimusPrime);
                      Navigator.pop(context);
                    }),
                    effectChip('Concert Hall', () {
                      ZegoVoiceService()
                          .setReverb(ZegoReverbPreset.ConcertHall);
                      Navigator.pop(context);
                    }),
                    effectChip('KTV Karaoke', () {
                      ZegoVoiceService().setReverb(ZegoReverbPreset.KTV);
                      Navigator.pop(context);
                    }),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static void showExitMenu(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
  }) {
    final isHost = controller.isHost;

    if (!isHost) {
      KatsBottomSheet.showMenu(
        context,
        title: 'Exit Voice Room',
        items: [
          KatsSheetItem(
            title: 'Minimize Room',
            subtitle: 'Keep listening in background',
            icon: Icons.picture_in_picture_alt_rounded,
            iconColor: const Color(0xFFFF7A45),
            onTap: () {
              Navigator.pop(context);
              controller.minimize();
              Navigator.of(context).pop();
            },
          ),
          KatsSheetItem(
            title: 'Leave Room',
            subtitle: 'Disconnect and exit voice room',
            icon: Icons.exit_to_app_rounded,
            isDestructive: true,
            onTap: () async {
              Navigator.pop(context);
              await controller.leaveRoom();
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
        ],
      );
      return;
    }

    final groups = <KatsSheetGroup>[
      KatsSheetGroup(
        title: 'ROOM OPTIONS',
        items: [
          KatsSheetItem(
            title: 'Minimize Room',
            subtitle: 'Keep room playing in background',
            icon: Icons.picture_in_picture_alt_rounded,
            iconColor: const Color(0xFFFF7A45),
            onTap: () {
              Navigator.pop(context);
              controller.minimize();
              Navigator.of(context).pop();
            },
          ),
          KatsSheetItem(
            title: 'Leave Room',
            subtitle: 'Leave without closing room for others',
            icon: Icons.exit_to_app_rounded,
            isDestructive: true,
            onTap: () async {
              Navigator.pop(context);
              await controller.leaveRoom();
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      if (!room.isPermanent)
        KatsSheetGroup(
          title: 'HOST DISSOLVE',
          items: [
            KatsSheetItem(
              title: 'Dissolve Room',
              subtitle: 'End party and disconnect all members',
              icon: Icons.delete_sweep_rounded,
              isDestructive: true,
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (dCtx) => AlertDialog(
                    backgroundColor: const Color(0xFF101012),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16.r),
                      side: const BorderSide(color: Color(0xFF2C2C2E)),
                    ),
                    title: Row(
                      children: [
                        const Icon(
                          Icons.delete_sweep_rounded,
                          color: Color(0xFFED4956),
                          size: 20,
                        ),
                        SizedBox(width: 8.w),
                        const Text(
                          'Dissolve Room?',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    content: Text(
                      'Are you sure you want to dissolve "${room.title}"?\n\nAll participants will be disconnected and the room will be closed permanently.',
                      style: const TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Color(0xFF8E8E93),
                        height: 1.3,
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx, false),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(color: Color(0xFF8E8E93)),
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(dCtx, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFED4956),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8.r),
                          ),
                        ),
                        child: const Text('Dissolve'),
                      ),
                    ],
                  ),
                );

                if (confirm == true) {
                  await controller.dissolveRoom(room.id);
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                }
              },
            ),
          ],
        ),
    ];

    KatsBottomSheet.showGroupedMenu(
      context,
      title: 'Exit Voice Room',
      groups: groups,
    );
  }
}

class _VoiceRoomChatInputSheet extends StatefulWidget {
  const _VoiceRoomChatInputSheet({
    required this.textController,
    required this.hideImages,
    required this.onPickImage,
    required this.onPickGif,
  });

  final TextEditingController textController;
  final bool hideImages;
  final VoidCallback onPickImage;
  final VoidCallback onPickGif;

  @override
  State<_VoiceRoomChatInputSheet> createState() =>
      _VoiceRoomChatInputSheetState();
}

class _VoiceRoomChatInputSheetState extends State<_VoiceRoomChatInputSheet> {
  late bool _hasText;
  bool _keyboardWasVisible = false;
  double _peakKeyboardInset = 0.0;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.textController.text.trim().isNotEmpty;
    // Place cursor at end of any preserved draft text when reopening
    if (widget.textController.text.isNotEmpty) {
      widget.textController.selection = TextSelection.collapsed(
        offset: widget.textController.text.length,
      );
    }
  }

  void _closeSheet() {
    if (_popped || !mounted) return;
    _popped = true;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _submitText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final controller = VoiceRoomController();
    if (controller.isChatSendLocked) {
      controller.sendChatMessage(trimmed);
      return;
    }
    widget.textController.clear();
    _closeSheet();
    Future.delayed(const Duration(milliseconds: 260), () {
      controller.sendChatMessage(trimmed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    if (bottomInset >= 120.0) {
      _keyboardWasVisible = true;
      if (bottomInset > _peakKeyboardInset) {
        _peakKeyboardInset = bottomInset;
      }
    }
    if (_keyboardWasVisible &&
        !_popped &&
        (bottomInset < 60.0 || bottomInset < _peakKeyboardInset - 70.0)) {
      // Dismiss immediately as soon as the keyboard starts retracting so the
      // input bar never rides down to the bottom or pauses before disappearing.
      _popped = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }

    if (_popped) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 10.w,
        right: 10.w,
        top: 6.h,
        bottom: bottomInset + 6.h,
      ),
      child: Row(
        children: [
          if (!widget.hideImages) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                _closeSheet();
                widget.onPickImage();
              },
              child: Container(
                width: 32.r,
                height: 32.r,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.image_outlined,
                  color: Colors.white70,
                  size: 22,
                ),
              ),
            ),
            SizedBox(width: 4.w),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                _closeSheet();
                widget.onPickGif();
              },
              child: Container(
                width: 32.r,
                height: 32.r,
                alignment: Alignment.center,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 2.h,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white54, width: 1.2),
                    borderRadius: BorderRadius.circular(4.r),
                  ),
                  child: Text(
                    'GIF',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 9.sp,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: 6.w),
          ],
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E20),
                borderRadius: BorderRadius.circular(20.r),
                border: Border.all(
                  color: const Color(0xFF2C2C2E),
                  width: 0.8,
                ),
              ),
              child: TextField(
                controller: widget.textController,
                autofocus: true,
                style: TextStyle(color: Colors.white, fontSize: 13.5.sp),
                onChanged: (val) {
                  final currentHasText = val.trim().isNotEmpty;
                  if (currentHasText != _hasText) {
                    setState(() {
                      _hasText = currentHasText;
                    });
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Type message...',
                  hintStyle: TextStyle(
                    color: Colors.white38,
                    fontSize: 13.5.sp,
                  ),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14.w,
                    vertical: 8.h,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                ),
                onSubmitted: _submitText,
              ),
            ),
          ),
          if (_hasText) ...[
            SizedBox(width: 8.w),
            ValueListenableBuilder<bool>(
              valueListenable: VoiceRoomController().isChatRateLimited,
              builder: (_, isLocked, __) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _submitText(widget.textController.text);
                  },
                  child: Container(
                    width: 32.r,
                    height: 32.r,
                    decoration: BoxDecoration(
                      color: isLocked ? const Color(0xFF3A3A40) : null,
                      gradient: isLocked
                          ? null
                          : const LinearGradient(
                              colors: [Color(0xFFFF8A50), Color(0xFFFF5722)],
                            ),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.arrow_upward_rounded,
                      color: isLocked ? Colors.white38 : Colors.white,
                      size: 18,
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
