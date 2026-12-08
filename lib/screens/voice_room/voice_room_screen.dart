import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:zego_express_engine/zego_express_engine.dart';
import 'edit_voice_room_screen.dart';
import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import '../../services/voice_room_controller.dart';
import '../../services/zego_voice_service.dart';
import '../../widgets/custom_icons.dart';
import '../../widgets/gif_picker_modal.dart';
import '../../widgets/marquee_text.dart';
import '../../widgets/smooth_bottom_sheet.dart';
import '../../widgets/user_avatar_with_frame.dart';
import '../../widgets/voice_room_gift_sheet.dart';
import '../../widgets/voice_room_music_sheet.dart';
import '../../widgets/voice_room_profile_card.dart';
import '../../widgets/voice_room_set_pin_sheet.dart';
import '../../widgets/voice_seat_widget.dart';

/// Full-Screen WePlay-Style Interactive Voice Room Screen
class VoiceRoomScreen extends StatefulWidget {
  const VoiceRoomScreen({super.key});

  /// Tracks whether the full-screen VoiceRoomScreen is currently mounted
  static bool isScreenOpen = false;

  static Future<void> open(BuildContext context, VoiceRoom room, User user) async {
    final controller = VoiceRoomController();
    await controller.enterRoom(room, user);

    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).push(
        PageRouteBuilder<void>(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (context, animation, secondaryAnimation) {
            return FadeTransition(
              opacity: animation,
              child: const VoiceRoomScreen(),
            );
          },
        ),
      );
    }
  }

  @override
  State<VoiceRoomScreen> createState() => _VoiceRoomScreenState();
}

