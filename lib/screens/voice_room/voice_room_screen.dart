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
import 'voice_room_level_screen.dart';
import '../user_profile_screen.dart';
import '../../config/api_config.dart';
import '../../config/voice_room_backgrounds.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import '../../services/voice_room_controller.dart';
import '../../widgets/custom_icons.dart';
import '../../widgets/gif_picker_modal.dart';
import '../../widgets/marquee_text.dart';
import '../../widgets/user_avatar_with_frame.dart';
import '../../widgets/voice_room_gift_sheet.dart';
import '../../widgets/voice_room_action_sheets.dart';
import '../../widgets/voice_room_follow_toast.dart';
import '../../widgets/voice_room_info_sheet.dart';
import '../../widgets/voice_room_members_sheet.dart';
import '../../widgets/voice_room_options_sheets.dart';
import '../../widgets/voice_room_seat_sheets.dart';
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

  // Timed "Follow room" prompt (fires once after 60 seconds per room visit)
  Timer? _followToastTimer;
  bool _showFollowToast = false;
  bool _followToastShownThisVisit = false;

  @override
  void initState() {
    super.initState();
    VoiceRoomScreen.isScreenOpen = true;
    _svgaController = SVGAAnimationController(vsync: this);
    VoiceRoomController().addListener(_handleControllerUpdate);
    _startFollowToastTimer();
  }

  void _startFollowToastTimer() {
    _followToastTimer?.cancel();
    _followToastTimer = Timer(const Duration(seconds: 60), () {
      if (!mounted || _followToastShownThisVisit) return;
      final controller = VoiceRoomController();
      final room = controller.currentRoom;
      if (room == null || controller.isHost || room.isRoomFan) return;
      setState(() {
        _followToastShownThisVisit = true;
        _showFollowToast = true;
      });
    });
  }

  @override
  void dispose() {
    _followToastTimer?.cancel();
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
      if (seat.seatIndex == 8 && !room.partnerSeatForOwner) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Partner Seat For Owner is turned off')),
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
      onModerateBlock: (!isMe && isHost)
          ? () => _confirmAndBlockUser(room, targetUser)
          : null,
    );
  }

  Future<void> _confirmAndBlockUser(VoiceRoom room, VoiceRoomUser targetUser) async {
    final displayName = targetUser.fullName.trim().isNotEmpty
        ? targetUser.fullName.trim()
        : targetUser.username;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.r)),
        title: Text(
          'Block User',
          style: TextStyle(
            color: const Color(0xFF111827),
            fontSize: 15.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
        content: Text(
          'Block $displayName from this room? They will be removed and unable to re-enter or take a seat.',
          style: TextStyle(
            color: const Color(0xFF4B5563),
            fontSize: 13.sp,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF6B7280))),
          ),
          TextButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('Block', style: TextStyle(color: Color(0xFFEF4444))),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await VoiceRoomController().blockUser(room.id, targetUser.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Blocked $displayName from room' : 'Failed to block $displayName'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showManageSeatSheet(VoiceSeat seat) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    if (room == null) return;
    VoiceRoomSeatSheets.showManageSeat(
      context,
      seat: seat,
      room: room,
      controller: controller,
      onBlockUser: _confirmAndBlockUser,
    );
  }

  void _showHostSeatModeration(VoiceSeat seat) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    if (room == null) return;
    VoiceRoomSeatSheets.showEmptySeatModeration(
      context,
      seat: seat,
      room: room,
      controller: controller,
    );
  }

  void _showHostStageOptions(BuildContext context, VoiceRoomController controller) {
    VoiceRoomSeatSheets.showHostStageOptions(
      context,
      controller: controller,
      onOpenVoiceEffects: _showVoiceEffectsSheet,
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
    VoiceRoomActionSheets.showChatInput(
      context,
      textController: _chatTextController,
      onPickImage: _pickAndSendImage,
      onPickGif: _pickAndSendGif,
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
    VoiceRoomActionSheets.showQuickEmoji(context);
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
      onOpenLevelPage: (liveRoom) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VoiceRoomLevelScreen(room: liveRoom),
          ),
        );
      },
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
    VoiceRoomMembersSheet.show(
      context,
      room: room,
      controller: controller,
      initialTabIndex: initialTabIndex,
      formatGuardPoints: _formatGuardPoints,
      onOpenManage: (liveRoom) => _showRoomOptions(context, liveRoom, controller),
    );
  }

  Widget _buildSeatCluster(
    VoiceSeat seatA,
    VoiceSeat seatB, {
    bool showHeartbeat = false,
  }) {
    return SizedBox(
      width: 146.w,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (showHeartbeat)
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
                child: showHeartbeat
                    ? Center(
                        child: SizedBox(
                          width: 28.w,
                          height: 18.h,
                          child: CustomPaint(
                            painter: SoundWavePainter(
                              color: Colors.white.withValues(alpha: 0.35),
                            ),
                          ),
                        ),
                      )
                    : null,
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
    VoiceRoomActionSheets.showVoiceEffects(context);
  }

  void _handleExit(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    VoiceRoomActionSheets.showExitMenu(
      context,
      room: room,
      controller: controller,
    );
  }

  void _openRoomMusicPicker(VoiceRoomController controller) {
    HapticFeedback.lightImpact();
    VoiceRoomMusicSheet.show(context, controller);
  }

  void _showRoomToolsSheet(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    VoiceRoomOptionsSheets.showRoomTools(
      context,
      room: room,
      controller: controller,
      onOpenMusicPicker: () => _openRoomMusicPicker(controller),
      onOpenVoiceEffects: _showVoiceEffectsSheet,
    );
  }

  void _showRoomOptions(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    VoiceRoomOptionsSheets.showRoomOptions(
      context,
      room: room,
      controller: controller,
      selectedRoomMode: _selectedRoomMode,
      selectedRoomTag: _selectedRoomTag,
      giftSoundsEnabled: _giftSoundsEnabled,
      onRoomModeChanged: (mode) => setState(() => _selectedRoomMode = mode),
      onRoomTagChanged: (tag) => setState(() => _selectedRoomTag = tag),
      onGiftSoundsChanged: (enabled) => setState(() => _giftSoundsEnabled = enabled),
      onExitRoom: () => _handleExit(context, room, controller),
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
            // Dynamic Voice Room Background (defaults to Brief #2A2B30)
            Positioned.fill(
              child: DecoratedBox(
                decoration: VoiceRoomBackgrounds.byKey(room.theme).toDecoration(),
              ),
            ),

            SafeArea(
              child: Column(
                children: [
                  // WePlay-Style Top Header Bar (Ultra-Compact, Top-Aligned)
                  Padding(
                    padding: EdgeInsets.only(left: 4.w, right: 10.w, top: 2.h, bottom: 4.h),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Back Arrow (<) at top-left - Balanced spacing from edge and capsule
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            controller.minimize();
                            Navigator.of(context).pop();
                          },
                          child: Container(
                            width: 28.r,
                            height: 32.r,
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                        ),
                      SizedBox(width: 4.w),

                      // Room Info Capsule (Single tap target: Level + Room Name + Room ID -> Room Info sheet)
                      Expanded(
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
                              child: Container(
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
                                    CachedNetworkImage(
                                      imageUrl: room.levelBadgeUrl,
                                      height: 14.h,
                                      fit: BoxFit.contain,
                                      fadeInDuration: Duration.zero,
                                      fadeOutDuration: Duration.zero,
                                      placeholder: (_, __) => _buildFallbackRoomLevelPill(room.level),
                                      errorWidget: (_, __, ___) => _buildFallbackRoomLevelPill(room.level),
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
                                          Text(
                                            '${room.category.isNotEmpty ? room.category : "Music"} P${10000 + room.id} Rooms',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.6),
                                              fontSize: 7.sp,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!controller.isHost && !room.isRoomFan) ...[
                                      SizedBox(width: 6.w),
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () async {
                                          HapticFeedback.lightImpact();
                                          final ok = await controller.followRoom(room.id);
                                          if (!mounted) return;
                                          if (ok) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text('Followed ${room.title}!'),
                                                duration: const Duration(seconds: 2),
                                                behavior: SnackBarBehavior.floating,
                                              ),
                                            );
                                          }
                                        },
                                        child: Container(
                                          width: 20.r,
                                          height: 20.r,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFF38BDF8),
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: Icon(
                                            Icons.add_rounded,
                                            color: Colors.white,
                                            size: 13.r,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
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
                    final ownerPartnerSeat = seats.firstWhere(
                      (s) => s.seatIndex == 8,
                      orElse: () => VoiceSeat(seatIndex: 8),
                    );
                    final hostSeatWidget = VoiceSeatWidget(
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
                                builder: (_) =>
                                    UserProfileScreen(username: hostUsername),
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
                    );
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Host Stage Area (Center Top) + Optional Owner's Partner Seat beside it
                        Center(
                          child: room.partnerSeatForOwner
                              ? SizedBox(
                                  width: 202.w,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      if (room.normalPartnerSeat)
                                        Positioned(
                                          top: 0,
                                          left: 42.w,
                                          right: 42.w,
                                          height: 58.w,
                                          child: IgnorePointer(
                                            child: Center(
                                              child: Container(
                                                height: 38.h,
                                                decoration: BoxDecoration(
                                                  gradient: LinearGradient(
                                                    begin: Alignment.centerLeft,
                                                    end: Alignment.centerRight,
                                                    colors: [
                                                      Colors.black
                                                          .withValues(alpha: 0.0),
                                                      Colors.black
                                                          .withValues(alpha: 0.18),
                                                      Colors.black
                                                          .withValues(alpha: 0.0),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          hostSeatWidget,
                                          SizedBox(
                                            width: 34.w,
                                            height: 58.w,
                                            child: room.normalPartnerSeat
                                                ? Center(
                                                    child: SizedBox(
                                                      width: 28.w,
                                                      height: 18.h,
                                                      child: CustomPaint(
                                                        painter:
                                                            SoundWavePainter(
                                                          color: Colors.white
                                                              .withValues(
                                                                  alpha: 0.4),
                                                        ),
                                                      ),
                                                    ),
                                                  )
                                                : null,
                                          ),
                                          VoiceSeatWidget(
                                            key: const ValueKey('voice_seat_8'),
                                            seat: ownerPartnerSeat,
                                            isHost: true,
                                            isAway: false,
                                            onTap: () =>
                                                _handleSeatTap(ownerPartnerSeat),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                )
                              : hostSeatWidget,
                        ),

                        SizedBox(height: 14.h),

                        // WePlay 8 Guest Seats in Two 2x2 Clusters with Optional Heartbeat Connectors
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
                                      showHeartbeat: room.normalPartnerSeat,
                                    ),
                                    SizedBox(width: 26.w),
                                    _buildSeatCluster(
                                      seats.length > 2 ? seats[2] : VoiceSeat(seatIndex: 2),
                                      seats.length > 3 ? seats[3] : VoiceSeat(seatIndex: 3),
                                      showHeartbeat: room.normalPartnerSeat,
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
                                      showHeartbeat: room.normalPartnerSeat,
                                    ),
                                    SizedBox(width: 26.w),
                                    _buildSeatCluster(
                                      seats.length > 6 ? seats[6] : VoiceSeat(seatIndex: 6),
                                      seats.length > 7 ? seats[7] : VoiceSeat(seatIndex: 7),
                                      showHeartbeat: room.normalPartnerSeat,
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
                          final isFollowRoom = msg.message.endsWith(' followed the room');
                          final isFlirt = msg.message.contains('flirted with');
                          final isGift = !isFlirt && !isFollowRoom && msg.message.contains('sent');
                          final isNotice = msg.message.startsWith('Notice:') || msg.sender.username == 'Notice';
                          final isSettings = msg.message.startsWith('Settings:') || msg.sender.username == 'Settings';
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
                          } else if (isSettings) {
                            accentColor = const Color(0xFFFFD166);
                            badgePrefix = 'Settings: ';
                            contentText = msg.message.replaceFirst(RegExp(r'^Settings:\s*'), '');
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

                          if (isFollowRoom) {
                            return Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                margin: EdgeInsets.symmetric(vertical: 2.5.h),
                                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.5.h),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF212227),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: RichText(
                                  text: TextSpan(
                                    children: [
                                      TextSpan(
                                        text: msg.message.substring(
                                          0,
                                          msg.message.length - ' followed the room'.length,
                                        ),
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.65),
                                          fontSize: 11.5.sp,
                                          fontWeight: FontWeight.w400,
                                          height: 1.32,
                                        ),
                                      ),
                                      TextSpan(
                                        text: ' followed the room',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5.sp,
                                          fontWeight: FontWeight.w400,
                                          height: 1.32,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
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
                        child: Builder(
                          builder: (_) {
                            final isStaff = controller.isHost ||
                                room.isUserHostOrAdmin(
                                  int.tryParse(controller.currentUser?.id ?? ''),
                                );
                            final chatDisabled = room.banTextChat && !isStaff;
                            return GestureDetector(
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
                                      chatDisabled ? 'Chat disabled' : 'Type...',
                                      style: TextStyle(
                                        color: chatDisabled
                                            ? Colors.white24
                                            : Colors.white38,
                                        fontSize: 10.5.sp,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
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

          // Floating "Follow room" toast card (shown once after 60 seconds for non-host non-fans)
          if (_showFollowToast && !controller.isHost && !room.isRoomFan)
            Positioned(
              left: 14.w,
              right: 14.w,
              bottom: MediaQuery.paddingOf(context).bottom + 54.h,
              child: VoiceRoomFollowToast(
                room: room,
                onDismiss: () {
                  if (mounted && _showFollowToast) {
                    setState(() => _showFollowToast = false);
                  }
                },
                onFollow: () async {
                  if (mounted) {
                    setState(() => _showFollowToast = false);
                  }
                  final ok = await controller.followRoom(room.id);
                  if (!mounted) return;
                  if (ok) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Followed ${room.title}!'),
                        duration: const Duration(seconds: 2),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                },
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

