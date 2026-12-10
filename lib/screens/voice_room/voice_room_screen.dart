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
import 'package:share_plus/share_plus.dart';
import 'package:zego_express_engine/zego_express_engine.dart';
import 'edit_voice_room_screen.dart';
import '../user_profile_screen.dart';
import '../../config/api_config.dart';
import '../../models/remote_theme_config.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../providers/theme_provider.dart';
import '../../services/auth_service.dart';
import '../../services/voice_room_controller.dart';
import '../../services/zego_voice_service.dart';
import '../../widgets/custom_icons.dart';
import '../../widgets/gif_picker_modal.dart';
import '../../widgets/marquee_text.dart';
import '../../widgets/smooth_bottom_sheet.dart';
import '../../widgets/smooth_top_sheet.dart';
import '../../widgets/user_avatar_with_frame.dart';
import '../../widgets/voice_room_gift_sheet.dart';
import '../../widgets/voice_room_info_sheet.dart';
import '../../widgets/voice_room_music_sheet.dart';
import '../../widgets/voice_room_profile_card.dart';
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
  int _lastChatMessageCount = 0;
  String? _lastChatMessageId;
  final List<int> _activeRoseTokens = [];
  String _selectedRoomMode = 'Normal';
  String _selectedRoomTag = 'Singing';
  bool _giftSoundsEnabled = true;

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

    // Auto-scroll chat to bottom ONLY when a new message actually arrives (never yank while user scrolls up)
    final msgs = controller.messages;
    final latestId = msgs.isNotEmpty ? msgs.last.id : null;
    final hasNewMessage = msgs.isNotEmpty &&
        (msgs.length != _lastChatMessageCount || latestId != _lastChatMessageId);
    if (hasNewMessage) {
      final wasEmpty = _lastChatMessageCount == 0;
      _lastChatMessageCount = msgs.length;
      _lastChatMessageId = latestId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_chatScrollController.hasClients) return;
        final pos = _chatScrollController.position;
        final isNearBottom = (pos.maxScrollExtent - pos.pixels) <= 120.0;
        if (wasEmpty || isNearBottom) {
          _chatScrollController.animateTo(
            pos.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }

    // Play SVGA Gift animation whenever a new gift token is emitted (except custom-animated Red Rose)
    final activeGift = controller.activePlayingGift;
    if (activeGift != null) {
      if (_lastHandledGiftToken != controller.giftPlayToken) {
        _lastHandledGiftToken = controller.giftPlayToken;
        if (activeGift.id == 'gift_rose') {
          _activeRoseTokens.add(controller.giftPlayToken);
          if (_activeRoseTokens.length > 8) {
            _activeRoseTokens.removeAt(0);
          }
        } else if (activeGift.svgaUrl.isNotEmpty) {
          _playSvgaGift(activeGift.svgaUrl, _lastHandledGiftToken);
        }
      }
    }

    setState(() {});
  }

  Future<void> _playSvgaGift(String url, int expectedToken) async {
    try {
      final videoItem = url.startsWith('assets/')
          ? await SVGAParser.shared.decodeFromAssets(url)
          : await SVGAParser.shared.decodeFromURL(url);
      if (mounted && _lastHandledGiftToken == expectedToken) {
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

    final canModerate = !isMe && (isHost || isViewerAdmin);
    VoiceRoomProfileCard.show(
      context,
      user: targetUser,
      isRoomOwner: isTargetOwner,
      isRoomAdmin: isTargetAdmin,
      isMe: isMe,
      isMuted: isMe ? controller.isMuted : seat.isMuted,
      canModerate: canModerate,
      onFlirt: isMe ? null : () => controller.sendFlirt(targetUser),
      onSendGift: () => VoiceRoomGiftSheet.show(
        context,
        room: room,
        initialReceiver: targetUser,
      ),
      onToggleMute: isMe ? () => controller.toggleMute() : null,
      onLeaveSeat: isMe ? () => controller.leaveSeat() : null,
      onMoreOptions: canModerate ? () => _showManageSeatSheet(seat) : null,
      onModerateMute: canModerate
          ? () => controller.muteSeat(seat.seatIndex, !seat.isMuted)
          : null,
      onModerateLiftUp: canModerate
          ? () => controller.kickSeat(seat.seatIndex)
          : null,
      onModerateKick: canModerate
          ? () => controller.kickSeat(seat.seatIndex)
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

  Future<void> _toggleSpeaker() async {
    final controller = VoiceRoomController();
    await controller.toggleSpeakerMute();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(controller.isSpeakerMuted ? 'Room audio muted' : 'Room audio unmuted'),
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

  String _formatGuardPoints(int points) {
    if (points >= 1000000) {
      final v = points / 1000000.0;
      final s = v.toStringAsFixed(1);
      return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}M';
    }
    if (points >= 10000) {
      return '${(points / 1000).floor()}K';
    }
    if (points >= 1000) {
      final v = points / 1000.0;
      final s = v.toStringAsFixed(1);
      return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}K';
    }
    return '$points';
  }

  Widget _buildTopRightGuardAvatars(
    BuildContext context,
    VoiceRoom room,
    VoiceRoomController controller,
  ) {
    final topGuards = room.guards.take(3).toList();
    if (topGuards.isEmpty) {
      // No Daily guard yet -> show compact gray [-] mini rectangle matching online count pill
      // Generous invisible vertical/horizontal padding ensures instant first-tap response
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          _showRoomGuardsSheet(context, room, controller);
        },
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.w, 8.h, 4.w, 8.h),
          child: Container(
            height: 15.r,
            constraints: BoxConstraints(minWidth: 18.w),
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(3.5.r),
            ),
            alignment: Alignment.center,
            child: Text(
              '-',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 8.5.sp,
                fontWeight: FontWeight.w600,
                height: 1.0,
              ),
            ),
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        _showRoomGuardsSheet(context, room, controller);
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 8.h, 5.w, 8.h),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(topGuards.length, (index) {
            final guard = topGuards[index];
            final user = guard.user;
            final pillColors = index == 0
                ? const [Color(0xFFF59E0B), Color(0xFFEC4899)]
                : (index == 1
                    ? const [Color(0xFF64748B), Color(0xFF475569)]
                    : const [Color(0xFFB45309), Color(0xFF92400E)]);

            final avatarSize = 17.r;
            final initial = user.fullName.isNotEmpty
                ? user.fullName[0].toUpperCase()
                : (user.username.isNotEmpty ? user.username[0].toUpperCase() : '?');

            return Padding(
              padding: EdgeInsets.only(left: index == 0 ? 0 : 1.5.w),
              child: SizedBox(
                width: 18.r,
                height: 19.r,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.topCenter,
                  children: [
                    ClipOval(
                      child: user.avatarUrl.trim().isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: user.avatarUrl.trim(),
                              width: avatarSize,
                              height: avatarSize,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => Container(
                                width: avatarSize,
                                height: avatarSize,
                                color: const Color(0xFF1F2026),
                              ),
                              errorWidget: (_, __, ___) => Container(
                                width: avatarSize,
                                height: avatarSize,
                                color: const Color(0xFF2E303A),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 7.sp,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                          : Container(
                              width: avatarSize,
                              height: avatarSize,
                              color: const Color(0xFF2E303A),
                              alignment: Alignment.center,
                              child: Text(
                                initial,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 7.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                    ),
                    // Overlapping total guard pill at the bottom of the circle
                    Positioned(
                      bottom: -2.h,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 3.w,
                          vertical: 0.6.h,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: pillColors,
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                          borderRadius: BorderRadius.circular(5.r),
                          border: Border.all(
                            color: const Color(0xFF2A2B30),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          _formatGuardPoints(guard.guardPoints),
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: Colors.white,
                            fontSize: 5.2.sp,
                            fontWeight: FontWeight.w700,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildFallbackRoomLevelPill(int level) {
    return Container(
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
            '$level',
            style: TextStyle(
              color: Colors.white,
              fontSize: 6.5.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  void _showRoomInfoSheet(
    BuildContext context,
    VoiceRoom room,
    VoiceRoomController controller,
  ) {
    VoiceRoomInfoSheet.show(
      context,
      room: room,
      controller: controller,
      onOpenOptions: (liveRoom) => _showRoomOptions(context, liveRoom, controller),
      onOpenMembers: (liveRoom) =>
          _showAudienceListSheet(context, liveRoom, controller, initialTabIndex: 0),
      onOpenFans: (liveRoom) =>
          _showAudienceListSheet(context, liveRoom, controller, initialTabIndex: 2),
    );
  }

  void _showRoomLevelSheet(BuildContext context, VoiceRoom room) {
    showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomLevelSheet',
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (sheetCtx, _, __) => Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: Colors.transparent,
          child: _VoiceRoomLevelSheet(room: room),
        ),
      ),
    );
  }

  void _showRoomGuardsSheet(
    BuildContext context,
    VoiceRoom room,
    VoiceRoomController controller,
  ) {
    _showAudienceListSheet(context, room, controller, initialTabIndex: 1);
  }

  void _showAudienceListSheet(
    BuildContext context,
    VoiceRoom room,
    VoiceRoomController controller, {
    int initialTabIndex = 0,
  }) {
    SmoothBottomSheetRoute.show<void>(
      context,
      barrierColor: const Color(0x8A000000),
      builder: (sheetCtx) {
        return _VoiceRoomMembersSheet(
          parentContext: context,
          initialRoom: room,
          controller: controller,
          initialTabIndex: initialTabIndex,
          formatGuardPoints: _formatGuardPoints,
          onOpenManage: (liveRoom) {
            Navigator.of(sheetCtx).pop();
            _showRoomOptions(context, liveRoom, controller);
          },
        );
      },
    );
  }

  Widget _buildSeatCluster(VoiceSeat seatA, VoiceSeat seatB) {
    return SizedBox(
      width: 146.w,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 44.w,
            right: 44.w,
            height: 46.w,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  height: 30.h,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.15),
                        Colors.black.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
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

  Widget _buildTopSheetFunctionTile({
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

  void _showRoomOptions(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    final isHost = controller.isHost ||
        (controller.currentUser != null &&
            room.host.id.toString() == controller.currentUser!.id.toString());
    final roomCode = room.roomCode.isNotEmpty ? room.roomCode : room.id.toString();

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

    const tagPills = <String>['Ent', 'Link up', 'Singing', 'Music'];
    const accentBlue = Color(0xFF4F8EF7);

    KatsTopSheet.show(
      context,
      backgroundColor: const Color(0xFF121216),
      child: StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Room Mode label + compact horizontal scrollable tiles
              Text(
                'Room Mode',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 10.5.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 6.h),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: modeOptions.map((entry) {
                    final modeName = entry.$1;
                    final modeImageUrl = entry.$2;
                    final fallbackIcon = entry.$3;
                    final isSelected = _selectedRoomMode == modeName;
                    return Padding(
                      padding: EdgeInsets.only(right: 6.w),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedRoomMode = modeName);
                          setSheetState(() {});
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

              // 2. Compact pill tabs row: Ent, Link up, Singing, Music, +
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ...tagPills.map((tag) {
                      final isSelected = _selectedRoomTag == tag;
                      return Padding(
                        padding: EdgeInsets.only(right: 6.w),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedRoomTag = tag);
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
                      Share.share(
                        'Join "${room.title}" on KatsKlub Voice Room! Room ID: $roomCode',
                      );
                    },
                  ),
                  _buildTopSheetFunctionTile(
                    icon: _giftSoundsEnabled
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    label: 'Gift Sounds',
                    iconColor: _giftSoundsEnabled
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.45),
                    onTap: () {
                      setState(() => _giftSoundsEnabled = !_giftSoundsEnabled);
                      setSheetState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            _giftSoundsEnabled ? 'Gift sounds on' : 'Gift sounds muted',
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
                      _handleExit(context, room, controller);
                    },
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTopSheetFunctionTile(
                    icon: Icons.settings_rounded,
                    label: 'Settings',
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      if (isHost) {
                        EditVoiceRoomScreen.open(context, room, controller);
                      } else {
                        _showRoomToolsSheet(context, room, controller);
                      }
                    },
                  ),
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
                  const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;

    if (room == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF2A2B30),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final seats = room.seats;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        controller.minimize();
        Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF2A2B30),
        body: Stack(
          children: [
            // Unified solid #2A2B30 Voice Room Background
            const Positioned.fill(
              child: ColoredBox(color: Color(0xFF2A2B30)),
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
                                  // Room Level Badge Image (transparent PNG from R2, fallback to cyan pill)
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      _showRoomLevelSheet(context, room);
                                    },
                                    child: CachedNetworkImage(
                                      imageUrl: room.levelBadgeUrl,
                                      height: 17.h,
                                      fit: BoxFit.contain,
                                      fadeInDuration: Duration.zero,
                                      fadeOutDuration: Duration.zero,
                                      placeholder: (_, __) => _buildFallbackRoomLevelPill(room.level),
                                      errorWidget: (_, __, ___) => _buildFallbackRoomLevelPill(room.level),
                                    ),
                                  ),
                                  SizedBox(width: 4.w),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () {
                                            HapticFeedback.lightImpact();
                                            _showRoomInfoSheet(context, room, controller);
                                          },
                                          child: Text(
                                            room.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.sp,
                                              fontWeight: FontWeight.w700,
                                            ),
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

                      // Right Controls: [Top 3 Guard Avatars] [ 1 ] Participant, [...] Options
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // 0. Top 3 Room Guard mini circular avatars with overlapping total guard pill
                          _buildTopRightGuardAvatars(context, room, controller),

                          // 1. Audience / Participant Mini Rectangle [ 1 ] (expanded invisible hitbox)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              _showAudienceListSheet(context, room, controller);
                            },
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 8.h),
                              child: Container(
                                height: 15.r,
                                constraints: BoxConstraints(minWidth: 18.w),
                                padding: EdgeInsets.symmetric(horizontal: 5.w),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(3.5.r),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${room.participantCount}',
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 7.5.sp,
                                    fontWeight: FontWeight.w600,
                                    height: 1.0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 2.w),

                          // 3. More options [...] (larger dots + generous tap target)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              _showRoomOptions(context, room, controller);
                            },
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 6.h),
                              child: const Icon(
                                Icons.more_horiz_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                SizedBox(height: 4.h),

                // Isolated ValueListenableBuilder for 200ms sound-level updates (prevents rebuilding chat & overlays 5x/sec)
                ValueListenableBuilder<int>(
                  valueListenable: controller.soundLevelTick,
                  builder: (_, __, ___) {
                    final liveHostSeat = VoiceSeat(
                      seatIndex: 99,
                      user: room.host,
                      isMuted: controller.isHostMuted,
                      soundLevel: controller.hostSoundLevel,
                    );
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Host Stage Area (Center Top)
                        Center(
                          child: VoiceSeatWidget(
                            key: const ValueKey('voice_seat_host'),
                            seat: liveHostSeat,
                            isHost: true,
                            isAway: controller.isHostInRoom != true,
                            onTap: () {
                              // When the owner is out/away, tapping their seat opens their full profile directly
                              if (controller.isHostInRoom != true) {
                                final hostUsername = room.host.username.trim();
                                if (hostUsername.isNotEmpty) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => UserProfileScreen(username: hostUsername),
                                    ),
                                  );
                                }
                                return;
                              }
                              VoiceRoomProfileCard.show(
                                context,
                                user: room.host,
                                isRoomOwner: true,
                                isRoomAdmin: false,
                                isMe: controller.isHost,
                                isMuted: controller.isHostMuted,
                                onFlirt: controller.isHost
                                    ? null
                                    : () => controller.sendFlirt(room.host),
                                onSendGift: (controller.isHostInRoom != true)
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
                      ],
                    );
                  },
                ),

                SizedBox(height: 6.h),

                // Live Floating Chat Stream (Directly under seats 5, 6, 7, 8)
                Expanded(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ShaderMask(
                        shaderCallback: (Rect bounds) {
                          return const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                            ],
                            stops: [0.0, 0.08, 1.0],
                          ).createShader(bounds);
                        },
                        blendMode: BlendMode.dstIn,
                        child: RepaintBoundary(
                          child: Container(
                            margin: EdgeInsets.symmetric(horizontal: 14.w),
                            child: ListView.builder(
                              controller: _chatScrollController,
                              padding: EdgeInsets.only(top: 24.h, bottom: 4.h),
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

                          Color accentColor = const Color(0xFFFFD166);
                          String badgePrefix = 'System: ';
                          String contentText = msg.message;

                          if (isFlirt) {
                            accentColor = const Color(0xFFFF4D8D);
                            badgePrefix = '';
                            contentText = msg.message;
                          } else if (isMusic) {
                            accentColor = const Color(0xFFFFD166);
                            badgePrefix = '';
                            contentText = msg.message;
                          } else if (isNotice) {
                            accentColor = const Color(0xFFFFD166);
                            badgePrefix = 'Notice: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^Notice:\s*'), '');
                          } else if (isRegulations) {
                            accentColor = const Color(0xFFFFD166);
                            badgePrefix = 'System: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^System:\s*'), '');
                          } else if (isHq) {
                            accentColor = const Color(0xFFFFD166);
                            badgePrefix = 'System: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^System:\s*'), '');
                          } else {
                            contentText = msg.message.replaceFirst(RegExp(r'^System:\s*'), '');
                          }

                          return Container(
                            margin: EdgeInsets.symmetric(vertical: 2.5.h),
                            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
                            decoration: BoxDecoration(
                              color: const Color(0xFF212227),
                              borderRadius: BorderRadius.circular(10),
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
                                            color: Colors.white.withValues(alpha: 0.95),
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w400,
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
                                            color: Colors.white.withValues(alpha: 0.95),
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w400,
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
                                                fontWeight: FontWeight.w400,
                                                fontFamily: 'SF Pro Rounded',
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : RichText(
                                    text: TextSpan(
                                      children: [
                                        WidgetSpan(
                                          alignment: PlaceholderAlignment.middle,
                                          child: Padding(
                                            padding: EdgeInsets.only(right: 4.w),
                                            child: Icon(
                                              isNotice
                                                  ? Icons.volume_up_rounded
                                                  : Icons.notifications_rounded,
                                              color: const Color(0xFFFFD166),
                                              size: 13.r,
                                            ),
                                          ),
                                        ),
                                        TextSpan(
                                          text: badgePrefix,
                                          style: TextStyle(
                                            color: const Color(0xFFFFD166),
                                            fontSize: 11.5.sp,
                                            fontWeight: FontWeight.w400,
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
                                        color: Colors.white.withValues(alpha: 0.92),
                                        fontSize: 11.5.sp,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                  if (room.host.id.toString() == msg.sender.id.toString()) ...[
                                    SizedBox(width: 4.w),
                                    Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 5.5.w,
                                        vertical: 1.5.h,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEAB308),
                                        borderRadius: BorderRadius.circular(999.r),
                                      ),
                                      child: Text(
                                        'Owner',
                                        style: TextStyle(
                                          fontFamily: 'SF Pro Rounded',
                                          color: Colors.white,
                                          fontSize: 8.5.sp,
                                          fontWeight: FontWeight.w400,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  ] else if (room.admins.any(
                                      (a) => a.id.toString() == msg.sender.id.toString())) ...[
                                    SizedBox(width: 4.w),
                                    Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 5.5.w,
                                        vertical: 1.5.h,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF38BDF8),
                                        borderRadius: BorderRadius.circular(999.r),
                                      ),
                                      child: Text(
                                        'Admin',
                                        style: TextStyle(
                                          fontFamily: 'SF Pro Rounded',
                                          color: Colors.white,
                                          fontSize: 8.5.sp,
                                          fontWeight: FontWeight.w400,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  ],
                                  SizedBox(width: 4.w),
                                  Image.asset(
                                    msg.sender.charmBadgeAsset,
                                    height: 11.5.h,
                                    cacheHeight: 36,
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
                                      color: const Color(0xFF212227),
                                      borderRadius: BorderRadius.circular(12.r),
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
                                                  text: msg.giftReceiver?.fullName ?? '',
                                                ),
                                                const TextSpan(text: ' '),
                                                TextSpan(
                                                  text: '${msg.gift?.name ?? 'Gift'} x${msg.giftQuantity}',
                                                ),
                                                if (msg.giftComboCount > 1)
                                                  TextSpan(
                                                    text: ' (${msg.giftComboCount} combo)',
                                                  ),
                                                TextSpan(
                                                  text: ', ${msg.gift?.chatCaption ?? ''}',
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
                                                fontWeight: FontWeight.w400,
                                                height: 1.25,
                                              ),
                                              children: [
                                                TextSpan(
                                                  text: 'Receiver received ',
                                                  style: TextStyle(
                                                    color: Colors.white.withValues(alpha: 0.90),
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                                ),
                                                TextSpan(
                                                  text: 'Charm +${msg.charmGained}',
                                                  style: const TextStyle(
                                                    color: Color(0xFFFFD166),
                                                    fontWeight: FontWeight.w400,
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
                                Padding(
                                  padding: EdgeInsets.only(left: 18.w),
                                  child: Container(
                                    padding: isMedia
                                        ? EdgeInsets.all(3.r)
                                        : EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF212227),
                                      borderRadius: BorderRadius.circular(12.r),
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
                                ),
                            ],
                          ),
                        );
                      },
                    ),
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

                // Sleek Bottom Action Bar (#212227 circles & input pill matching chat bubbles)
                Container(
                  padding: EdgeInsets.only(
                    left: 8.w,
                    right: 8.w,
                    top: 5.h,
                    bottom: 6.h,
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
                          width: 30.r,
                          height: 30.r,
                          decoration: const BoxDecoration(
                            color: Color(0xFF212227),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            controller.isSpeakerMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            color: controller.isSpeakerMuted ? Colors.white.withValues(alpha: 0.45) : Colors.white,
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 5.w),

                      // 2. Microphone Pill Button (Pure white when ON; crossed-out dim white when OFF)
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
                          width: 30.r,
                          height: 30.r,
                          decoration: const BoxDecoration(
                            color: Color(0xFF212227),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: (!controller.isOnMic || controller.isMuted)
                              ? CustomIcons.micOffParty(
                                  color: Colors.white.withValues(alpha: 0.45),
                                  size: 17.r,
                                )
                              : CustomIcons.micParty(
                                  color: Colors.white,
                                  size: 17.r,
                                ),
                        ),
                      ),
                      SizedBox(width: 5.w),

                      // 3. Type message... Pill Input (Takes flex)
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _showChatInputSheet();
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
                      SizedBox(width: 5.w),

                      // 4. Emoji Reaction Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showQuickEmojiSheet();
                        },
                        child: Container(
                          width: 30.r,
                          height: 30.r,
                          decoration: const BoxDecoration(
                            color: Color(0xFF212227),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.sentiment_satisfied_alt_rounded,
                            color: Colors.white,
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 5.w),

                      // 5. Gift Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          VoiceRoomGiftSheet.show(context, room: room);
                        },
                        child: Container(
                          width: 30.r,
                          height: 30.r,
                          decoration: const BoxDecoration(
                            color: Color(0xFF212227),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: CustomIcons.giftBox(
                            color: const Color(0xFFFF7A45),
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 5.w),

                      // 6. Voice Effects Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showVoiceEffectsSheet();
                        },
                        child: Container(
                          width: 30.r,
                          height: 30.r,
                          decoration: const BoxDecoration(
                            color: Color(0xFF212227),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: CustomIcons.sparkles(
                            color: const Color(0xFFA78BFA),
                            size: 17.r,
                          ),
                        ),
                      ),
                      SizedBox(width: 5.w),

                      // 7. Grid / Tools Pill Button
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _showRoomToolsSheet(context, room, controller);
                        },
                        child: Container(
                          width: 30.r,
                          height: 30.r,
                          decoration: const BoxDecoration(
                            color: Color(0xFF212227),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.grid_view_rounded,
                            color: controller.isMusicEnabled ? const Color(0xFFFF7A45) : Colors.white,
                            size: 17.r,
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

          // Stacked non-interrupting Red Rose animations (key MUST be on Positioned.fill so removing finished roses never restarts active ones)
          for (final roseToken in _activeRoseTokens)
            Positioned.fill(
              key: ValueKey('rose_gift_$roseToken'),
              child: IgnorePointer(
                child: _RedRoseGiftOverlay(
                  onCompleted: () {
                    if (mounted) {
                      setState(() {
                        _activeRoseTokens.remove(roseToken);
                      });
                    }
                  },
                ),
              ),
            ),

          // Full Screen SVGA Gift Player Animation Overlay (all other gifts)
          if (controller.activePlayingGift != null &&
              controller.activePlayingGift?.id != 'gift_rose' &&
              _svgaController != null)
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
                child: gift.id == 'gift_rose'
                    ? CachedNetworkImage(
                        imageUrl: _kRedRose3dUrl,
                        width: 32.r,
                        height: 32.r,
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
                        if (widget.gift.id == 'gift_rose')
                          CachedNetworkImage(
                            imageUrl: _kRedRose3dUrl,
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

/// Romantic single Red Rose gift animation:
/// Rises smoothly with fade-in to center -> immediately drops with fade-out (never interrupted by combos).
class _RedRoseGiftOverlay extends StatefulWidget {
  const _RedRoseGiftOverlay({this.onCompleted});
  final VoidCallback? onCompleted;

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
                        // Single lush 3D glossy Red Rose centered
                        CachedNetworkImage(
                          imageUrl: _kRedRose3dUrl,
                          width: 124.w,
                          height: 124.w,
                          fit: BoxFit.contain,
                          errorWidget: (_, __, ___) => Text(
                            '🌹',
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

const String _kRedRose3dUrl =
    'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/red-rose-3d.png';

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

class _OnlineMemberEntry {
  const _OnlineMemberEntry({
    required this.user,
    required this.isHost,
    required this.isAdmin,
    this.seatIndex,
    this.isOnMic = false,
    this.isMuted = false,
  });

  final VoiceRoomUser user;
  final bool isHost;
  final bool isAdmin;
  final int? seatIndex;
  final bool isOnMic;
  final bool isMuted;
}

/// WePlay-style black online members bottom sheet (compact Gift-sheet typography).
class _VoiceRoomMembersSheet extends StatefulWidget {
  const _VoiceRoomMembersSheet({
    required this.parentContext,
    required this.initialRoom,
    required this.controller,
    required this.formatGuardPoints,
    required this.onOpenManage,
    this.initialTabIndex = 0,
  });

  final BuildContext parentContext;
  final VoiceRoom initialRoom;
  final VoiceRoomController controller;
  final String Function(int points) formatGuardPoints;
  final void Function(VoiceRoom liveRoom) onOpenManage;
  final int initialTabIndex;

  @override
  State<_VoiceRoomMembersSheet> createState() => _VoiceRoomMembersSheetState();
}

class _VoiceRoomMembersSheetState extends State<_VoiceRoomMembersSheet> {
  static const Color _sheetBg = Color(0xFF121212);
  static const Color _cardBg = Color(0xFF1E1E20);
  static const Color _secondaryText = Color(0xFF8E8E93);
  static const Color _dividerColor = Color(0xFF2C2C2E);

  final TextEditingController _searchController = TextEditingController();
  late int _selectedTabIndex; // 0: Online, 1: Guard, 2: Fans
  int _selectedFilterIndex = 0; // 0: All members, 1: VIP, 2: My Friends
  int _selectedGuardPeriodIndex = 0; // 0: Daily, 1: Weekly, 2: Total
  String _searchQuery = '';

  List<VoiceRoomGuard>? _periodGuards;
  bool _isLoadingGuards = false;
  List<VoiceRoomUser>? _fans;
  bool _isLoadingFans = false;

  @override
  void initState() {
    super.initState();
    _selectedTabIndex = widget.initialTabIndex.clamp(0, 2);
    _loadFans();
  }

  Future<void> _loadGuardsForPeriod(int periodIndex) async {
    final roomId = (widget.controller.currentRoom ?? widget.initialRoom).id;
    // Period 0 (Daily) is synced live via liveRoom.guards
    if (periodIndex == 0) {
      if (mounted) {
        setState(() {
          _periodGuards = null;
          _isLoadingGuards = false;
        });
      }
      return;
    }
    final period = periodIndex == 1 ? 'weekly' : 'total';
    if (mounted) {
      setState(() => _isLoadingGuards = true);
    }
    final fetched = await widget.controller.fetchRoomGuards(roomId, period: period);
    if (mounted && _selectedGuardPeriodIndex == periodIndex) {
      setState(() {
        _periodGuards = fetched;
        _isLoadingGuards = false;
      });
    }
  }

  Future<void> _loadFans() async {
    if (_isLoadingFans) return;
    final roomId = (widget.controller.currentRoom ?? widget.initialRoom).id;
    if (mounted) {
      setState(() => _isLoadingFans = true);
    }
    final fetched = await widget.controller.fetchRoomFans(roomId);
    if (mounted) {
      setState(() {
        _fans = fetched;
        _isLoadingFans = false;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_OnlineMemberEntry> _buildOnlineMembers(VoiceRoom room) {
    final entries = <_OnlineMemberEntry>[];
    final seenIds = <String>{};
    final myId = widget.controller.currentUser?.id?.toString();

    bool isAdmin(VoiceRoomUser u) =>
        room.admins.any((a) => a.id.toString() == u.id.toString());

    // 1. Host always first
    final hostId = room.host.id.toString();
    seenIds.add(hostId);
    entries.add(
      _OnlineMemberEntry(
        user: room.host,
        isHost: true,
        isAdmin: false,
        isOnMic: true,
        isMuted: widget.controller.isHostMuted,
      ),
    );

    // 2. Seated speakers
    final sortedSeats = List<VoiceSeat>.from(room.seats)
      ..sort((a, b) => a.seatIndex.compareTo(b.seatIndex));
    for (final seat in sortedSeats) {
      final u = seat.user;
      if (u == null) continue;
      final uid = u.id.toString();
      if (seenIds.contains(uid)) continue;
      seenIds.add(uid);
      final isMe = myId != null && uid == myId;
      entries.add(
        _OnlineMemberEntry(
          user: u,
          isHost: false,
          isAdmin: isAdmin(u),
          seatIndex: seat.seatIndex,
          isOnMic: true,
          isMuted: isMe ? widget.controller.isMuted : seat.isMuted,
        ),
      );
    }

    // 3. Remaining online audience members from socket sync/audience_updated
    for (final u in widget.controller.audienceMembers) {
      final uid = u.id.toString();
      if (seenIds.contains(uid)) continue;
      seenIds.add(uid);
      entries.add(
        _OnlineMemberEntry(
          user: u,
          isHost: false,
          isAdmin: isAdmin(u),
          isOnMic: false,
          isMuted: false,
        ),
      );
    }

    return entries;
  }

  void _openUserProfile(BuildContext sheetCtx, VoiceRoomUser user) {
    final username = user.username.trim();
    if (username.isEmpty) return;
    // Push directly to full profile WITHOUT popping the bottom sheet so pressing
    // Back returns directly to this open bottom sheet on the same tab.
    Navigator.of(sheetCtx).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfileScreen(username: username),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final remoteTheme =
        ThemeProvider.instance?.remoteTheme ?? RemoteThemeConfig.defaultTheme;
    final accentColor = remoteTheme.navSelectedColor;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final screenHeight = MediaQuery.of(context).size.height;

    final availableHeight = screenHeight - bottomInset - 72.0;
    final sheetHeight = (screenHeight * 0.55).clamp(240.0, availableHeight > 240.0 ? availableHeight : 240.0);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: AnimatedBuilder(
        animation: widget.controller,
        builder: (sheetCtx, _) {
          final liveRoom = widget.controller.currentRoom ?? widget.initialRoom;
          final allMembers = _buildOnlineMembers(liveRoom);

          return Container(
            width: double.infinity,
            height: sheetHeight,
            padding: EdgeInsets.only(
              left: 16.w,
              right: 16.w,
              top: 6.h,
              bottom: 10.h + bottomSafe,
            ),
            decoration: BoxDecoration(
              color: _sheetBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.08),
                  width: 0.7,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Drag-to-dismiss ONLY on top handle + header so ListView scroll has zero gesture-arena fight
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) > 250) {
                      Navigator.of(sheetCtx).pop();
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Centered drag handle
                      Center(
                        child: Container(
                          width: 32.w,
                          height: 3.h,
                          margin: EdgeInsets.only(bottom: 8.h),
                          decoration: BoxDecoration(
                            color: const Color(0xFF38383A),
                            borderRadius: BorderRadius.circular(999.r),
                          ),
                        ),
                      ),

                      // Header Tab Row: Online N | Guard | Fans  + Manage icon
                      SizedBox(
                        height: 30.h,
                        child: Row(
                          children: [
                            _buildTabItem(
                              label: 'Online',
                              count: liveRoom.participantCount,
                              index: 0,
                              accentColor: accentColor,
                            ),
                            SizedBox(width: 22.w),
                            _buildTabItem(
                              label: 'Guard',
                              index: 1,
                              accentColor: accentColor,
                            ),
                            SizedBox(width: 22.w),
                            _buildTabItem(
                              label: 'Fans',
                              count: _fans != null
                                  ? _fans!.length
                                  : (liveRoom.fansCount > 0 ? liveRoom.fansCount : null),
                              index: 2,
                              accentColor: accentColor,
                            ),
                            const Spacer(),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                widget.onOpenManage(liveRoom);
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
                                child: Icon(
                                  Icons.manage_accounts_rounded,
                                  color: _secondaryText,
                                  size: 16.r,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const Divider(
                  height: 1,
                  thickness: 0.5,
                  color: _dividerColor,
                ),

                SizedBox(height: 8.h),

                Expanded(
                  child: _selectedTabIndex == 0
                      ? _buildOnlineTab(sheetCtx, liveRoom, allMembers, accentColor)
                      : (_selectedTabIndex == 1
                          ? _buildGuardTab(sheetCtx, liveRoom, accentColor)
                          : _buildFansTab(sheetCtx, liveRoom)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTabItem({
    required String label,
    int? count,
    required int index,
    required Color accentColor,
  }) {
    final isActive = _selectedTabIndex == index;
    final textColor = isActive ? Colors.white : _secondaryText;
    final weight = isActive ? FontWeight.w600 : FontWeight.w400;
    Widget buildRichText(Color color, FontWeight fontWeight) => Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: label,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: color,
                  fontSize: 14.sp,
                  fontWeight: fontWeight,
                ),
              ),
              if (count != null)
                TextSpan(
                  text: ' $count',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: color,
                    fontSize: 13.sp,
                    fontWeight: fontWeight,
                  ),
                ),
            ],
          ),
        );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_selectedTabIndex != index) {
          setState(() => _selectedTabIndex = index);
        }
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Reserve bold width invisibly so switching tabs causes 0px horizontal shifting
          Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: 0,
                child: buildRichText(Colors.transparent, FontWeight.w600),
              ),
              buildRichText(textColor, weight),
            ],
          ),
          SizedBox(height: 3.h),
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: isActive ? 16.w : 0,
            height: 1.8.h,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(2.r),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOnlineTab(
    BuildContext sheetCtx,
    VoiceRoom liveRoom,
    List<_OnlineMemberEntry> allMembers,
    Color accentColor,
  ) {
    final query = _searchQuery.trim().toLowerCase();
    final searched = query.isEmpty
        ? allMembers
        : allMembers.where((entry) {
            final full = entry.user.fullName.toLowerCase();
            final uname = entry.user.username.toLowerCase();
            return full.contains(query) || uname.contains(query);
          }).toList();

    final List<_OnlineMemberEntry> visibleMembers;
    String emptyMessage;
    if (_selectedFilterIndex == 1) {
      // No client-side VIP flag exists on VoiceRoomUser yet
      visibleMembers = const [];
      emptyMessage = 'No VIP members here yet';
    } else if (_selectedFilterIndex == 2) {
      // No client-side friends list exists in VoiceRoomController yet
      visibleMembers = const [];
      emptyMessage = 'No friends in this room yet';
    } else {
      visibleMembers = searched;
      emptyMessage = query.isNotEmpty
          ? 'No members match "$query"'
          : 'No online members yet';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search Bar
        Container(
          height: 30.h,
          padding: EdgeInsets.symmetric(horizontal: 10.w),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(10.r),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                color: _secondaryText,
                size: 14.r,
              ),
              SizedBox(width: 6.w),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w400,
                  ),
                  cursorColor: accentColor,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: 'Search room members',
                    hintStyle: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: _secondaryText,
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ),
              if (_searchQuery.isNotEmpty)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                  child: Icon(
                    Icons.close_rounded,
                    color: _secondaryText,
                    size: 13.r,
                  ),
                ),
            ],
          ),
        ),

        SizedBox(height: 7.h),

        // Filter Pills: All members | VIP | My Friends
        Row(
          children: [
            _buildFilterPill('All members', 0, accentColor),
            SizedBox(width: 6.w),
            _buildFilterPill('VIP', 1, accentColor),
            SizedBox(width: 6.w),
            _buildFilterPill('My Friends', 2, accentColor),
          ],
        ),

        SizedBox(height: 8.h),

        // Members List
        Expanded(
          child: visibleMembers.isEmpty
              ? Center(
                  child: Text(
                    emptyMessage,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: _secondaryText,
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.zero,
                  itemExtent: 52.h,
                  cacheExtent: 260.h,
                  physics: const ClampingScrollPhysics(),
                  itemCount: visibleMembers.length,
                  itemBuilder: (_, index) {
                final entry = visibleMembers[index];
                final u = entry.user;
                final showCharmBadge =
                    u.charmPoints > 0 || (u.explicitCharmLevel != null && u.explicitCharmLevel! > 0);

                return RepaintBoundary(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _openUserProfile(sheetCtx, u),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 6.h),
                      child: Row(
                        children: [
                          _buildFastAvatar(u),
                          SizedBox(width: 10.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      u.fullName.isNotEmpty ? u.fullName : u.username,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'SF Pro Rounded',
                                        color: Colors.white,
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  _buildGenderBadge(u.gender),
                                  if (entry.isOnMic) ...[
                                    SizedBox(width: 5.w),
                                    Icon(
                                      entry.isMuted
                                          ? Icons.mic_off_rounded
                                          : Icons.mic_rounded,
                                      color: entry.isMuted
                                          ? const Color(0xFFED4956)
                                          : const Color(0xFF22C55E),
                                      size: 12.r,
                                    ),
                                  ],
                                ],
                              ),
                              SizedBox(height: 3.h),
                              Wrap(
                                spacing: 4.w,
                                runSpacing: 2.h,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (entry.isHost)
                                    _buildRoleBadge(
                                      'HOST',
                                      const Color(0xFFFFB800),
                                    ),
                                  if (entry.isAdmin && !entry.isHost)
                                    _buildRoleBadge(
                                      'ADMIN',
                                      const Color(0xFF38BDF8),
                                    ),
                                  if (entry.seatIndex != null)
                                    Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 5.w,
                                        vertical: 1.2.h,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.08),
                                        borderRadius: BorderRadius.circular(4.r),
                                      ),
                                      child: Text(
                                        'Mic ${entry.seatIndex! + 1}',
                                        style: TextStyle(
                                          fontFamily: 'SF Pro Rounded',
                                          color: _secondaryText,
                                          fontSize: 8.5.sp,
                                          fontWeight: FontWeight.w500,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  if (showCharmBadge)
                                    Image.asset(
                                      u.charmBadgeAsset,
                                      height: 12.h,
                                      cacheHeight: 36,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                    ),
                                  if (!entry.isHost &&
                                      !entry.isAdmin &&
                                      entry.seatIndex == null &&
                                      !showCharmBadge)
                                    Text(
                                      '@${u.username}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'SF Pro Rounded',
                                        color: _secondaryText,
                                        fontSize: 9.5.sp,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildFastAvatar(VoiceRoomUser u) {
    final initial = u.fullName.isNotEmpty
        ? u.fullName[0].toUpperCase()
        : (u.username.isNotEmpty ? u.username[0].toUpperCase() : '?');
    return UserAvatarWithFrame(
      avatarUrl: u.avatarUrl,
      avatarFrame: u.avatarFrame,
      radius: 18.r,
      preserveLayoutFootprint: true,
      initials: initial,
    );
  }

  Widget _buildFilterPill(String label, int index, Color accentColor) {
    final isActive = _selectedFilterIndex == index;
    return _HoverableFilterPill(
      label: label,
      isActive: isActive,
      accentColor: accentColor,
      inactiveBg: _cardBg,
      inactiveText: _secondaryText,
      onTap: () {
        if (_selectedFilterIndex != index) {
          setState(() => _selectedFilterIndex = index);
        }
      },
    );
  }

  Widget _buildGenderBadge(String? gender) {
    final g = (gender ?? '').trim().toLowerCase();
    final isMale = g == 'male' || g == 'm' || g == 'boy' || g == 'lalaki';
    final isFemale = g == 'female' || g == 'f' || g == 'girl' || g == 'babae';
    if (!isMale && !isFemale) return const SizedBox.shrink();

    final color = isMale ? const Color(0xFF60A5FA) : const Color(0xFFF472B6);
    return Container(
      margin: EdgeInsets.only(left: 4.w),
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6.r),
      ),
      child: Icon(
        isMale ? Icons.male_rounded : Icons.female_rounded,
        color: color,
        size: 10.5.r,
      ),
    );
  }

  Widget _buildRoleBadge(String label, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'SF Pro Rounded',
          color: color,
          fontSize: 7.5.sp,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
    );
  }

  static const String _kCrownGoldUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/icons/crown-gold-flat.webp';
  static const String _kCrownSilverUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/icons/crown-silver-flat.webp';
  static const String _kCrownBronzeUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/icons/crown-bronze-flat.webp';

  Widget _buildGuardRankBadge(int? rank) {
    if (rank != null && rank >= 1 && rank <= 3) {
      final url = rank == 1
          ? _kCrownGoldUrl
          : (rank == 2 ? _kCrownSilverUrl : _kCrownBronzeUrl);
      final fallbackColor = rank == 1
          ? const Color(0xFFFFD166)
          : (rank == 2 ? const Color(0xFFCBD5E1) : const Color(0xFFF59E0B));
      return SizedBox(
        width: 20.w,
        child: Center(
          child: CachedNetworkImage(
            imageUrl: url,
            width: 18.r,
            height: 18.r,
            memCacheWidth: 54,
            memCacheHeight: 54,
            fadeInDuration: Duration.zero,
            fadeOutDuration: Duration.zero,
            fit: BoxFit.contain,
            errorWidget: (_, __, ___) => Text(
              '$rank',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: fallbackColor,
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 20.w,
      child: Text(
        rank != null ? '$rank' : '-',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'SF Pro Rounded',
          color: _secondaryText,
          fontSize: 10.5.sp,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildGuardTab(
    BuildContext sheetCtx,
    VoiceRoom liveRoom,
    Color accentColor,
  ) {
    final guards = _selectedGuardPeriodIndex == 0
        ? liveRoom.guards
        : (_periodGuards ?? const <VoiceRoomGuard>[]);
    final authMe = widget.controller.currentUser;
    final myIdStr = authMe?.id?.toString();
    final myGuardIdx = myIdStr == null
        ? -1
        : guards.indexWhere((g) => g.user.id.toString() == myIdStr);
    final myRank = myGuardIdx >= 0 ? myGuardIdx + 1 : null;
    final myGuardPoints = myGuardIdx >= 0 ? guards[myGuardIdx].guardPoints : 0;
    final myRoomUser = authMe == null
        ? null
        : (myGuardIdx >= 0
            ? guards[myGuardIdx].user
            : VoiceRoomUser(
                id: int.tryParse(authMe.id ?? '') ?? 0,
                username: authMe.username ?? '',
                fullName: authMe.fullName ?? authMe.username ?? 'You',
                avatarUrl: authMe.avatarUrl ?? '',
                avatarFrame: authMe.avatarFrame,
                charmPoints: authMe.charmPoints,
                explicitCharmLevel: authMe.charmLevel,
                gender: authMe.gender,
              ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Guard Period Pills: Daily | Weekly | Total
        Row(
          children: [
            _HoverableFilterPill(
              label: 'Daily',
              isActive: _selectedGuardPeriodIndex == 0,
              accentColor: accentColor,
              inactiveBg: _cardBg,
              inactiveText: _secondaryText,
              onTap: () {
                if (_selectedGuardPeriodIndex != 0) {
                  setState(() => _selectedGuardPeriodIndex = 0);
                  _loadGuardsForPeriod(0);
                }
              },
            ),
            SizedBox(width: 6.w),
            _HoverableFilterPill(
              label: 'Weekly',
              isActive: _selectedGuardPeriodIndex == 1,
              accentColor: accentColor,
              inactiveBg: _cardBg,
              inactiveText: _secondaryText,
              onTap: () {
                if (_selectedGuardPeriodIndex != 1) {
                  setState(() => _selectedGuardPeriodIndex = 1);
                  _loadGuardsForPeriod(1);
                }
              },
            ),
            SizedBox(width: 6.w),
            _HoverableFilterPill(
              label: 'Total',
              isActive: _selectedGuardPeriodIndex == 2,
              accentColor: accentColor,
              inactiveBg: _cardBg,
              inactiveText: _secondaryText,
              onTap: () {
                if (_selectedGuardPeriodIndex != 2) {
                  setState(() => _selectedGuardPeriodIndex = 2);
                  _loadGuardsForPeriod(2);
                }
              },
            ),
          ],
        ),
        SizedBox(height: 8.h),
        Expanded(
          child: _isLoadingGuards
              ? Center(
                  child: SizedBox(
                    width: 18.r,
                    height: 18.r,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accentColor,
                    ),
                  ),
                )
              : (guards.isEmpty
                  ? Center(
                      child: Text(
                        'No Room Guards yet. Send a gift to be #1!',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _secondaryText,
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemExtent: 52.h,
                      cacheExtent: 260.h,
                      physics: const ClampingScrollPhysics(),
                      itemCount: guards.length,
                      itemBuilder: (_, index) {
                        final guard = guards[index];
                        final u = guard.user;
                        final rank = index + 1;
                        final rankColor = rank == 1
                            ? const Color(0xFFFFD166)
                            : (rank == 2
                                ? const Color(0xFFCBD5E1)
                                : (rank == 3 ? const Color(0xFFF59E0B) : _secondaryText));

                        return RepaintBoundary(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openUserProfile(sheetCtx, u),
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 6.h),
                              child: Row(
                                children: [
                                  _buildGuardRankBadge(rank),
                                  SizedBox(width: 6.w),
                                  _buildFastAvatar(u),
                                  SizedBox(width: 10.w),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              u.fullName.isNotEmpty ? u.fullName : u.username,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: 'SF Pro Rounded',
                                                color: Colors.white,
                                                fontSize: 12.sp,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          _buildGenderBadge(u.gender),
                                        ],
                                      ),
                                      SizedBox(height: 3.h),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Image.asset(
                                            u.charmBadgeAsset,
                                            height: 12.h,
                                            cacheHeight: 36,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(width: 8.w),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      widget.formatGuardPoints(guard.guardPoints),
                                      style: TextStyle(
                                        fontFamily: 'SF Pro Rounded',
                                        color: rank <= 3 ? rankColor : Colors.white,
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w700,
                                        height: 1.1,
                                      ),
                                    ),
                                    SizedBox(height: 1.5.h),
                                    Text(
                                      'Guard',
                                      style: TextStyle(
                                        fontFamily: 'SF Pro Rounded',
                                        color: _secondaryText,
                                        fontSize: 8.5.sp,
                                        fontWeight: FontWeight.w400,
                                        height: 1.0,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                      },
                    )),
        ),
        if (myRoomUser != null) ...[
          SizedBox(height: 8.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1E),
              borderRadius: BorderRadius.circular(12.r),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.06),
                width: 0.7,
              ),
            ),
            child: Row(
              children: [
                _buildGuardRankBadge(myRank),
                SizedBox(width: 6.w),
                _buildFastAvatar(myRoomUser),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              myRoomUser.fullName.isNotEmpty
                                  ? myRoomUser.fullName
                                  : myRoomUser.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          _buildGenderBadge(myRoomUser.gender),
                        ],
                      ),
                      SizedBox(height: 3.h),
                      Image.asset(
                        myRoomUser.charmBadgeAsset,
                        height: 12.h,
                        cacheHeight: 36,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.formatGuardPoints(myGuardPoints),
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: myGuardPoints > 0 ? const Color(0xFFFFD166) : Colors.white,
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                    SizedBox(height: 1.5.h),
                    Text(
                      'Guard',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _secondaryText,
                        fontSize: 8.5.sp,
                        fontWeight: FontWeight.w400,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFansTab(BuildContext sheetCtx, VoiceRoom liveRoom) {
    if (_isLoadingFans && _fans == null) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Color(0xFFFF7A45),
          ),
        ),
      );
    }

    final fans = _fans ?? const <VoiceRoomUser>[];
    if (fans.isEmpty) {
      return Center(
        child: Text(
          'No followers yet',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: _secondaryText,
            fontSize: 10.sp,
            fontWeight: FontWeight.w400,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemExtent: 52.h,
      cacheExtent: 300.h,
      physics: const ClampingScrollPhysics(),
      itemCount: fans.length,
      itemBuilder: (_, index) {
        final u = fans[index];
        final showCharmBadge =
            u.charmPoints > 0 || (u.explicitCharmLevel != null && u.explicitCharmLevel! > 0);
        return RepaintBoundary(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openUserProfile(sheetCtx, u),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 6.h),
              child: Row(
                children: [
                  _buildFastAvatar(u),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                u.fullName.isNotEmpty ? u.fullName : u.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: Colors.white,
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            _buildGenderBadge(u.gender),
                          ],
                        ),
                        SizedBox(height: 2.5.h),
                        Row(
                          children: [
                            if (showCharmBadge) ...[
                              Image.asset(
                                u.charmBadgeAsset,
                                height: 12.h,
                                cacheHeight: 36,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                              ),
                              SizedBox(width: 4.w),
                            ],
                            Flexible(
                              child: Text(
                                '@${u.username}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: _secondaryText,
                                  fontSize: 9.5.sp,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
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
}

class _HoverableFilterPill extends StatefulWidget {
  const _HoverableFilterPill({
    required this.label,
    required this.isActive,
    required this.accentColor,
    required this.inactiveBg,
    required this.inactiveText,
    required this.onTap,
  });

  final String label;
  final bool isActive;
  final Color accentColor;
  final Color inactiveBg;
  final Color inactiveText;
  final VoidCallback onTap;

  @override
  State<_HoverableFilterPill> createState() => _HoverableFilterPillState();
}

class _HoverableFilterPillState extends State<_HoverableFilterPill> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final emphasized = widget.isActive || _isHovered;
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 11.w, vertical: 6.h),
          decoration: BoxDecoration(
            color: widget.isActive ? widget.accentColor : widget.inactiveBg,
            borderRadius: BorderRadius.circular(14.r),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: 0,
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.transparent,
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                  ),
                ),
              ),
              Text(
                widget.label,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: widget.isActive
                      ? Colors.white
                      : (_isHovered ? Colors.white.withValues(alpha: 0.9) : widget.inactiveText),
                  fontSize: 10.5.sp,
                  fontWeight: emphasized ? FontWeight.w700 : FontWeight.w400,
                  height: 1.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomLevelPerkRow {
  const _RoomLevelPerkRow({
    required this.level,
    required this.expLabel,
    required this.admins,
    required this.recCards,
    required this.background,
    required this.hasGuestSeat,
  });

  final int level;
  final String expLabel;
  final int admins;
  final int recCards;
  final String background;
  final bool hasGuestSeat;

  String get badgeUrl {
    final padded = level.clamp(1, 10).toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }
}

/// Room Level & Daily EXP Contribution Bottom Sheet (follows Gift BottomSheet template).
class _VoiceRoomLevelSheet extends StatefulWidget {
  const _VoiceRoomLevelSheet({required this.room});

  final VoiceRoom room;

  @override
  State<_VoiceRoomLevelSheet> createState() => _VoiceRoomLevelSheetState();
}

class _VoiceRoomLevelSheetState extends State<_VoiceRoomLevelSheet> {
  static const List<int> _kRoomLevelThresholds = [
    0,
    8000,
    30000,
    100000,
    300000,
    800000,
    2000000,
    4800000,
    11000000,
    24000000,
  ];

  static const List<_RoomLevelPerkRow> _kLevelPerks = [
    _RoomLevelPerkRow(level: 1, expLabel: '-', admins: 3, recCards: 2, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 2, expLabel: '8k', admins: 4, recCards: 2, background: 'Club', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 3, expLabel: '30k', admins: 5, recCards: 2, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 4, expLabel: '100k', admins: 6, recCards: 2, background: 'Golden Party', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 5, expLabel: '300k', admins: 7, recCards: 3, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 6, expLabel: '800k', admins: 8, recCards: 3, background: 'Stars of a different world', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 7, expLabel: '2000k', admins: 9, recCards: 4, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 8, expLabel: '4800k', admins: 10, recCards: 4, background: 'Future City', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 9, expLabel: '11000k', admins: 12, recCards: 5, background: '-', hasGuestSeat: true),
    _RoomLevelPerkRow(level: 10, expLabel: '24000k', admins: 15, recCards: 5, background: 'Custom background', hasGuestSeat: true),
  ];

  int _selectedTabIndex = 0; // 0: Tasks Today, 1: Level Explanation
  bool _loading = true;
  late int _level;
  late int _roomExp;
  late int _nextLevelExp;
  int _dailyPlayExp = 0;
  int _dailyPlayCap = 5000;
  int _myPlayContribution = 0;
  int _dailyGiftExp = 0;
  int _dailyGiftCap = 50000;
  int _myGiftContribution = 0;

  int _nextThresholdForLevel(int lvl) {
    final clamped = lvl.clamp(1, 10);
    return clamped < 10 ? _kRoomLevelThresholds[clamped] : _kRoomLevelThresholds[9];
  }

  @override
  void initState() {
    super.initState();
    _level = widget.room.level.clamp(1, 10);
    _roomExp = widget.room.roomExp;
    _nextLevelExp = _nextThresholdForLevel(_level);
    _fetchLevelStats();
  }

  Future<void> _fetchLevelStats() async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/${widget.room.id}/level'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          setState(() {
            _level = (data['level'] is int ? data['level'] as int : _level).clamp(1, 10);
            _roomExp = data['roomExp'] is int ? data['roomExp'] as int : _roomExp;
            _nextLevelExp = data['nextLevelExp'] is int
                ? data['nextLevelExp'] as int
                : _nextThresholdForLevel(_level);
            _dailyPlayExp = data['dailyPlayExp'] is int ? data['dailyPlayExp'] as int : 0;
            _dailyPlayCap = data['dailyPlayCap'] is int ? data['dailyPlayCap'] as int : 5000;
            _myPlayContribution = data['myPlayContribution'] is int ? data['myPlayContribution'] as int : 0;
            _dailyGiftExp = data['dailyGiftExp'] is int ? data['dailyGiftExp'] as int : 0;
            _dailyGiftCap = data['dailyGiftCap'] is int ? data['dailyGiftCap'] as int : 50000;
            _myGiftContribution = data['myGiftContribution'] is int ? data['myGiftContribution'] as int : 0;
            _loading = false;
          });
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  String get _badgeUrl {
    final padded = _level.clamp(1, 10).toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }

  Widget _buildHeaderTab(String label, int index) {
    final isActive = _selectedTabIndex == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_selectedTabIndex != index) {
          setState(() => _selectedTabIndex = index);
        }
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: 0,
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.transparent,
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: isActive ? Colors.white : Colors.white.withValues(alpha: 0.52),
                  fontSize: 11.5.sp,
                  fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.5.h),
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: isActive ? 16.w : 0,
            height: 1.6.h,
            decoration: BoxDecoration(
              color: const Color(0xFFFF7A45),
              borderRadius: BorderRadius.circular(2.r),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final screenHeight = MediaQuery.of(context).size.height;
    final expProgress = _nextLevelExp > 0
        ? (_roomExp / _nextLevelExp).clamp(0.0, 1.0)
        : 1.0;

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: screenHeight * 0.64),
      padding: EdgeInsets.only(
        left: 16.w,
        right: 16.w,
        top: 8.h,
        bottom: 12.h + bottomSafe,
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
          // Header Tab Row: Tasks Today | Level Explanation  + Current Level Badge
          SizedBox(
            height: 28.h,
            child: Row(
              children: [
                _buildHeaderTab('Tasks Today', 0),
                SizedBox(width: 18.w),
                _buildHeaderTab('Level Explanation', 1),
                const Spacer(),
                CachedNetworkImage(
                  imageUrl: _badgeUrl,
                  height: 18.h,
                  fit: BoxFit.contain,
                  fadeInDuration: Duration.zero,
                  fadeOutDuration: Duration.zero,
                  errorWidget: (_, __, ___) => Text(
                    'Lv.$_level',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF38BDF8),
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SizedBox(width: 4.w),
                Text(
                  'Lv.$_level',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          Divider(
            height: 1,
            thickness: 0.5,
            color: Colors.white.withValues(alpha: 0.08),
          ),

          SizedBox(height: 8.h),

          if (_selectedTabIndex == 0)
            _buildTasksTodayTab(expProgress)
          else
            Flexible(child: _buildLevelExplanationTab()),
        ],
      ),
    );
  }

  Widget _buildTasksTodayTab(double expProgress) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Overall Room EXP progress (cumulative roomExp / nextLevelExp)
        Row(
          children: [
            Text(
              'Room EXP',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 9.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
            const Spacer(),
            Text(
              _level >= 10 ? '$_roomExp (MAX)' : '$_roomExp/$_nextLevelExp',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFFFFD166),
                fontSize: 9.5.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        SizedBox(height: 4.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(4.r),
          child: LinearProgressIndicator(
            value: expProgress,
            minHeight: 4.5.h,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFF7A45)),
          ),
        ),

        SizedBox(height: 10.h),

        if (_loading)
          SizedBox(
            height: 90.h,
            child: const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFFF7A45),
                ),
              ),
            ),
          )
        else ...[
          _buildExpTaskCard(
            title: 'Play Voice Room',
            myContribution: _myPlayContribution,
            rateText: '5 Minute / 5 EXP (Double for VIP)',
            current: _dailyPlayExp,
            cap: _dailyPlayCap,
            barColor: const Color(0xFF38BDF8),
          ),
          SizedBox(height: 8.h),
          _buildExpTaskCard(
            title: 'Send Gifts',
            myContribution: _myGiftContribution,
            rateText: '10 Gold / 1 EXP',
            current: _dailyGiftExp,
            cap: _dailyGiftCap,
            barColor: const Color(0xFFFF8C42),
          ),
        ],

        SizedBox(height: 10.h),

        Text(
          '1. The system will only update your Voice Room Calculation once per hour.\n'
          '2. Each room can receive 55k EXP maximum each day.\n'
          '3. Each player can contribute 20k EXP maximum each day to all rooms.',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: Colors.white.withValues(alpha: 0.45),
            fontSize: 8.5.sp,
            fontWeight: FontWeight.w400,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  Widget _buildLevelExplanationTab() {
    final headerStyle = TextStyle(
      fontFamily: 'SF Pro Rounded',
      color: Colors.white.withValues(alpha: 0.58),
      fontSize: 8.sp,
      fontWeight: FontWeight.w500,
      height: 1.15,
    );
    final cellStyle = TextStyle(
      fontFamily: 'SF Pro Rounded',
      color: Colors.white.withValues(alpha: 0.88),
      fontSize: 8.5.sp,
      fontWeight: FontWeight.w400,
      height: 1.15,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Table Header
        Container(
          padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 6.h),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1E),
            borderRadius: BorderRadius.vertical(top: Radius.circular(8.r)),
          ),
          child: Row(
            children: [
              Expanded(flex: 16, child: Text('Levels', textAlign: TextAlign.center, style: headerStyle)),
              Expanded(flex: 14, child: Text('EXP', textAlign: TextAlign.center, style: headerStyle)),
              Expanded(flex: 12, child: Text('Admins', textAlign: TextAlign.center, style: headerStyle)),
              Expanded(flex: 15, child: Text('Recommendation\nCard', textAlign: TextAlign.center, style: headerStyle)),
              Expanded(flex: 28, child: Text('Voice Room\nBackground', textAlign: TextAlign.center, style: headerStyle)),
              Expanded(flex: 15, child: Text('Guest\nseat', textAlign: TextAlign.center, style: headerStyle)),
            ],
          ),
        ),

        // Scrollable 10-level rows
        Flexible(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < _kLevelPerks.length; i++) ...[
                  Builder(
                    builder: (_) {
                      final row = _kLevelPerks[i];
                      final isCurrent = row.level == _level;
                      return Container(
                        padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 6.h),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? const Color(0xFFFF7A45).withValues(alpha: 0.16)
                              : (i.isOdd
                                  ? Colors.white.withValues(alpha: 0.025)
                                  : Colors.transparent),
                          border: isCurrent
                              ? Border.all(
                                  color: const Color(0xFFFF7A45).withValues(alpha: 0.55),
                                  width: 0.8,
                                )
                              : Border(
                                  bottom: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.05),
                                    width: 0.5,
                                  ),
                                ),
                          borderRadius: isCurrent ? BorderRadius.circular(6.r) : null,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 16,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  CachedNetworkImage(
                                    imageUrl: row.badgeUrl,
                                    height: 14.h,
                                    fit: BoxFit.contain,
                                    fadeInDuration: Duration.zero,
                                    fadeOutDuration: Duration.zero,
                                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                                  SizedBox(width: 2.5.w),
                                  Text(
                                    '${row.level}',
                                    style: cellStyle.copyWith(
                                      color: isCurrent ? const Color(0xFFFFD166) : Colors.white,
                                      fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 14,
                              child: Text(
                                row.expLabel,
                                textAlign: TextAlign.center,
                                style: cellStyle.copyWith(
                                  color: isCurrent ? const Color(0xFFFFD166) : cellStyle.color,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 12,
                              child: Text(
                                '${row.admins}',
                                textAlign: TextAlign.center,
                                style: cellStyle,
                              ),
                            ),
                            Expanded(
                              flex: 15,
                              child: Text(
                                '${row.recCards}',
                                textAlign: TextAlign.center,
                                style: cellStyle,
                              ),
                            ),
                            Expanded(
                              flex: 28,
                              child: Text(
                                row.background,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: cellStyle.copyWith(
                                  fontSize: 7.8.sp,
                                  color: row.background == '-'
                                      ? Colors.white.withValues(alpha: 0.35)
                                      : Colors.white.withValues(alpha: 0.90),
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 15,
                              child: Center(
                                child: Icon(
                                  row.hasGuestSeat ? Icons.check_rounded : Icons.close_rounded,
                                  color: row.hasGuestSeat
                                      ? const Color(0xFF22C55E)
                                      : const Color(0xFFEF4444),
                                  size: 13.r,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                Padding(
                  padding: EdgeInsets.only(top: 10.h, bottom: 4.h),
                  child: Text(
                    'More Level Privileges to Come',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white.withValues(alpha: 0.42),
                      fontSize: 8.5.sp,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildExpTaskCard({
    required String title,
    required int myContribution,
    required String rateText,
    required int current,
    required int cap,
    required Color barColor,
  }) {
    final progress = cap > 0 ? (current / cap).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1E),
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white,
                  fontSize: 10.5.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                'My Contribution: $myContribution',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 9.sp,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
          SizedBox(height: 3.h),
          Row(
            children: [
              Expanded(
                child: Text(
                  rateText,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white.withValues(alpha: 0.50),
                    fontSize: 8.5.sp,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              Text(
                '$current/$cap',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white.withValues(alpha: 0.80),
                  fontSize: 8.5.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          SizedBox(height: 5.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(3.r),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 3.5.h,
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }
}