class _VoiceRoomScreenState extends State<VoiceRoomScreen>
    with SingleTickerProviderStateMixin {
  final TextEditingController _chatTextController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  SVGAAnimationController? _svgaController;
  int _lastHandledGiftToken = -1;
  bool _isSpeakerMuted = false;

  @override
  void initState() {
    super.initState();
    VoiceRoomScreen.isScreenOpen = true;
    _svgaController = SVGAAnimationController(vsync: this);
    VoiceRoomController().addListener(_handleControllerUpdate);
  }

  @override
  void dispose() {
    VoiceRoomScreen.isScreenOpen = false;
    VoiceRoomController().removeListener(_handleControllerUpdate);
    _svgaController?.dispose();
    _chatTextController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  void _handleControllerUpdate() {
    if (!mounted) return;
    final controller = VoiceRoomController();

    // Auto-scroll chat to bottom
    if (controller.messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_chatScrollController.hasClients) {
          _chatScrollController.animateTo(
            _chatScrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }

    // Play SVGA Gift animation whenever a new gift token is emitted (except custom-animated Red Rose)
    final activeGift = controller.activePlayingGift;
    if (activeGift != null && activeGift.svgaUrl.isNotEmpty) {
      if (_lastHandledGiftToken != controller.giftPlayToken) {
        _lastHandledGiftToken = controller.giftPlayToken;
        if (activeGift.id != 'gift_rose') {
          _playSvgaGift(activeGift.svgaUrl);
        }
      }
    }

    setState(() {});
  }

  Future<void> _playSvgaGift(String url) async {
    try {
      final videoItem = url.startsWith('assets/')
          ? await SVGAParser.shared.decodeFromAssets(url)
          : await SVGAParser.shared.decodeFromURL(url);
      if (mounted) {
        _svgaController?.videoItem = videoItem;
        _svgaController?.reset();
        _svgaController?.forward();
      }
    } catch (e) {
      debugPrint('[VoiceRoom] Error playing SVGA gift: $e');
    }
  }

  void _handleSeatTap(VoiceSeat seat) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    if (room == null) return;
    final myId = controller.currentUser?.id;
    final isHost = room.host.id.toString() == myId?.toString();

    if (seat.user == null) {
      if (isHost) {
        // Host tapped an empty seat -> Host moderation (Lock / Unlock seat)
        _showHostSeatModeration(seat);
        return;
      }

      // Guest tapped an empty seat -> Take seat
      if (seat.isLocked) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This seat is locked by the host')),
        );
        return;
      }
      controller.takeSeat(seat.seatIndex);
      return;
    }

    final targetUser = seat.user!;
    final isMe = targetUser.id.toString() == myId?.toString();
    final isTargetOwner = room.host.id.toString() == targetUser.id.toString();
    final isTargetAdmin =
        room.admins.any((a) => a.id.toString() == targetUser.id.toString());
    final isViewerAdmin =
        room.admins.any((a) => a.id.toString() == myId?.toString());

    VoiceRoomProfileCard.show(
      context,
      user: targetUser,
      isRoomOwner: isTargetOwner,
      isRoomAdmin: isTargetAdmin,
      isMe: isMe,
      isMuted: isMe ? controller.isMuted : seat.isMuted,
      onFlirt: isMe ? null : () => controller.sendFlirt(targetUser),
      onSendGift: isMe
          ? null
          : () => VoiceRoomGiftSheet.show(
                context,
                room: room,
                initialReceiver: targetUser,
              ),
      onToggleMute: isMe ? () => controller.toggleMute() : null,
      onLeaveSeat: isMe ? () => controller.leaveSeat() : null,
      onMoreOptions: (!isMe && (isHost || isViewerAdmin))
          ? () => _showManageSeatSheet(seat)
          : null,
    );
  }

  void _showManageSeatSheet(VoiceSeat seat) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    final targetUser = seat.user;
    if (room == null || targetUser == null) return;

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
            VoiceRoomGiftSheet.show(context,
                room: room, initialReceiver: targetUser);
          },
        ),
        KatsSheetItem(
          title: seat.isMuted ? 'Unmute Microphone' : 'Mute Microphone',
          subtitle: seat.isMuted
              ? 'Allow speaker to unmute & talk'
              : 'Mute this speaker\'s microphone',
          icon: seat.isMuted ? Icons.mic_rounded : Icons.mic_off_rounded,
          iconColor: seat.isMuted
              ? const Color(0xFF22C55E)
              : const Color(0xFFED4956),
          onTap: () {
            Navigator.pop(context);
            controller.muteSeat(seat.seatIndex, !seat.isMuted);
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
      ],
    );
  }

  void _showHostSeatModeration(VoiceSeat seat) {
    final controller = VoiceRoomController();
    KatsBottomSheet.showMenu(
      context,
      title: 'Seat ${seat.seatIndex + 1} Management',
      items: [
        KatsSheetItem(
          title: seat.isLocked
              ? 'Unlock Seat ${seat.seatIndex + 1}'
              : 'Lock Seat ${seat.seatIndex + 1}',
          subtitle: seat.isLocked
              ? 'Allow audience to take this seat'
              : 'Prevent audience from taking this seat',
          icon: seat.isLocked
              ? Icons.lock_open_rounded
              : Icons.lock_outline_rounded,
          iconColor: seat.isLocked
              ? const Color(0xFF22C55E)
              : const Color(0xFFFFB800),
          onTap: () {
            Navigator.pop(context);
            controller.lockSeat(seat.seatIndex, !seat.isLocked);
          },
        ),
      ],
    );
  }

  void _showHostStageOptions(BuildContext context, VoiceRoomController controller) {
    KatsBottomSheet.showMenu(
      context,
      title: 'Host Stage Options',
      items: [
        KatsSheetItem(
          title: controller.isMuted
              ? 'Unmute Host Microphone'
              : 'Mute Host Microphone',
          subtitle: controller.isMuted
              ? 'Turn on host mic'
              : 'Mute host mic',
          icon: controller.isMuted
              ? Icons.mic_off_rounded
              : Icons.mic_rounded,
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
            _showVoiceEffectsSheet();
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
              EditVoiceRoomScreen.open(context, controller.currentRoom!, controller);
            },
          ),
      ],
    );
  }

  Future<void> _pickAndSendImage() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
      if (picked == null) return;
      await _uploadAndSendImage(File(picked.path));
    } catch (e) {
      debugPrint('[VoiceRoom] Error picking image: $e');
    }
  }

  Future<void> _uploadAndSendImage(File file) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Sending photo...'),
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
    try {
      final token = await AuthService().getToken();
      final request = http.MultipartRequest('POST', ApiConfig.uri('/api/upload/image'));
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
      final streamed = await request.send();
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final url = data['url'] ?? data['fileUrl'];
        if (url != null && url.toString().isNotEmpty) {
          VoiceRoomController().sendChatMessage(url.toString());
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to upload image')),
          );
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoom] Image upload error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    }
  }

  Future<void> _pickAndSendGif() async {
    try {
      final gif = await showGifPickerModal(context);
      if (gif != null && gif.url.isNotEmpty) {
        VoiceRoomController().sendChatMessage(gif.url);
      }
    } catch (e) {
      debugPrint('[VoiceRoom] Error picking GIF: $e');
    }
  }

  void _showChatInputSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF101012),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      builder: (ctx) {
        bool hasText = _chatTextController.text.trim().isNotEmpty;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 10.w,
                right: 10.w,
                top: 10.h,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 10.h,
              ),
              child: Row(
                children: [
                  // Left 1: Picture attachment icon
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.pop(ctx);
                      _pickAndSendImage();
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

                  // Left 2: GIF icon
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.pop(ctx);
                      _pickAndSendGif();
                    },
                    child: Container(
                      width: 32.r,
                      height: 32.r,
                      alignment: Alignment.center,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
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

                  // Center: Input TextField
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
                        controller: _chatTextController,
                        autofocus: true,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        onChanged: (val) {
                          final currentHasText = val.trim().isNotEmpty;
                          if (currentHasText != hasText) {
                            setSheetState(() {
                              hasText = currentHasText;
                            });
                          }
                        },
                        decoration: InputDecoration(
                          hintText: 'Type message...',
                          hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                          contentPadding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onSubmitted: (val) {
                          if (val.trim().isNotEmpty) {
                            VoiceRoomController().sendChatMessage(val);
                            _chatTextController.clear();
                            Navigator.pop(ctx);
                          }
                        },
                      ),
                    ),
                  ),

                  // Right: Send icon ONLY when text is typed ("sa labas lalabas yung send icon pag may tinaype kanang words")
                  if (hasText) ...[
                    SizedBox(width: 8.w),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        final val = _chatTextController.text;
                        if (val.trim().isNotEmpty) {
                          VoiceRoomController().sendChatMessage(val);
                          _chatTextController.clear();
                          Navigator.pop(ctx);
                        }
                      },
                      child: Container(
                        width: 32.r,
                        height: 32.r,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFFFF8A50), Color(0xFFFF5722)],
                          ),
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.arrow_upward_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _toggleSpeaker() {
    setState(() {
      _isSpeakerMuted = !_isSpeakerMuted;
    });
    try {
      ZegoExpressEngine.instance.muteSpeaker(_isSpeakerMuted);
    } catch (e) {
      debugPrint('[VoiceRoom] Error toggling speaker: $e');
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isSpeakerMuted ? 'Room audio muted' : 'Room audio unmuted'),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showQuickEmojiSheet() {
    final emojis = ['❤️', '🔥', '👏', '😂', '🎉', '✨', '💯', '👍', '😍', '🤩', '🌸', '🍕'];
    KatsBottomSheet.showCustom(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(left: 4.w, bottom: 10.h),
            child: Text(
              'Quick Reactions',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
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
                child: Center(
                  child: Wrap(
                    spacing: 12.w,
                    runSpacing: 12.h,
                    children: emojis.map((e) {
                      return GestureDetector(
                        onTap: () {
                          Navigator.pop(context);
                          VoiceRoomController().sendChatMessage(e);
                        },
                        child: Container(
                          width: 44.r,
                          height: 44.r,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(22.r),
                            border: Border.all(
                              color: const Color(0xFF2C2C2E),
                              width: 0.5,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            e,
                            style: TextStyle(fontSize: 22.sp),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showAudienceListSheet(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    final speakingSeats = room.seats.where((s) => s.user != null).toList();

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
                const Icon(Icons.people_alt_rounded, color: Color(0xFFFFB800), size: 18),
                SizedBox(width: 8.w),
                Text(
                  'Audience & Participants (${room.participantCount})',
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

          // Host Island Card
          ClipRRect(
            borderRadius: BorderRadius.circular(14.r),
            child: Container(
              padding: EdgeInsets.all(12.r),
              color: const Color(0xFF1E1E20),
              child: Row(
                children: [
                  UserAvatarWithFrame(
                    avatarUrl: room.host.avatarUrl,
                    avatarFrame: room.host.avatarFrame,
                    radius: 18.r,
                    preserveLayoutFootprint: true,
                    initials: room.host.fullName.isNotEmpty
                        ? room.host.fullName[0].toUpperCase()
                        : '?',
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                room.host.fullName.isNotEmpty ? room.host.fullName : room.host.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: Colors.white,
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            SizedBox(width: 6.w),
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFB800).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(4.r),
                              ),
                              child: Text(
                                'HOST',
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: const Color(0xFFFFB800),
                                  fontSize: 8.5.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 1.h),
                        Text(
                          '@${room.host.username}',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFF8E8E93),
                            fontSize: 11.sp,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (controller.currentUser?.id.toString() != room.host.id.toString())
                    GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        VoiceRoomGiftSheet.show(context, room: room, initialReceiver: room.host);
                      },
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF7A45), Color(0xFFFF4D4F)],
                          ),
                          borderRadius: BorderRadius.circular(14.r),
                        ),
                        child: Text(
                          'Send Gift',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.white,
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          SizedBox(height: 12.h),

          Padding(
            padding: EdgeInsets.only(left: 4.w, bottom: 6.h),
            child: Text(
              'SEATS & SPEAKING GUESTS',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF8E8E93),
                fontSize: 11.sp,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
          ),

          // Speaking Guests Island Card
          ClipRRect(
            borderRadius: BorderRadius.circular(14.r),
            child: Container(
              color: const Color(0xFF1E1E20),
              child: speakingSeats.isNotEmpty
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < speakingSeats.length; i++) ...[
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
                            child: Row(
                              children: [
                                UserAvatarWithFrame(
                                  avatarUrl: speakingSeats[i].user!.avatarUrl,
                                  avatarFrame: speakingSeats[i].user!.avatarFrame,
                                  radius: 15.r,
                                  preserveLayoutFootprint: true,
                                  initials: speakingSeats[i].user!.fullName.isNotEmpty
                                      ? speakingSeats[i].user!.fullName[0].toUpperCase()
                                      : '?',
                                ),
                                SizedBox(width: 10.w),
                                Expanded(
                                  child: Text(
                                    speakingSeats[i].user!.fullName.isNotEmpty
                                        ? speakingSeats[i].user!.fullName
                                        : speakingSeats[i].user!.username,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      color: Colors.white,
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 2.h),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(4.r),
                                    border: Border.all(
                                      color: const Color(0xFF2C2C2E),
                                      width: 0.5,
                                    ),
                                  ),
                                  child: Text(
                                    'Mic ${speakingSeats[i].seatIndex + 1}',
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      color: const Color(0xFF8E8E93),
                                      fontSize: 10.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (i != speakingSeats.length - 1)
                            Padding(
                              padding: EdgeInsets.only(left: 14.w),
                              child: const Divider(
                                height: 1,
                                thickness: 0.5,
                                color: Color(0xFF2C2C2E),
                              ),
                            ),
                        ],
                      ],
                    )
                  : Padding(
                      padding: EdgeInsets.symmetric(vertical: 16.h, horizontal: 14.w),
                      child: Center(
                        child: Text(
                          'No other guests currently on microphone',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFF8E8E93),
                            fontSize: 12.sp,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeatCluster(VoiceSeat seatA, VoiceSeat seatB) {
    return SizedBox(
      width: 146.w,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VoiceSeatWidget(
            key: ValueKey('voice_seat_${seatA.seatIndex}'),
            seat: seatA,
            isHost: false,
            onTap: () => _handleSeatTap(seatA),
          ),
          SizedBox(
            width: 38.w,
            height: 46.w,
            child: Center(
              child: SizedBox(
                width: 28.w,
                height: 18.h,
                child: CustomPaint(
                  painter: SoundWavePainter(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),
          ),
          VoiceSeatWidget(
            key: ValueKey('voice_seat_${seatB.seatIndex}'),
            seat: seatB,
            isHost: false,
            onTap: () => _handleSeatTap(seatB),
          ),
        ],
      ),
    );
  }

  void _showVoiceEffectsSheet() {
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
                    _effectChip('Normal Voice', () {
                      ZegoVoiceService().setVoiceChanger(ZegoVoiceChangerPreset.None);
                      ZegoVoiceService().setReverb(ZegoReverbPreset.None);
                      Navigator.pop(context);
                    }),
                    _effectChip('Chipmunk', () {
                      ZegoVoiceService().setVoiceChanger(ZegoVoiceChangerPreset.MenToChild);
                      Navigator.pop(context);
                    }),
                    _effectChip('Robot', () {
                      ZegoVoiceService().setVoiceChanger(ZegoVoiceChangerPreset.OptimusPrime);
                      Navigator.pop(context);
                    }),
                    _effectChip('Concert Hall', () {
                      ZegoVoiceService().setReverb(ZegoReverbPreset.ConcertHall);
                      Navigator.pop(context);
                    }),
                    _effectChip('KTV Karaoke', () {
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

  Widget _effectChip(String label, VoidCallback onTap) {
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

  void _handleExit(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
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
                        const Icon(Icons.delete_sweep_rounded, color: Color(0xFFED4956), size: 20),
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
                        child: const Text('Cancel', style: TextStyle(color: Color(0xFF8E8E93))),
                      ),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(dCtx, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFED4956),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.r)),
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

  void _openRoomMusicPicker(VoiceRoomController controller) {
    HapticFeedback.lightImpact();
    VoiceRoomMusicSheet.show(context, controller);
  }

  void _showRoomToolsSheet(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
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
                              controller.isHost
                                  ? (isMusicOn
                                      ? (hasPlayingMusic
                                          ? 'Now playing: $musicTitle'
                                          : 'Enabled: Tap below to browse library')
                                      : 'Enable music playback in the room')
                                  : (isMusicOn
                                      ? (hasPlayingMusic
                                          ? 'Now playing: $musicTitle'
                                          : 'Music active (controlled by host)')
                                      : 'Disabled by room owner'),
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
                      if (controller.isHost)
                        Switch.adaptive(
                          value: isMusicOn,
                          activeThumbColor: const Color(0xFFFF7A45),
                          activeTrackColor: const Color(0xFFFF7A45).withValues(alpha: 0.45),
                          onChanged: (val) {
                            HapticFeedback.lightImpact();
                            controller.toggleMusicEnabled(val);
                            setSheetState(() {});
                            setState(() {});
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
                          if (controller.isHost)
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
                          _openRoomMusicPicker(controller);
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
                      _showVoiceEffectsSheet();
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

  void _showRoomOptions(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    final isHost = controller.isHost ||
        (controller.currentUser != null &&
            room.host.id.toString() == controller.currentUser!.id.toString());

    final headerWidget = Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  room.isPermanent ? 'Permanent Room' : '24-Hour Temporary Room',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: room.isPermanent ? const Color(0xFFFFB800) : const Color(0xFF8E8E93),
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (room.isLocked)
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6.r),
                border: Border.all(color: const Color(0xFF2C2C2E), width: 0.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_rounded, color: Colors.white70, size: 10),
                  SizedBox(width: 4.w),
                  Text(
                    'Locked',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white70,
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    final groups = <KatsSheetGroup>[];

    if (isHost) {
      groups.add(
        KatsSheetGroup(
          title: 'HOST CONTROLS',
          items: [
            KatsSheetItem(
              title: 'Edit Room & Icon',
              subtitle: 'Change room name and set room image icon',
              icon: Icons.edit_note_rounded,
              onTap: () {
                Navigator.pop(context);
                EditVoiceRoomScreen.open(context, room, controller);
              },
            ),
            KatsSheetItem(
              title: room.isLocked ? 'Unlock Room' : 'Lock Room',
              subtitle: room.isLocked
                  ? 'Room is currently locked. Tap to unlock.'
                  : 'Set a 4-digit PIN to restrict room entry.',
              icon: room.isLocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
              iconColor: room.isLocked ? const Color(0xFFFFB800) : null,
              onTap: () async {
                Navigator.pop(context);
                if (room.isLocked) {
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (dCtx) => AlertDialog(
                      backgroundColor: const Color(0xFF101012),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16.r),
                        side: const BorderSide(color: Color(0xFF2C2C2E)),
                      ),
                      title: const Row(
                        children: [
                          Icon(Icons.lock_open_rounded, color: Colors.white, size: 20),
                          SizedBox(width: 8),
                          Text(
                            'Unlock Room?',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      content: const Text(
                        'Anyone will be able to enter your room without a PIN.',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Color(0xFF8E8E93),
                          height: 1.3,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dCtx, false),
                          child: const Text('Cancel', style: TextStyle(color: Color(0xFF8E8E93))),
                        ),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(dCtx, true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFF7A45),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.r)),
                          ),
                          child: const Text('Unlock'),
                        ),
                      ],
                    ),
                  );

                  if (confirm == true) {
                    final ok = await controller.toggleRoomLock(false);
                    if (ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Room is now unlocked.'),
                          backgroundColor: Color(0xFF10B981),
                        ),
                      );
                    }
                  }
                } else {
                  final didLock = await VoiceRoomSetPinSheet.show(context, room, controller);
                  if (didLock == true && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Room is now locked with PIN protection.'),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  }
                }
              },
            ),
            if (!room.isPermanent)
              KatsSheetItem(
                title: 'Dissolve Room',
                subtitle: 'Close room permanently and disconnect all participants',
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
                          const Icon(Icons.delete_sweep_rounded, color: Color(0xFFED4956), size: 20),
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
                          child: const Text('Cancel', style: TextStyle(color: Color(0xFF8E8E93))),
                        ),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(dCtx, true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFED4956),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.r)),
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
      );
    }

    groups.add(
      KatsSheetGroup(
        title: isHost ? 'ROOM DETAILS' : 'ROOM ACTIONS',
        items: [
          KatsSheetItem(
            title: 'Copy Room ID',
            subtitle: 'Room ID: ${room.roomCode.isNotEmpty ? room.roomCode : room.id}',
            icon: Icons.copy_rounded,
            onTap: () {
              Navigator.pop(context);
              Clipboard.setData(ClipboardData(text: room.roomCode.isNotEmpty ? room.roomCode : room.id.toString()));
              HapticFeedback.selectionClick();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Room ID copied: ${room.roomCode.isNotEmpty ? room.roomCode : room.id}'),
                  duration: const Duration(seconds: 2),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
          ),
          if (!isHost) ...[
            KatsSheetItem(
              title: 'Report Room',
              subtitle: 'Report inappropriate content or violation',
              icon: Icons.flag_outlined,
              onTap: () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Thank you. Room report submitted for review.'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
            ),
            KatsSheetItem(
              title: 'Leave Room',
              subtitle: 'Exit this voice room',
              icon: Icons.logout_rounded,
              isDestructive: true,
              onTap: () {
                Navigator.pop(context);
                _handleExit(context, room, controller);
              },
            ),
          ],
        ],
      ),
    );

    KatsBottomSheet.showGroupedMenu(
      context,
      header: headerWidget,
      groups: groups,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;

    if (room == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0F1015),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final seats = room.seats;
    final hostSeat = VoiceSeat(
      seatIndex: 99,
      user: room.host,
      isMuted: controller.isHostMuted,
      soundLevel: controller.hostSoundLevel,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        controller.minimize();
        Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1015),
        body: Stack(
          children: [
            // Background Gradient & Atmosphere
            Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.4),
                  radius: 1.2,
                  colors: [
                    Color(0xFF1E2028),
                    Color(0xFF14151B),
                    Color(0xFF0D0E12),
                  ],
                ),
              ),
            ),

            SafeArea(
              child: Column(
                children: [
                  // WePlay-Style Top Header Bar (Ultra-Compact, Top-Aligned)
                  Padding(
                    padding: EdgeInsets.only(left: 10.w, right: 10.w, top: 2.h, bottom: 4.h),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Back Arrow (<) at the very top (20.r) - Minimizes room to floating pill
                        Padding(
                          padding: EdgeInsets.only(top: 1.h),
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              controller.minimize();
                              Navigator.of(context).pop();
                            },
                          child: Container(
                            width: 20.r,
                            height: 20.r,
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                              size: 12,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // Room Info Capsule (Delicate small words: Title 9sp, ID 7sp)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.38),
                                borderRadius: BorderRadius.circular(14.r),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.1),
                                  width: 0.7,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Cyan Diamond Level Badge
                                  Container(
                                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
                                      ),
                                      borderRadius: BorderRadius.circular(3.r),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.hexagon_rounded, size: 6.5, color: Colors.white),
                                        SizedBox(width: 1.5.w),
                                        Text(
                                          '3',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 6.5.sp,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  SizedBox(width: 4.w),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          room.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.sp,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: () {
                                            HapticFeedback.lightImpact();
                                            Clipboard.setData(ClipboardData(text: '${room.id}'));
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text('Room ID ${room.id} copied!'),
                                                duration: const Duration(seconds: 1),
                                                behavior: SnackBarBehavior.floating,
                                              ),
                                            );
                                          },
                                          child: Text(
                                            '${room.category.isNotEmpty ? room.category : "Music"} P${room.id} Rooms',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.6),
                                              fontSize: 7.sp,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              margin: EdgeInsets.only(top: 2.h, left: 2.w),
                              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(5.r),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.bar_chart_rounded, size: 8, color: Color(0xFFFFB800)),
                                  SizedBox(width: 2.w),
                                  Text(
                                    'Hourly Ranking',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.75),
                                      fontSize: 7.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: 5.w),

                      // Right Controls: [-] Minimize, [ 1 ] Participant, [...] Options (Nasa pinakataas at size 20)
                      Padding(
                        padding: EdgeInsets.only(top: 1.h),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 1. Minimize pill [-] (20.r)
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                controller.minimize();
                                Navigator.of(context).pop();
                              },
                              child: Container(
                                width: 20.r,
                                height: 20.r,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Container(
                                    width: 7.w,
                                    height: 1.4.h,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      borderRadius: BorderRadius.circular(1),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 4.w),

                            // 2. Audience / Participant Pill [ 1 ] (20.r)
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                _showAudienceListSheet(context, room, controller);
                              },
                              child: Container(
                                height: 20.r,
                                padding: EdgeInsets.symmetric(horizontal: 6.w),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10.r),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${room.participantCount}',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 6.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 4.w),

                            // 3. More options [...] (Unwrapped clean icon)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                _showRoomOptions(context, room, controller);
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 2.h),
                                child: const Icon(
                                  Icons.more_horiz_rounded,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 4.h),

                // Host Stage Area (Center Top)
                Center(
                  child: VoiceSeatWidget(
                    key: const ValueKey('voice_seat_host'),
                    seat: hostSeat,
                    isHost: true,
                    isAway: controller.isHostInRoom != true,
                    onTap: () {
                      VoiceRoomProfileCard.show(
                        context,
                        user: room.host,
                        isRoomOwner: true,
                        isRoomAdmin: false,
                        isMe: controller.isHost,
                        isMuted: controller.isMuted,
                        onFlirt: controller.isHost
                            ? null
                            : () => controller.sendFlirt(room.host),
                        onSendGift: controller.isHost
                            ? null
                            : () => VoiceRoomGiftSheet.show(
                                  context,
                                  room: room,
                                  initialReceiver: room.host,
                                ),
                        onToggleMute: controller.isHost
                            ? () => controller.toggleMute()
                            : null,
                        onHostStageOptions: controller.isHost
                            ? () => _showHostStageOptions(context, controller)
                            : null,
                        onMoreOptions: controller.isHost
                            ? () => _showHostStageOptions(context, controller)
                            : null,
                      );
                    },
                  ),
                ),

                SizedBox(height: 14.h),

                // WePlay 8 Guest Seats in Two 2x2 Clusters with Wave Connectors
                RepaintBoundary(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10.w),
                    child: Column(
                      children: [
                        // Row 1: Left Pair (0, 1) & Right Pair (2, 3)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildSeatCluster(
                              seats.isNotEmpty ? seats[0] : VoiceSeat(seatIndex: 0),
                              seats.length > 1 ? seats[1] : VoiceSeat(seatIndex: 1),
                            ),
                            SizedBox(width: 26.w),
                            _buildSeatCluster(
                              seats.length > 2 ? seats[2] : VoiceSeat(seatIndex: 2),
                              seats.length > 3 ? seats[3] : VoiceSeat(seatIndex: 3),
                            ),
                          ],
                        ),
                        SizedBox(height: 16.h),
                        // Row 2: Left Pair (4, 5) & Right Pair (6, 7)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildSeatCluster(
                              seats.length > 4 ? seats[4] : VoiceSeat(seatIndex: 4),
                              seats.length > 5 ? seats[5] : VoiceSeat(seatIndex: 5),
                            ),
                            SizedBox(width: 26.w),
                            _buildSeatCluster(
                              seats.length > 6 ? seats[6] : VoiceSeat(seatIndex: 6),
                              seats.length > 7 ? seats[7] : VoiceSeat(seatIndex: 7),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                SizedBox(height: 6.h),

                // Live Floating Chat Stream (Directly under seats 5, 6, 7, 8)
                Expanded(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      RepaintBoundary(
                        child: Container(
                          margin: EdgeInsets.symmetric(horizontal: 14.w),
                    child: ListView.builder(
                      controller: _chatScrollController,
                      padding: EdgeInsets.only(top: 2.h, bottom: 4.h),
                      itemCount: controller.messages.length,
                      itemBuilder: (context, index) {
                        final msg = controller.messages[index];

                        if (msg.isSystem) {
                          final isFlirt = msg.message.contains('flirted with');
                          final isGift = !isFlirt && msg.message.contains('sent');
                          final isNotice = msg.message.startsWith('Notice:') || msg.sender.username == 'Notice';
                          final isRegulations = msg.message.contains('strictly forbidden') || msg.message.contains('Regulations');
                          final isHq = msg.message.contains('high quality mode');
                          final isMusic = msg.message.contains('🎵') || msg.message.toLowerCase().contains('queued');

                          Color accentColor = const Color(0xFFFFB800);
                          String badgePrefix = 'System: ';
                          String contentText = msg.message;

                          if (isFlirt) {
                            accentColor = const Color(0xFFFF4D8D);
                            badgePrefix = '';
                            contentText = msg.message;
                          } else if (isMusic) {
                            accentColor = const Color(0xFFFF7A45);
                            badgePrefix = '';
                            contentText = msg.message;
                          } else if (isNotice) {
                            accentColor = const Color(0xFFFF7A45);
                            badgePrefix = 'Notice: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^Notice:\s*'), '');
                          } else if (isRegulations) {
                            accentColor = const Color(0xFF10B981);
                            badgePrefix = 'System: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^System:\s*'), '');
                          } else if (isHq) {
                            accentColor = const Color(0xFF60A5FA);
                            badgePrefix = 'System: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^System:\s*'), '');
                          }

                          return Container(
                            margin: EdgeInsets.symmetric(vertical: 2.5.h),
                            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.38),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: accentColor.withValues(alpha: 0.28),
                                width: 0.8,
                              ),
                            ),
                            child: isFlirt
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.favorite_rounded,
                                        color: accentColor,
                                        size: 13.r,
                                      ),
                                      SizedBox(width: 5.w),
                                      Flexible(
                                        child: Text(
                                          msg.message.replaceFirst('💘 ', ''),
                                          style: TextStyle(
                                            color: const Color(0xFFFFB3CE),
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w600,
                                            fontFamily: 'SF Pro Rounded',
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : isGift
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CustomIcons.giftBox(color: accentColor, size: 12),
                                      SizedBox(width: 5.w),
                                      Flexible(
                                        child: Text(
                                          msg.message,
                                          style: TextStyle(
                                            color: accentColor,
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : isMusic
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.queue_music_rounded, color: accentColor, size: 14.r),
                                          SizedBox(width: 5.w),
                                          Flexible(
                                            child: Text(
                                              msg.message,
                                              style: TextStyle(
                                                color: Colors.white.withValues(alpha: 0.95),
                                                fontSize: 11.5.sp,
                                                fontWeight: FontWeight.w500,
                                                fontFamily: 'SF Pro Rounded',
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : RichText(
                                    text: TextSpan(
                                      children: [
                                        TextSpan(
                                          text: badgePrefix,
                                          style: TextStyle(
                                            color: accentColor,
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w700,
                                            fontFamily: 'SF Pro Rounded',
                                          ),
                                        ),
                                        TextSpan(
                                          text: contentText,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.95),
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w400,
                                            height: 1.32,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                          );
                        }

                        final isMedia = msg.message.startsWith('http') &&
                            (msg.message.contains('.gif') ||
                             msg.message.contains('giphy.com') ||
                             msg.message.contains('tenor.com') ||
                             msg.message.contains('/attachments/') ||
                             msg.message.contains('.webp') ||
                             msg.message.contains('.png') ||
                             msg.message.contains('.jpg') ||
                             msg.message.contains('.jpeg'));

                        return Container(
                          margin: EdgeInsets.symmetric(vertical: 2.5.h),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // 1. User Header: Avatar (same size as font) + Name (reduced weight) + Charm Badge
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  ClipOval(
                                    child: SizedBox(
                                      width: 14.r,
                                      height: 14.r,
                                      child: msg.sender.avatarUrl.trim().isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: msg.sender.avatarUrl.trim(),
                                              fit: BoxFit.cover,
                                              placeholder: (_, __) => Container(
                                                color: Colors.white12,
                                              ),
                                              errorWidget: (_, __, ___) => Container(
                                                color: const Color(0xFFFF7A45),
                                                alignment: Alignment.center,
                                                child: Text(
                                                  msg.sender.fullName.isNotEmpty
                                                      ? msg.sender.fullName[0].toUpperCase()
                                                      : '?',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 7.5.sp,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            )
                                          : Container(
                                              color: const Color(0xFFFF7A45),
                                              alignment: Alignment.center,
                                              child: Text(
                                                msg.sender.fullName.isNotEmpty
                                                    ? msg.sender.fullName[0].toUpperCase()
                                                    : '?',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 7.5.sp,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                  SizedBox(width: 4.5.w),
                                  Flexible(
                                    child: Text(
                                      msg.sender.fullName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: const Color(0xFFFF8A50),
                                        fontSize: 11.5.sp,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: 4.w),
                                  Image.asset(
                                    msg.sender.charmBadgeAsset,
                                    height: 11.5.h,
                                    fit: BoxFit.contain,
                                    errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
                                  ),
                                ],
                              ),
                              SizedBox(height: 3.h),

                              // 2. Message Bubble (Gift message with indentation + Charm line inside bubble, or regular message pill)
                              if (msg.isGiftMessage)
                                Padding(
                                  padding: EdgeInsets.only(left: 18.w),
                                  child: Container(
                                    padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.44),
                                      borderRadius: BorderRadius.circular(12.r),
                                      border: Border.all(
                                        color: const Color(0xFFFFB800).withValues(alpha: 0.30),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: IntrinsicWidth(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          RichText(
                                            text: TextSpan(
                                              style: TextStyle(
                                                fontFamily: 'SF Pro Rounded',
                                                color: Colors.white.withValues(alpha: 0.94),
                                                fontSize: 11.5.sp,
                                                fontWeight: FontWeight.w400,
                                                height: 1.32,
                                              ),
                                              children: [
                                                WidgetSpan(
                                                  alignment: PlaceholderAlignment.middle,
                                                  child: Padding(
                                                    padding: EdgeInsets.only(right: 4.w),
                                                    child: CustomIcons.giftBox(
                                                      color: const Color(0xFFFFB800),
                                                      size: 12,
                                                    ),
                                                  ),
                                                ),
                                                const TextSpan(text: 'Send '),
                                                TextSpan(
                                                  text: msg.giftReceiver!.fullName,
                                                  style: const TextStyle(
                                                    color: Color(0xFFFF85B3),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const TextSpan(text: ' '),
                                                TextSpan(
                                                  text: '${msg.gift!.name} x${msg.giftQuantity}',
                                                  style: const TextStyle(
                                                    color: Color(0xFFFFD166),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                if (msg.giftComboCount > 1)
                                                  TextSpan(
                                                    text: ' (${msg.giftComboCount} combo)',
                                                    style: const TextStyle(
                                                      color: Color(0xFFFF6B9D),
                                                      fontWeight: FontWeight.w800,
                                                    ),
                                                  ),
                                                TextSpan(
                                                  text: ', ${msg.gift!.chatCaption}',
                                                  style: TextStyle(
                                                    color: Colors.white.withValues(alpha: 0.90),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Container(
                                            margin: EdgeInsets.symmetric(vertical: 4.5.h),
                                            height: 0.7,
                                            color: Colors.white.withValues(alpha: 0.14),
                                          ),
                                          RichText(
                                            text: TextSpan(
                                              style: TextStyle(
                                                fontFamily: 'SF Pro Rounded',
                                                fontSize: 10.5.sp,
                                                height: 1.25,
                                              ),
                                              children: [
                                                TextSpan(
                                                  text: 'Receiver received ',
                                                  style: TextStyle(
                                                    color: Colors.white.withValues(alpha: 0.88),
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                                ),
                                                TextSpan(
                                                  text: 'Charm +${msg.charmGained}',
                                                  style: const TextStyle(
                                                    color: Color(0xFFFFD166),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                )
                              else
                              Container(
                                padding: isMedia
                                    ? EdgeInsets.all(3.r)
                                    : EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.42),
                                  borderRadius: BorderRadius.circular(12.r),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    width: 0.7,
                                  ),
                                ),
                                child: isMedia
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(9.r),
                                        child: CachedNetworkImage(
                                          imageUrl: msg.message,
                                          height: 95.h,
                                          fit: BoxFit.cover,
                                          placeholder: (context, url) => Container(
                                            width: 95.w,
                                            height: 95.h,
                                            color: Colors.white10,
                                            child: const Center(
                                              child: SizedBox(
                                                width: 16,
                                                height: 16,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: Color(0xFFFF7A45),
                                                ),
                                              ),
                                            ),
                                          ),
                                          errorWidget: (context, url, error) => const Icon(
                                            Icons.broken_image_rounded,
                                            color: Colors.white38,
                                            size: 24,
                                          ),
                                        ),
                                      )
                                    : Text(
                                        msg.message,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.95),
                                          fontSize: 11.5.sp,
                                          fontWeight: FontWeight.w400,
                                          height: 1.28,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                      // Left-edge Slanted Gift Banner aligned directly below the seats
                      if (controller.activePlayingGift != null)
                        Positioned(
                          top: 2.h,
                          left: 0,
                          child: IgnorePointer(
                            child: _SlantedGiftBanner(
                              key: ValueKey(
                                'gift_banner_${controller.activeGiftSender?.id}_${controller.activeGiftReceiver?.id}_${controller.activePlayingGift?.id}',
                              ),
                              sender: controller.activeGiftSender,
                              receiver: controller.activeGiftReceiver,
                              gift: controller.activePlayingGift!,
                              comboCount: controller.activeGiftComboCount,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                SizedBox(height: 10.h),

                // WePlay Bottom Action Bar (All Icons Wrapped in Glassmorphic Pills)
                Container(
                  padding: EdgeInsets.only(
                    left: 8.w,
                    right: 8.w,
                    top: 6.h,
                    bottom: 6.h,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.5),
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      // 1. Speaker Pill Button (Audio Output)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _toggleSpeaker();
                        },
                        child: Container(
                          width: 28.r,
                          height: 28.r,
                          decoration: BoxDecoration(
                            color: _isSpeakerMuted
                                ? const Color(0xFFEF4444).withValues(alpha: 0.18)
                                : Colors.white.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _isSpeakerMuted
                                  ? const Color(0xFFEF4444).withValues(alpha: 0.4)
                                  : Colors.white.withValues(alpha: 0.14),
                              width: 0.7,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            _isSpeakerMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            color: _isSpeakerMuted ? const Color(0xFFEF4444) : Colors.white,
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // 2. Microphone Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          if (!controller.isOnMic) {
                            final empty = seats.firstWhere(
                              (s) => s.user == null && !s.isLocked,
                              orElse: () => VoiceSeat(seatIndex: -1),
                            );
                            if (empty.seatIndex >= 0) {
                              controller.takeSeat(empty.seatIndex);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('All mic seats are occupied')),
                              );
                            }
                          } else {
                            controller.toggleMute();
                            setState(() {});
                          }
                        },
                        child: Container(
                          width: 28.r,
                          height: 28.r,
                          decoration: BoxDecoration(
                            color: controller.isOnMic && controller.isMuted
                                ? const Color(0xFFEF4444).withValues(alpha: 0.18)
                                : (controller.isOnMic
                                    ? const Color(0xFF10B981).withValues(alpha: 0.18)
                                    : Colors.white.withValues(alpha: 0.1)),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: controller.isOnMic && controller.isMuted
                                  ? const Color(0xFFEF4444).withValues(alpha: 0.4)
                                  : (controller.isOnMic
                                      ? const Color(0xFF10B981).withValues(alpha: 0.4)
                                      : Colors.white.withValues(alpha: 0.14)),
                              width: 0.7,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: controller.isOnMic && controller.isMuted
                              ? CustomIcons.micOffParty(
                                  color: const Color(0xFFEF4444),
                                  size: 17.r,
                                )
                              : CustomIcons.micParty(
                                  color: controller.isOnMic
                                      ? const Color(0xFF10B981)
                                      : Colors.white,
                                  size: 17.r,
                                ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // 3. Type message... Pill Input (Takes flex)
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _showChatInputSheet();
                          },
                          child: Container(
                            height: 28.r,
                            padding: EdgeInsets.symmetric(horizontal: 10.w),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14.r),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                                width: 0.7,
                              ),
                            ),
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                Text(
                                  'Type...',
                                  style: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // 4. Emoji Reaction Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showQuickEmojiSheet();
                        },
                        child: Container(
                          width: 28.r,
                          height: 28.r,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                              width: 0.7,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.sentiment_satisfied_alt_rounded,
                            color: Colors.white,
                            size: 17.5.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // 5. Gift Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          VoiceRoomGiftSheet.show(context, room: room);
                        },
                        child: Container(
                          width: 28.r,
                          height: 28.r,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF7A45).withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFFF7A45).withValues(alpha: 0.35),
                              width: 0.7,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: CustomIcons.giftBox(
                            color: const Color(0xFFFF7A45),
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // 6. Voice Effects Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showVoiceEffectsSheet();
                        },
                        child: Container(
                          width: 28.r,
                          height: 28.r,
                          decoration: BoxDecoration(
                            color: const Color(0xFFA78BFA).withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFA78BFA).withValues(alpha: 0.35),
                              width: 0.7,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: CustomIcons.sparkles(
                            color: const Color(0xFFA78BFA),
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 4.w),

                      // 7. Grid / Tools Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showRoomToolsSheet(context, room, controller);
                        },
                        child: Container(
                          width: 28.r,
                          height: 28.r,
                          decoration: BoxDecoration(
                            color: controller.isMusicEnabled
                                ? const Color(0xFFFF7A45).withValues(alpha: 0.22)
                                : Colors.white.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: controller.isMusicEnabled
                                  ? const Color(0xFFFF7A45).withValues(alpha: 0.5)
                                  : Colors.white.withValues(alpha: 0.14),
                              width: 0.7,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.grid_view_rounded,
                            color: controller.isMusicEnabled ? const Color(0xFFFF7A45) : Colors.white,
                            size: 16.5.r,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Floating "Add Music / Now Playing" Overlay Pill (Top Right, directly below more options [...])
          if (controller.isMusicEnabled || controller.roomMusicTitle.isNotEmpty || controller.musicQueue.isNotEmpty)
            Positioned(
              top: MediaQuery.of(context).padding.top + 34.h,
              right: 10.w,
              child: Builder(
                builder: (context) {
                  final effectiveTrack = controller.roomCdnTrack ??
                      (controller.musicQueue.isNotEmpty
                          ? (controller.currentQueueIndex >= 0 && controller.currentQueueIndex < controller.musicQueue.length
                              ? controller.musicQueue[controller.currentQueueIndex]
                              : controller.musicQueue.first)
                          : null);
                  final musicTitle = controller.roomMusicTitle.isNotEmpty
                      ? controller.roomMusicTitle
                      : (effectiveTrack?.title ?? '');
                  final musicArtwork = controller.roomMusicArtwork.isNotEmpty
                      ? controller.roomMusicArtwork
                      : (effectiveTrack?.artworkUrl ?? '');
                  final hasMusic = musicTitle.isNotEmpty;
                  final isLoading = controller.isRoomMusicLoading;

                  // 1. If we have track info (loading or playing), show artwork + title + state
                  if (hasMusic) {
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        VoiceRoomMusicSheet.show(context, controller);
                      },
                      child: Container(
                        height: 22.h,
                        padding: EdgeInsets.symmetric(horizontal: 6.w),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141522).withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(12.r),
                          border: Border.all(
                            color: const Color(0xFFFF7A45).withValues(alpha: 0.75),
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFFF7A45).withValues(alpha: 0.25),
                              blurRadius: 6,
                              offset: const Offset(0, 1),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ClipOval(
                              child: musicArtwork.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: musicArtwork,
                                      width: 14.r,
                                      height: 14.r,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) => Container(
                                        width: 14.r,
                                        height: 14.r,
                                        color: const Color(0xFFFF7A45),
                                        child: Icon(Icons.music_note_rounded, size: 9.r, color: Colors.white),
                                      ),
                                    )
                                  : Container(
                                      width: 14.r,
                                      height: 14.r,
                                      decoration: const BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          colors: [Color(0xFFFF7A45), Color(0xFFEC4899)],
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Icon(Icons.music_note_rounded, size: 9.r, color: Colors.white),
                                    ),
                            ),
                            SizedBox(width: 4.w),
                            MarqueeText(
                              text: musicTitle,
                              maxWidth: 72.w,
                              isPlaying: controller.isRoomMusicPlaying && !isLoading,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9.5.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(width: 4.w),
                            if (isLoading)
                              SizedBox(
                                width: 11.r,
                                height: 11.r,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 1.6,
                                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFF7A45)),
                                ),
                              )
                            else
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  controller.togglePauseRoomMusic();
                                },
                                child: Icon(
                                  controller.isRoomMusicPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  size: 13.r,
                                  color: const Color(0xFFFF7A45),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }

                  // 2. If loading with no track info yet, show compact loading pill
                  if (isLoading) {
                    return Container(
                      height: 22.h,
                      padding: EdgeInsets.symmetric(horizontal: 7.w),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141522).withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(12.r),
                        border: Border.all(
                          color: const Color(0xFFFF7A45).withValues(alpha: 0.7),
                          width: 0.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.4),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 10.r,
                            height: 10.r,
                            child: const CircularProgressIndicator(
                              strokeWidth: 1.8,
                              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFF7A45)),
                            ),
                          ),
                          SizedBox(width: 4.w),
                          Text(
                            'Loading...',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9.5.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  // No track playing yet: Show compact "Add Music +"
                  return GestureDetector(
                    onTap: () => _openRoomMusicPicker(controller),
                    child: Container(
                      height: 22.h,
                      padding: EdgeInsets.symmetric(horizontal: 7.w),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141522).withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(12.r),
                        border: Border.all(
                          color: const Color(0xFFFF7A45).withValues(alpha: 0.7),
                          width: 0.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF7A45).withValues(alpha: 0.2),
                            blurRadius: 4,
                          ),
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.4),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 14.r,
                            height: 14.r,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [Color(0xFFFF7A45), Color(0xFFEC4899)],
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.music_note_rounded,
                              size: 9.r,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(width: 4.w),
                          Text(
                            'Add Music',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9.5.sp,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Icon(
                            Icons.add_rounded,
                            size: 11.r,
                            color: const Color(0xFFFF7A45),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          // Flirt Floating Heart Burst Overlay
          if (controller.activeFlirtSender != null &&
              controller.activeFlirtReceiver != null)
            Positioned.fill(
              child: IgnorePointer(
                child: _FlirtHeartBurstOverlay(
                  key: ValueKey('flirt_burst_${controller.flirtEventToken}'),
                  senderName: controller.activeFlirtSender!.fullName,
                  receiverName: controller.activeFlirtReceiver!.fullName,
                ),
              ),
            ),

          // Custom Center Rise-Fade-In & Drop-Fade-Out Red Rose Animation Overlay
          if (controller.activePlayingGift?.id == 'gift_rose')
            Positioned.fill(
              child: IgnorePointer(
                child: _RedRoseGiftOverlay(
                  key: ValueKey('rose_gift_${controller.giftPlayToken}'),
                ),
              ),
            )
          // Full Screen SVGA Gift Player Animation Overlay (all other gifts)
          else if (controller.activePlayingGift != null && _svgaController != null)
            Positioned.fill(
              child: IgnorePointer(
                child: SVGAImage(_svgaController!),
              ),
            ),

          // Floating Rapid-Tap Gift Combo Button (Bottom-Right, 5s countdown)
          if (controller.isComboActive)
            Positioned(
              right: 14.w,
              bottom: 78.h,
              child: _GiftComboButton(
                key: ValueKey('combo_btn_${controller.comboGift!.id}_${controller.comboReceiver!.id}'),
                gift: controller.comboGift!,
                sessionToken: controller.comboSessionToken,
                onTap: () {
                  HapticFeedback.lightImpact();
                  final ok = controller.triggerComboTap();
                  if (!ok && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Insufficient Kats Coins. Top up in your profile!'),
                        backgroundColor: Color(0xFFEF4444),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  }
                },
              ),
            ),
        ],
      ),
    ),
  );
}
}

/// ECG / Sound Wave waveform painter connecting horizontal voice seat pairs (WePlay style)
class SoundWavePainter extends CustomPainter {
  final Color color;
  const SoundWavePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final w = size.width;
    final h = size.height;
    final cy = h / 2;

    final path = Path();
    path.moveTo(0, cy);
    path.lineTo(w * 0.28, cy);
    path.lineTo(w * 0.38, cy + 4);
    path.lineTo(w * 0.48, cy - 7);
    path.lineTo(w * 0.58, cy + 7);
    path.lineTo(w * 0.68, cy - 3);
    path.lineTo(w * 0.74, cy);
    path.lineTo(w, cy);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant SoundWavePainter oldDelegate) => oldDelegate.color != color;
}

/// Floating heart burst + rose banner overlay when someone sends a Flirt in the room.
class _FlirtHeartBurstOverlay extends StatefulWidget {
  const _FlirtHeartBurstOverlay({
    super.key,
    required this.senderName,
    required this.receiverName,
  });

  final String senderName;
  final String receiverName;

  @override
  State<_FlirtHeartBurstOverlay> createState() => _FlirtHeartBurstOverlayState();
}

class _FlirtHeartBurstOverlayState extends State<_FlirtHeartBurstOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const _heartCount = 14;
  late final List<_HeartParticle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    _particles = List.generate(_heartCount, (i) {
      return _HeartParticle(
        startX: 0.15 + rng.nextDouble() * 0.70,
        driftX: (rng.nextDouble() - 0.5) * 0.18,
        delay: rng.nextDouble() * 0.32,
        size: 16.0 + rng.nextDouble() * 18.0,
        rotation: (rng.nextDouble() - 0.5) * 0.6,
        color: i.isEven ? const Color(0xFFFF4D8D) : const Color(0xFFFF85B3),
      );
    });

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // Banner fades in quickly, stays visible, then fades out cleanly
        final bannerOpacity = t < 0.12
            ? (t / 0.12)
            : (t > 0.80 ? ((1.0 - t) / 0.20).clamp(0.0, 1.0) : 1.0);
        final bannerScale = t < 0.15
            ? Curves.easeOutBack.transform((t / 0.15).clamp(0.0, 1.0))
            : 1.0;

        return Stack(
          children: [
            // Floating hearts rising from lower-mid screen
            for (final p in _particles)
              Builder(
                builder: (_) {
                  final localT =
                      ((t - p.delay) / (1.0 - p.delay)).clamp(0.0, 1.0);
                  if (localT <= 0.0 || localT >= 1.0) {
                    return const SizedBox.shrink();
                  }
                  final y = size.height * (0.72 - localT * 0.52);
                  final x = size.width *
                      (p.startX + math.sin(localT * math.pi * 2) * p.driftX);
                  final opacity = localT < 0.18
                      ? localT / 0.18
                      : (1.0 - ((localT - 0.55) / 0.45).clamp(0.0, 1.0));
                  final scale = 0.65 + Curves.easeOut.transform(localT) * 0.55;

                  return Positioned(
                    left: x - p.size / 2,
                    top: y - p.size / 2,
                    child: Opacity(
                      opacity: opacity.clamp(0.0, 1.0),
                      child: Transform.rotate(
                        angle: p.rotation,
                        child: Transform.scale(
                          scale: scale,
                          child: Icon(
                            Icons.favorite_rounded,
                            color: p.color,
                            size: p.size,
                            shadows: [
                              Shadow(
                                color: p.color.withValues(alpha: 0.6),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Top floating flirt pill banner
            Positioned(
              top: 108.h,
              left: 24.w,
              right: 24.w,
              child: Center(
                child: Opacity(
                  opacity: bannerOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: bannerScale,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14.w,
                        vertical: 8.h,
                      ),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF831843), Color(0xFFBE185D), Color(0xFFEC4899)],
                        ),
                        borderRadius: BorderRadius.circular(24.r),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFF4D8D).withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 16.r,
                          ),
                          SizedBox(width: 6.w),
                          Flexible(
                            child: Text(
                              '${widget.senderName} flirted with ${widget.receiverName}!',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeartParticle {
  final double startX;
  final double driftX;
  final double delay;
  final double size;
  final double rotation;
  final Color color;

  const _HeartParticle({
    required this.startX,
    required this.driftX,
    required this.delay,
    required this.size,
    required this.rotation,
    required this.color,
  });
}

/// Compact left-side gift banner with a slanted right edge (live-room style).
class _SlantedGiftBanner extends StatelessWidget {
  const _SlantedGiftBanner({
    super.key,
    required this.sender,
    required this.receiver,
    required this.gift,
    this.comboCount = 1,
  });

  final VoiceRoomUser? sender;
  final VoiceRoomUser? receiver;
  final VoiceRoomGift gift;
  final int comboCount;

  @override
  Widget build(BuildContext context) {
    final senderName = sender?.fullName.isNotEmpty == true
        ? sender!.fullName
        : (sender?.username ?? 'User');
    final receiverName = receiver?.fullName.isNotEmpty == true
        ? receiver!.fullName
        : (receiver?.username ?? 'User');
    final effectiveCombo = comboCount < 1 ? 1 : comboCount;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Transform.translate(
          offset: Offset(-60.w * (1.0 - value), 0),
          child: Opacity(opacity: value.clamp(0.0, 1.0), child: child),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Stack(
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
                                Text(
                                  senderName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 10.5.sp,
                                    fontWeight: FontWeight.w800,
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
                                      height: 1.15,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: 'Sent ',
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.78),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      TextSpan(
                                        text: receiverName,
                                        style: const TextStyle(
                                          color: Color(0xFFFFD166),
                                          fontWeight: FontWeight.w700,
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
                right: 12.w,
                child: gift.id == 'gift_rose'
                    ? _RedRoseVectorIcon(size: 24.r)
                    : Text(
                        gift.emoji,
                        style: TextStyle(fontSize: 20.sp),
                      ),
              ),
            ],
          ),
          // Popping combo multiplier right beside the slanted edge (x1, x2, x3...)
          SizedBox(width: 4.w),
          TweenAnimationBuilder<double>(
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
        ],
      ),
    );
  }
}

/// Floating circular rapid-tap Gift Combo button with a 5-second countdown ring.
class _GiftComboButton extends StatefulWidget {
  const _GiftComboButton({
    super.key,
    required this.gift,
    required this.sessionToken,
    required this.onTap,
  });

  final VoiceRoomGift gift;
  final int sessionToken;
  final VoidCallback onTap;

  @override
  State<_GiftComboButton> createState() => _GiftComboButtonState();
}

class _GiftComboButtonState extends State<_GiftComboButton>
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
  void didUpdateWidget(covariant _GiftComboButton oldWidget) {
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

/// Romantic single Red Rose gift animation:
/// Rises gently with fade-in to center -> soft glowing bloom -> drops gently with fade-out.
class _RedRoseGiftOverlay extends StatefulWidget {
  const _RedRoseGiftOverlay({super.key});

  @override
  State<_RedRoseGiftOverlay> createState() => _RedRoseGiftOverlayState();
}

class _RedRoseGiftOverlayState extends State<_RedRoseGiftOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..forward();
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

        // Phase 1 (0.00 -> 0.28): Rise from below (+70.h -> 0) & fade in (0 -> 1)
        // Phase 2 (0.28 -> 0.65): Gentle center bloom hover
        // Phase 3 (0.65 -> 1.00): Drop downward (0 -> +88.h) & fade out (1 -> 0)
        double dy;
        double opacity;
        double scale;
        double angle;

        if (t < 0.28) {
          final p = Curves.easeOutCubic.transform(t / 0.28);
          dy = 70.h * (1.0 - p);
          opacity = Curves.easeOut.transform((t / 0.22).clamp(0.0, 1.0));
          scale = 0.72 + (0.32 * p); // 0.72 -> 1.04
          angle = -0.10 * (1.0 - p);
        } else if (t < 0.65) {
          final p = (t - 0.28) / 0.37;
          final hover = math.sin(p * math.pi);
          dy = -6.h * hover;
          opacity = 1.0;
          scale = 1.04 - (0.04 * p) + (0.04 * hover);
          angle = 0.03 * math.sin(p * math.pi * 2);
        } else {
          final p = Curves.easeInCubic.transform((t - 0.65) / 0.35);
          dy = 88.h * p;
          opacity = (1.0 - Curves.easeIn.transform(p)).clamp(0.0, 1.0);
          scale = 1.0 - (0.16 * p);
          angle = 0.14 * p;
        }

        final glowOpacity = (opacity * 0.65).clamp(0.0, 1.0);

        return Center(
          child: Transform.translate(
            offset: Offset(0, dy),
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
                        // Soft romantic crimson/rose radial aura behind the rose
                        Container(
                          width: 150.w,
                          height: 150.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                const Color(0xFFFF2E63).withValues(alpha: 0.42 * glowOpacity),
                                const Color(0xFFFF6B9D).withValues(alpha: 0.18 * glowOpacity),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.55, 1.0],
                            ),
                          ),
                        ),
                        // Tiny subtle sparkles orbiting the rose
                        for (int i = 0; i < 6; i++)
                          Builder(
                            builder: (_) {
                              final baseAngle = (i * math.pi / 3) + (t * 0.9);
                              final dist = (48.w + (i.isEven ? 12.w : 4.w)) * (0.8 + 0.25 * math.sin(t * math.pi));
                              final sx = math.cos(baseAngle) * dist;
                              final sy = math.sin(baseAngle) * dist;
                              final sparkleAlpha = (0.35 + 0.65 * math.sin((t * math.pi * 2) + i).abs()) * opacity;
                              return Transform.translate(
                                offset: Offset(sx, sy),
                                child: Icon(
                                  Icons.auto_awesome_rounded,
                                  size: i.isEven ? 12.r : 9.r,
                                  color: (i.isEven ? const Color(0xFFFFD166) : const Color(0xFFFFB3CE))
                                      .withValues(alpha: sparkleAlpha.clamp(0.0, 1.0)),
                                ),
                              );
                            },
                          ),
                        // Single lush Red Rose centered
                        Text(
                          '🌹',
                          style: TextStyle(
                            fontSize: 92.sp,
                            height: 1.0,
                            shadows: [
                              Shadow(
                                color: const Color(0xFFFF2E63).withValues(alpha: 0.55),
                                blurRadius: 24,
                              ),
                              Shadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 12,
                                offset: const Offset(0, 6),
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
          ),
        );
      },
    );
  }
}

/// Crisp vector Red Rose icon drawn on Canvas (never drops out on Android Impeller).
class _RedRoseVectorIcon extends StatelessWidget {
  const _RedRoseVectorIcon({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RedRoseVectorPainter(),
      ),
    );
  }
}

class _RedRoseVectorPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Emerald green stem
    final stemPaint = Paint()
      ..color = const Color(0xFF16A34A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.085
      ..strokeCap = StrokeCap.round;
    final stemPath = Path()
      ..moveTo(w * 0.50, h * 0.55)
      ..quadraticBezierTo(w * 0.48, h * 0.76, w * 0.42, h * 0.94);
    canvas.drawPath(stemPath, stemPaint);

    // Right leaf
    final leafPaint = Paint()
      ..color = const Color(0xFF22C55E)
      ..style = PaintingStyle.fill;
    final rightLeaf = Path()
      ..moveTo(w * 0.49, h * 0.72)
      ..quadraticBezierTo(w * 0.76, h * 0.62, w * 0.78, h * 0.76)
      ..quadraticBezierTo(w * 0.63, h * 0.84, w * 0.49, h * 0.72)
      ..close();
    canvas.drawPath(rightLeaf, leafPaint);

    // Left leaf
    final leftLeaf = Path()
      ..moveTo(w * 0.47, h * 0.76)
      ..quadraticBezierTo(w * 0.24, h * 0.68, w * 0.22, h * 0.80)
      ..quadraticBezierTo(w * 0.35, h * 0.86, w * 0.47, h * 0.76)
      ..close();
    canvas.drawPath(leftLeaf, leafPaint);

    // Outer crimson rose petals
    final outerPetalPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFF3B6B), Color(0xFFBE123C)],
      ).createShader(Rect.fromLTWH(w * 0.16, h * 0.08, w * 0.68, h * 0.54));

    // Left outer petal
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.36, h * 0.35), width: w * 0.38, height: h * 0.42),
      outerPetalPaint,
    );
    // Right outer petal
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.64, h * 0.35), width: w * 0.38, height: h * 0.42),
      outerPetalPaint,
    );
    // Center cup petal
    final centerCupPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFF5C8A), Color(0xFFE11D48)],
      ).createShader(Rect.fromLTWH(w * 0.25, h * 0.10, w * 0.50, h * 0.48));
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.50, h * 0.33), width: w * 0.46, height: h * 0.44),
      centerCupPaint,
    );

    // Inner deep rose swirl highlight
    final swirlPaint = Paint()
      ..color = const Color(0xFFFFB3C6).withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.05
      ..strokeCap = StrokeCap.round;
    final swirl = Path()
      ..moveTo(w * 0.42, h * 0.26)
      ..quadraticBezierTo(w * 0.52, h * 0.18, w * 0.60, h * 0.28)
      ..quadraticBezierTo(w * 0.58, h * 0.38, w * 0.46, h * 0.36);
    canvas.drawPath(swirl, swirlPaint);

    // Small green calyx at base of bloom
    final calyxPaint = Paint()
      ..color = const Color(0xFF15803D)
      ..style = PaintingStyle.fill;
    final calyx = Path()
      ..moveTo(w * 0.36, h * 0.50)
      ..quadraticBezierTo(w * 0.50, h * 0.62, w * 0.64, h * 0.50)
      ..quadraticBezierTo(w * 0.50, h * 0.55, w * 0.36, h * 0.50)
      ..close();
    canvas.drawPath(calyx, calyxPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
