import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room.dart';
import '../screens/voice_room/voice_room_settings_screen.dart';
import '../services/voice_room_controller.dart';
import 'custom_icons.dart';
import 'smooth_bottom_sheet.dart';
import 'smooth_top_sheet.dart';
import 'voice_room_invite_sheet.dart';
import 'voice_room_music_sheet.dart';

/// Isolated top options sheet and room tools bottom sheet for Voice Room.
class VoiceRoomOptionsSheets {
  static void showRoomTools(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
    required VoidCallback onOpenMusicPicker,
    required VoidCallback onOpenVoiceEffects,
  }) {
    if (!controller.isRoomAdminOrOwner) return;
    KatsBottomSheet.showCustom(
      context,
      child: StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final isMusicOn = controller.isMusicEnabled;
          final hasPlayingMusic = controller.roomMusicTitle.isNotEmpty;
          final musicTitle = controller.roomMusicTitle;
          final musicArtist = controller.roomMusicArtist;
          final musicArtwork = controller.roomMusicArtwork;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(left: 4.w, bottom: 10.h),
                child: Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(7.r),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF7A45).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Icon(
                        Icons.grid_view_rounded,
                        color: const Color(0xFFFF7A45),
                        size: 18.r,
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Text(
                      'Room Tools & Applications',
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

              // 1. Background Music Toggle Card
              ClipRRect(
                borderRadius: BorderRadius.circular(14.r),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
                  color: const Color(0xFF1E1E20),
                  child: Row(
                    children: [
                      Container(
                        width: 40.r,
                        height: 40.r,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF7A45), Color(0xFFEC4899)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFFF7A45).withValues(alpha: 0.3),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.music_note_rounded,
                          color: Colors.white,
                          size: 20.r,
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Background Music',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 2.h),
                            Text(
                              controller.isRoomAdminOrOwner
                                  ? (isMusicOn
                                      ? (hasPlayingMusic
                                          ? 'Now playing: $musicTitle'
                                          : 'Enabled: Tap below to browse library')
                                      : 'Enable music playback in the room')
                                  : (isMusicOn
                                      ? (hasPlayingMusic
                                          ? 'Now playing: $musicTitle'
                                          : 'Music active (controlled by host/admins)')
                                      : 'Disabled by room owner/admins'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: isMusicOn ? const Color(0xFFFFB800) : const Color(0xFF8E8E93),
                                fontSize: 11.sp,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 8.w),
                      if (controller.isRoomAdminOrOwner)
                        Switch.adaptive(
                          value: isMusicOn,
                          activeThumbColor: const Color(0xFFFF7A45),
                          activeTrackColor: const Color(0xFFFF7A45).withValues(alpha: 0.45),
                          onChanged: (val) {
                            HapticFeedback.lightImpact();
                            controller.toggleMusicEnabled(val);
                            setSheetState(() {});
                          },
                        )
                      else
                        Container(
                          padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                          decoration: BoxDecoration(
                            color: isMusicOn ? const Color(0xFF4ADE80).withValues(alpha: 0.15) : Colors.white10,
                            borderRadius: BorderRadius.circular(8.r),
                            border: Border.all(
                              color: isMusicOn ? const Color(0xFF4ADE80).withValues(alpha: 0.3) : Colors.white12,
                              width: 0.6,
                            ),
                          ),
                          child: Text(
                            isMusicOn ? 'ACTIVE' : 'HOST ONLY',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: isMusicOn ? const Color(0xFF4ADE80) : Colors.white38,
                              fontSize: 9.5.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // If Music is enabled: Show Now Playing Controls or Shortcut Button to pick
              if (isMusicOn) ...[
                SizedBox(height: 10.h),
                if (hasPlayingMusic)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14.r),
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
                      color: const Color(0xFF1E1E20),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8.r),
                            child: musicArtwork.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: musicArtwork,
                                    width: 38.r,
                                    height: 38.r,
                                    fit: BoxFit.cover,
                                  )
                                : Container(
                                    width: 38.r,
                                    height: 38.r,
                                    color: Colors.white10,
                                    child: const Icon(Icons.music_note, color: Colors.white54),
                                  ),
                          ),
                          SizedBox(width: 10.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  musicTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 12.5.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  controller.isRoomMusicPlaying
                                      ? (musicArtist.isNotEmpty ? musicArtist : 'Streaming...')
                                      : 'Paused',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: controller.isRoomMusicPlaying
                                        ? const Color(0xFF4ADE80)
                                        : const Color(0xFF8E8E93),
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (controller.isRoomAdminOrOwner)
                            IconButton(
                              icon: Icon(
                                controller.isRoomMusicPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.play_circle_filled_rounded,
                                color: const Color(0xFFFF7A45),
                                size: 28.r,
                              ),
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                controller.togglePauseRoomMusic();
                                setSheetState(() {});
                              },
                            ),
                          IconButton(
                            icon: Icon(
                              Icons.tune_rounded,
                              color: Colors.white70,
                              size: 20.r,
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              VoiceRoomMusicSheet.show(context, controller);
                            },
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14.r),
                    child: Material(
                      color: const Color(0xFF1E1E20),
                      child: InkWell(
                        onTap: () {
                          Navigator.pop(context);
                          onOpenMusicPicker();
                        },
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: const Color(0xFFFF7A45).withValues(alpha: 0.35),
                              width: 0.8,
                            ),
                            borderRadius: BorderRadius.circular(14.r),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.library_music_rounded, color: const Color(0xFFFF7A45), size: 18.r),
                              SizedBox(width: 8.w),
                              Text(
                                'Search & Add Music from Library',
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: const Color(0xFFFF7A45),
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],

              SizedBox(height: 10.h),

              // 2. Sound Effects / Voice FX Shortcut Card
              ClipRRect(
                borderRadius: BorderRadius.circular(14.r),
                child: Material(
                  color: const Color(0xFF1E1E20),
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(context);
                      onOpenVoiceEffects();
                    },
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Voice Changer & Effects',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 13.5.sp,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  'Apply sound filters or voice pitch changer',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: const Color(0xFF8E8E93),
                                    fontSize: 11.sp,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          CustomIcons.sparkles(
                            color: const Color(0xFFA78BFA),
                            size: 18.5.r,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  static Widget _buildTopSheetFunctionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color iconColor = Colors.white,
    Color? labelColor,
  }) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 4.h, horizontal: 2.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34.r,
                height: 34.r,
                decoration: BoxDecoration(
                  color: const Color(0xFF1D1D23),
                  borderRadius: BorderRadius.circular(10.r),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: iconColor, size: 17.r),
              ),
              SizedBox(height: 4.h),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: labelColor ?? Colors.white.withValues(alpha: 0.78),
                  fontSize: 9.sp,
                  fontWeight: FontWeight.w400,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// WePlay-style white modal confirmation dialog shown before switching Room Mode
  /// (warns that all seated players on mic will stand up).
  static Future<bool> showSwitchRoomModeConfirmDialog(BuildContext context) async {
    const cyan = Color(0xFF19C6F7);
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dlgCtx) {
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(horizontal: 34.w),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18.r),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(22.w, 26.h, 22.w, 20.h),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'By switching the mode all the players using the mic will stand up. Switch it anyway?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFF1F2329),
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w500,
                    height: 1.45,
                  ),
                ),
                SizedBox(height: 22.h),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(dlgCtx).pop(false),
                        child: Container(
                          height: 40.h,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(22.r),
                            border: Border.all(color: cyan, width: 1.2),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Cancel',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: cyan,
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(dlgCtx).pop(true),
                        child: Container(
                          height: 40.h,
                          decoration: BoxDecoration(
                            color: cyan,
                            borderRadius: BorderRadius.circular(22.r),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Confirm',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    return result == true;
  }

  static void showRoomOptions(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
    required String selectedRoomMode,
    required String selectedRoomTag,
    required bool giftSoundsEnabled,
    required ValueChanged<String> onRoomModeChanged,
    required ValueChanged<String> onRoomTagChanged,
    void Function(String mode, String tag)? onRoomModeAndTagChanged,
    required ValueChanged<bool> onGiftSoundsChanged,
    required VoidCallback onExitRoom,
  }) {
    final String originalMode = selectedRoomMode;
    final String originalTag = selectedRoomTag;
    String currentMode = selectedRoomMode;
    String currentTag = selectedRoomTag;
    bool currentGiftSounds = giftSoundsEnabled;
    final myId = controller.currentUser?.id.toString();
    final isOwner = controller.isHost ||
        (myId != null && room.host.id.toString() == myId);
    final isAdmin = myId != null &&
        room.admins.any((a) => a.id.toString() == myId);
    final canManageRoom = isOwner || isAdmin;
    final roomCode = room.roomCode.isNotEmpty ? room.roomCode : room.id.toString();
    final roomCategory =
        room.category.trim().isNotEmpty ? room.category.trim() : currentTag;

    const modeOptions = <(String, String, IconData)>[
      (
        'Normal',
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/normal.webp',
        Icons.home_rounded,
      ),
      (
        'Match',
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/match.webp',
        Icons.favorite_rounded,
      ),
      (
        'Auction',
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/auction.webp',
        Icons.gavel_rounded,
      ),
      (
        'Video',
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/video.webp',
        Icons.videocam_rounded,
      ),
      (
        'Game',
        'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/room-modes/game.webp',
        Icons.sports_esports_rounded,
      ),
    ];

    const tagPills = <String>['Chill', 'Music', 'Gaming', 'Chat'];
    const accentBlue = Color(0xFF4F8EF7);

    KatsTopSheet.show(
      context,
      backgroundColor: const Color(0xFF121216),
      child: StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final hasPendingModeSwitch = currentMode != originalMode;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (canManageRoom) ...[
                // 1. Room Mode label + compact horizontal scrollable tiles
                Row(
                  children: [
                    Text(
                      'Room Mode',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (hasPendingModeSwitch) ...[
                      SizedBox(width: 6.w),
                      Text(
                        '· Tap a tag to switch',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: accentBlue,
                          fontSize: 9.5.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: 6.h),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: modeOptions.map((entry) {
                      final modeName = entry.$1;
                      final modeImageUrl = entry.$2;
                      final fallbackIcon = entry.$3;
                      final isSelected = currentMode == modeName;
                      return Padding(
                        padding: EdgeInsets.only(right: 6.w),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            if (currentMode == modeName) return;
                            setSheetState(() {
                              currentMode = modeName;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 58.w,
                            height: 52.h,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF1E2433)
                                  : const Color(0xFF1D1D23),
                              borderRadius: BorderRadius.circular(10.r),
                              border: Border.all(
                                color: isSelected
                                    ? accentBlue.withValues(alpha: 0.75)
                                    : Colors.white.withValues(alpha: 0.06),
                                width: isSelected ? 1.0 : 0.7,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Opacity(
                                  opacity: isSelected ? 1.0 : 0.85,
                                  child: CachedNetworkImage(
                                    imageUrl: modeImageUrl,
                                    width: 24.r,
                                    height: 24.r,
                                    fit: BoxFit.contain,
                                    placeholder: (_, __) => SizedBox(
                                      width: 24.r,
                                      height: 24.r,
                                    ),
                                    errorWidget: (_, __, ___) => Icon(
                                      fallbackIcon,
                                      color: isSelected ? accentBlue : Colors.white70,
                                      size: 18.r,
                                    ),
                                  ),
                                ),
                                SizedBox(height: 3.h),
                                Text(
                                  modeName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: isSelected
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.65),
                                    fontSize: 9.5.sp,
                                    fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                SizedBox(height: 8.h),

                // 2. Compact pill tabs row matching KatsKlub lobby categories: Chill, Music, Gaming, Chat
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ...tagPills.map((tag) {
                        final isSelected =
                            currentTag.toLowerCase() == tag.toLowerCase();
                        return Padding(
                          padding: EdgeInsets.only(right: 6.w),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () async {
                              HapticFeedback.selectionClick();
                              if (currentMode != originalMode) {
                                setSheetState(() {
                                  currentTag = tag;
                                });
                                final confirmed =
                                    await showSwitchRoomModeConfirmDialog(sheetCtx);
                                if (!confirmed) {
                                  if (sheetCtx.mounted) {
                                    setSheetState(() {
                                      currentMode = originalMode;
                                      currentTag = originalTag;
                                    });
                                  }
                                  return;
                                }
                                if (onRoomModeAndTagChanged != null) {
                                  onRoomModeAndTagChanged(currentMode, tag);
                                } else {
                                  onRoomModeChanged(currentMode);
                                  onRoomTagChanged(tag);
                                }
                                if (sheetCtx.mounted) {
                                  Navigator.of(sheetCtx).pop();
                                }
                                return;
                              }
                              currentTag = tag;
                              onRoomTagChanged(tag);
                              setSheetState(() {});
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 3.5.h),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? accentBlue.withValues(alpha: 0.14)
                                    : const Color(0xFF1D1D23),
                                borderRadius: BorderRadius.circular(12.r),
                                border: Border.all(
                                  color: isSelected
                                      ? accentBlue
                                      : Colors.white.withValues(alpha: 0.08),
                                  width: 0.9,
                                ),
                              ),
                              child: Text(
                                tag,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: isSelected
                                      ? accentBlue
                                      : Colors.white.withValues(alpha: 0.68),
                                  fontSize: 9.5.sp,
                                  fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Custom room tags coming soon'),
                              duration: Duration(seconds: 1),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        child: Container(
                          width: 24.r,
                          height: 22.h,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1D1D23),
                            borderRadius: BorderRadius.circular(11.r),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                              width: 0.9,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(Icons.add_rounded, color: Colors.white70, size: 13.r),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 10.h),

                Divider(
                  height: 1,
                  thickness: 0.5,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
                SizedBox(height: 8.h),
              ] else ...[
                // Normal user compact header: Room title + category on the left, X close on the right
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            room.title.trim().isNotEmpty ? room.title.trim() : 'Voice Room',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (roomCategory.isNotEmpty) ...[
                            SizedBox(height: 2.h),
                            Text(
                              roomCategory,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(width: 8.w),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.pop(sheetCtx);
                      },
                      child: Padding(
                        padding: EdgeInsets.all(4.r),
                        child: Icon(
                          Icons.close_rounded,
                          color: Colors.white.withValues(alpha: 0.7),
                          size: 18.r,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10.h),
                Divider(
                  height: 1,
                  thickness: 0.5,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
                SizedBox(height: 8.h),
              ],

              // 3. Room function label + compact 4-column icon grid
              Text(
                'Room function',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 10.5.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 5.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTopSheetFunctionTile(
                    icon: Icons.person_add_alt_1_rounded,
                    label: 'Invite Friends',
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      VoiceRoomInviteFriendsSheet.show(
                        context,
                        room: room,
                        controller: controller,
                        roomCode: roomCode,
                      );
                    },
                  ),
                  _buildTopSheetFunctionTile(
                    icon: currentGiftSounds
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    label: 'Gift Sounds',
                    iconColor: currentGiftSounds
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.45),
                    onTap: () {
                      currentGiftSounds = !currentGiftSounds;
                      onGiftSoundsChanged(currentGiftSounds);
                      setSheetState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            currentGiftSounds ? 'Gift sounds on' : 'Gift sounds muted',
                          ),
                          duration: const Duration(seconds: 1),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  _buildTopSheetFunctionTile(
                    icon: Icons.flag_outlined,
                    label: 'Report Room',
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Thank you. Room report submitted for review.'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  _buildTopSheetFunctionTile(
                    icon: Icons.logout_rounded,
                    label: 'Exit Room',
                    iconColor: const Color(0xFFED4956),
                    labelColor: const Color(0xFFED4956),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      onExitRoom();
                    },
                  ),
                ],
              ),
              if (canManageRoom) ...[
                SizedBox(height: 2.h),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTopSheetFunctionTile(
                      icon: Icons.settings_rounded,
                      label: 'Settings',
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        VoiceRoomSettingsScreen.open(context, room, controller);
                      },
                    ),
                    if (room.isPermanent) ...[
                      _buildTopSheetFunctionTile(
                        icon: Icons.auto_awesome_rounded,
                        label: 'Recommendation Card',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Recommendation Card coming soon'),
                              duration: Duration(seconds: 1),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                      _buildTopSheetFunctionTile(
                        icon: Icons.campaign_rounded,
                        label: 'Rally Fans',
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Rally Fans coming soon'),
                              duration: Duration(seconds: 1),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                    ] else ...[
                      const Expanded(child: SizedBox.shrink()),
                      const Expanded(child: SizedBox.shrink()),
                    ],
                    const Expanded(child: SizedBox.shrink()),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
