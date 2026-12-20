import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:share_plus/share_plus.dart';
import '../models/voice_room.dart';
import '../screens/voice_room/voice_room_settings_screen.dart';
import '../services/voice_room_controller.dart';
import 'smooth_bottom_sheet.dart';
import 'special_name_text.dart';
import 'voice_room_gift_sheet.dart';

/// Dedicated, isolated bottom sheets for Voice Room seat & host stage actions.
class VoiceRoomSeatSheets {
  static void showManageSeat(
    BuildContext context, {
    required VoiceSeat seat,
    required VoiceRoom room,
    required VoiceRoomController controller,
    required void Function(VoiceRoom room, VoiceRoomUser targetUser) onBlockUser,
  }) {
    final targetUser = seat.user;
    if (targetUser == null) return;
    final isTargetAdmin = room.admins.any((a) => a.id == targetUser.id);
    final canManageAdmin =
        controller.isHost && room.isPermanent && targetUser.id != room.host.id;

    KatsBottomSheet.showMenu(
      context,
      title: 'Manage ${targetUser.fullName}',
      items: [
        KatsSheetItem(
          title: 'Send Gift',
          subtitle: 'Send virtual gifts to speaker',
          icon: Icons.card_giftcard_rounded,
          iconColor: const Color(0xFFEC4899),
          onTap: () {
            Navigator.pop(context);
            VoiceRoomGiftSheet.show(
              context,
              room: room,
              initialReceiver: targetUser,
            );
          },
        ),
        KatsSheetItem(
          title: seat.isForceMuted ? 'Unmute Microphone' : 'Mute Microphone',
          subtitle: seat.isForceMuted
              ? 'Allow speaker to unmute & talk'
              : 'Mute this speaker\'s microphone',
          icon: seat.isForceMuted ? Icons.mic_rounded : Icons.mic_off_rounded,
          iconColor: seat.isForceMuted
              ? const Color(0xFF22C55E)
              : const Color(0xFFED4956),
          onTap: () {
            Navigator.pop(context);
            controller.muteSeat(seat.seatIndex, !seat.isForceMuted);
          },
        ),
        if (canManageAdmin)
          KatsSheetItem(
            title: isTargetAdmin ? 'Remove Room Admin' : 'Make Room Admin',
            subtitle: isTargetAdmin
                ? 'Revoke admin moderation & room tools'
                : 'Allow managing seats, room tools, and music',
            icon: isTargetAdmin
                ? Icons.remove_moderator_rounded
                : Icons.admin_panel_settings_rounded,
            iconColor: isTargetAdmin
                ? const Color(0xFFF59E0B)
                : const Color(0xFF3B82F6),
            onTap: () async {
              Navigator.pop(context);
              final displayName = targetUser.fullName.trim().isNotEmpty
                  ? targetUser.fullName.trim()
                  : targetUser.username;
              if (isTargetAdmin) {
                final ok = await controller.removeAdmin(room.id, targetUser.id);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? '$displayName has been demoted from room admin.'
                            : 'Failed to remove $displayName as admin.',
                      ),
                      duration: const Duration(seconds: 2),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } else {
                final res = await controller.addAdmin(
                  room.id,
                  targetUserId: targetUser.id,
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        res['ok'] == true
                            ? (res['message']?.toString() ??
                                '$displayName is now a room admin.')
                            : (res['error']?.toString() ??
                                'Could not make $displayName an admin.'),
                      ),
                      duration: const Duration(seconds: 2),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              }
            },
          ),
        KatsSheetItem(
          title: 'Remove from Microphone',
          subtitle: 'Move user back to audience section',
          icon: Icons.person_remove_rounded,
          isDestructive: true,
          onTap: () {
            Navigator.pop(context);
            controller.kickSeat(seat.seatIndex);
          },
        ),
        if (controller.isHost)
          KatsSheetItem(
            title: 'Block from Room',
            subtitle: 'Remove user and prevent re-entering',
            icon: Icons.block_rounded,
            isDestructive: true,
            onTap: () {
              Navigator.pop(context);
              onBlockUser(room, targetUser);
            },
          ),
      ],
    );
  }

  /// Compact square bottom sheet when the host taps an unoccupied seat.
  static void showEmptySeatModeration(
    BuildContext context, {
    required VoiceSeat seat,
    required VoiceRoom room,
    required VoiceRoomController controller,
  }) {
    Widget buildSheetOption({
      required String label,
      required VoidCallback onTap,
      Color textColor = const Color(0xFF111827),
    }) {
      return InkWell(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          height: 38.h,
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textColor,
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      );
    }

    const optionDivider = Divider(
      height: 0.8,
      thickness: 0.8,
      color: Color(0xFFEEEEEE),
    );

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x8A000000),
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      builder: (sheetCtx) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!controller.isHost && !seat.isLocked) ...[
                buildSheetOption(
                  label: 'Take Seat',
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.of(sheetCtx).pop();
                    controller.takeSeat(seat.seatIndex);
                  },
                ),
                optionDivider,
              ],
              buildSheetOption(
                label: seat.isLocked ? 'Open Seat' : 'Close Seat',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(sheetCtx).pop();
                  controller.lockSeat(seat.seatIndex, !seat.isLocked);
                },
              ),
              optionDivider,
              buildSheetOption(
                label: seat.isForceMuted ? 'Unmute' : 'Mute',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(sheetCtx).pop();
                  controller.muteSeat(seat.seatIndex, !seat.isForceMuted);
                },
              ),
              optionDivider,
              buildSheetOption(
                label: 'Invite',
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(sheetCtx).pop();
                  showInviteToSeat(
                    context,
                    seat: seat,
                    room: room,
                    controller: controller,
                  );
                },
              ),
              optionDivider,
              buildSheetOption(
                label: 'Cancel',
                textColor: const Color(0xFF6B7280),
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  /// Audience picker sheet for inviting a listener to a specific seat.
  static void showInviteToSeat(
    BuildContext context, {
    required VoiceSeat seat,
    required VoiceRoom room,
    required VoiceRoomController controller,
  }) {
    final seatedIds = <String>{room.host.id.toString()};
    for (final s in room.seats) {
      if (s.user != null) {
        seatedIds.add(s.user!.id.toString());
      }
    }

    final candidates = controller.audienceMembers
        .where((u) => !seatedIds.contains(u.id.toString()))
        .toList();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x8A000000),
      elevation: 0,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (sheetCtx) {
        final maxH = MediaQuery.sizeOf(sheetCtx).height * 0.55;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 12.h, 12.w, 10.h),
                  child: Row(
                    children: [
                      Text(
                        'Invite to Seat ${seat.seatIndex + 1}',
                        style: TextStyle(
                          color: const Color(0xFF111827),
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.of(sheetCtx).pop();
                          final displayId = '${10000 + room.id}';
                          Share.share(
                            'Join "${room.title}" on KatsKlub Voice Room! Room ID: $displayId',
                          );
                        },
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 8.w,
                            vertical: 4.h,
                          ),
                          child: Text(
                            'Share Room',
                            style: TextStyle(
                              color: const Color(0xFF3B82F6),
                              fontSize: 11.5.sp,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, thickness: 1, color: Color(0xFFF3F4F6)),
                if (candidates.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 28.h, horizontal: 16.w),
                    child: Text(
                      'No audience members available to invite',
                      style: TextStyle(
                        color: const Color(0xFF9CA3AF),
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      cacheExtent: 400.h,
                      addAutomaticKeepAlives: false,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
                      itemCount: candidates.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 1,
                        thickness: 1,
                        color: Color(0xFFF3F4F6),
                      ),
                      itemBuilder: (_, idx) {
                        final user = candidates[idx];
                        final name = user.fullName.trim().isNotEmpty
                            ? user.fullName.trim()
                            : user.username;
                        return Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.h),
                          child: Row(
                            children: [
                              ClipOval(
                                child: SizedBox(
                                  width: 34.w,
                                  height: 34.w,
                                  child: user.avatarUrl.trim().isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: user.avatarUrl.trim(),
                                          width: 34.w,
                                          height: 34.w,
                                          memCacheWidth: 96,
                                          memCacheHeight: 96,
                                          fadeInDuration: Duration.zero,
                                          fadeOutDuration: Duration.zero,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) => Container(
                                            color: const Color(0xFFE5E7EB),
                                            alignment: Alignment.center,
                                            child: Text(
                                              name.isNotEmpty ? name[0].toUpperCase() : '?',
                                              style: TextStyle(
                                                color: const Color(0xFF4B5563),
                                                fontSize: 12.sp,
                                                fontWeight: FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                        )
                                      : Container(
                                          color: const Color(0xFFE5E7EB),
                                          alignment: Alignment.center,
                                          child: Text(
                                            name.isNotEmpty ? name[0].toUpperCase() : '?',
                                            style: TextStyle(
                                              color: const Color(0xFF4B5563),
                                              fontSize: 12.sp,
                                              fontWeight: FontWeight.w400,
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                              SizedBox(width: 10.w),
                              Expanded(
                                child: SpecialNameText(
                                  username: user.username,
                                  roleTitle: user.roleTitle,
                                  displayName: name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: const Color(0xFF111827),
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  Navigator.of(sheetCtx).pop();
                                  controller.sendChatMessage(
                                    '@${user.username} you are invited to take Seat ${seat.seatIndex + 1}!',
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Invited $name to Seat ${seat.seatIndex + 1}'),
                                      duration: const Duration(seconds: 2),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                },
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 12.w,
                                    vertical: 5.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(14.r),
                                    border: Border.all(
                                      color: const Color(0xFFBFDBFE),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    'Invite',
                                    style: TextStyle(
                                      color: const Color(0xFF2563EB),
                                      fontSize: 10.5.sp,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static void showHostStageOptions(
    BuildContext context, {
    required VoiceRoomController controller,
    required VoidCallback onOpenVoiceEffects,
  }) {
    KatsBottomSheet.showMenu(
      context,
      title: 'Host Stage Options',
      items: [
        KatsSheetItem(
          title: controller.isMuted
              ? 'Unmute Host Microphone'
              : 'Mute Host Microphone',
          subtitle: controller.isMuted ? 'Turn on host mic' : 'Mute host mic',
          icon: controller.isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
          iconColor: controller.isMuted
              ? const Color(0xFFED4956)
              : const Color(0xFF22C55E),
          onTap: () {
            Navigator.pop(context);
            controller.toggleMute();
          },
        ),
        KatsSheetItem(
          title: 'Voice Effects',
          subtitle: 'Apply voice changer or audio reverb filter',
          icon: Icons.auto_awesome_rounded,
          iconColor: const Color(0xFFA78BFA),
          onTap: () {
            Navigator.pop(context);
            onOpenVoiceEffects();
          },
        ),
        if (controller.currentRoom != null && controller.isHost)
          KatsSheetItem(
            title: 'Edit Room Settings',
            subtitle: 'Manage room name, admins, and permissions',
            icon: Icons.edit_note_rounded,
            iconColor: const Color(0xFF06B6D4),
            onTap: () {
              Navigator.pop(context);
              VoiceRoomSettingsScreen.open(
                context,
                controller.currentRoom!,
                controller,
              );
            },
          ),
      ],
    );
  }
}
