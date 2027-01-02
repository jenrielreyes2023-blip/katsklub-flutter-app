import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svga/flutter_svga.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'voice_room_level_screen.dart';
import '../user_profile_screen.dart';
import '../../config/api_config.dart';
import '../../config/voice_room_backgrounds.dart';
import '../../models/couple_heart.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import '../../services/voice_room_controller.dart';
import '../../widgets/gif_picker_modal.dart';
import '../../widgets/voice_room_gift_overlays.dart';
import '../../widgets/voice_room_gift_scenes.dart';
import '../../widgets/voice_room_gift_sheet.dart';
import '../../widgets/voice_room_header.dart';
import '../../widgets/voice_room_action_sheets.dart';
import '../../widgets/voice_room_bottom_bar.dart';
import '../../widgets/voice_room_chat_stream.dart';
import '../../widgets/voice_room_chat_toast.dart';
import '../../widgets/voice_room_flirt_overlay.dart';
import '../../widgets/voice_room_follow_toast.dart';
import '../../widgets/voice_room_inactive_overlay.dart';
import '../../widgets/voice_room_info_sheet.dart';
import '../../widgets/voice_room_members_sheet.dart';
import '../../widgets/voice_room_options_sheets.dart';
import '../../widgets/voice_room_seat_sheets.dart';
import '../../widgets/voice_room_music_pill.dart';
import '../../widgets/voice_room_music_sheet.dart';
import '../../widgets/voice_room_profile_card.dart';
import '../../widgets/voice_room_tools_sheet.dart';
import '../../widgets/voice_room_video_picker_sheet.dart';
import '../../widgets/voice_room_video_stage.dart';
import '../../widgets/voice_room_couple_heart.dart';
import '../../widgets/voice_seat_widget.dart';

/// Full-Screen WePlay-Style Interactive Voice Room Screen
class VoiceRoomScreen extends StatefulWidget {
  const VoiceRoomScreen({super.key});

  static Route<void>? _openRoute;

  static Future<void> open(BuildContext context, VoiceRoom room, User user) async {
    // Taken now, since the page that opens a room may close while it connects
    final navigator = Navigator.of(context, rootNavigator: true);
    // False if refused or closed (the reason is already on screen), or if another room was tapped
    if (!await VoiceRoomController().enterRoom(room, user)) return;
    if (navigator.mounted) show(navigator);
  }

  /// Shows the current room. There is only ever one room screen: if it is already open, pages on
  /// top of it are closed instead of opening a second one.
  static void show(NavigatorState navigator) {
    final open = _openRoute;
    if (open != null && open.isActive) {
      navigator.popUntil((route) => identical(route, open));
      return;
    }
    navigator.push(
      _openRoute = PageRouteBuilder<void>(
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

  @override
  State<VoiceRoomScreen> createState() => _VoiceRoomScreenState();
}

class _VoiceRoomScreenState extends State<VoiceRoomScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final TextEditingController _chatTextController = TextEditingController();
  SVGAAnimationController? _svgaController;
  int _lastHandledGiftToken = -1;
  int _lastHandledChatErrorToken = 0;
  int _lastHandledForcedExitToken = 0;
  bool _isClosing = false;
  final List<({int token, VoiceRoomGift gift})> _activeImageGifts = [];
  final GiftSceneQueue _giftScenes = GiftSceneQueue();
  final LayerLink _giftBannerLink = LayerLink();
  Timer? _giftFilmTimer;
  String _selectedRoomMode = 'Normal';
  String _selectedRoomTag = 'Chill';
  bool _giftSoundsEnabled = true;

  // Timed "Follow room" prompt (fires once after 60 seconds per room visit)
  Timer? _followToastTimer;
  bool _showFollowToast = false;
  bool _followToastShownThisVisit = false;

  // Recommended rooms for the "Owner Exited" inactive room overlay
  List<VoiceRoom> _recommendedRooms = const [];
  bool _loadingRecommendedRooms = false;
  int? _recommendedFetchedForRoomId;
  bool _switchingRoom = false;
  bool _isAppBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable().catchError((_) {});
    _svgaController = SVGAAnimationController(vsync: this);
    final controller = VoiceRoomController();
    _lastHandledChatErrorToken = controller.chatErrorToken;
    _lastHandledForcedExitToken = controller.forcedExitToken;
    if (controller.currentRoom == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeAfterForcedExit());
    }
    controller.addListener(_handleControllerUpdate);
    // After the room has connected, so the download does not compete with the audio
    _giftFilmTimer = Timer(const Duration(seconds: 5), GiftFilmStore.warmUp);
    _startFollowToastTimer();
    _maybeLoadRecommendedRooms(controller);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final backgrounded = state != AppLifecycleState.resumed;
    if (backgrounded != _isAppBackgrounded && mounted) {
      setState(() => _isAppBackgrounded = backgrounded);
    }
    if (state == AppLifecycleState.resumed && mounted) {
      WakelockPlus.enable().catchError((_) {});
    }
  }

  Future<void> _maybeLoadRecommendedRooms(VoiceRoomController controller) async {
    final room = controller.currentRoom;
    if (room == null || !controller.isRoomInactiveForNormalUser) return;
    if (_loadingRecommendedRooms || _recommendedFetchedForRoomId == room.id) return;
    _recommendedFetchedForRoomId = room.id;
    setState(() => _loadingRecommendedRooms = true);
    final fetched = await controller.fetchRecommendedRooms(limit: 3);
    if (!mounted) return;
    setState(() {
      _recommendedRooms = fetched;
      _loadingRecommendedRooms = false;
    });
  }

  Future<void> _switchToRecommendedRoom(VoiceRoom targetRoom) async {
    if (_switchingRoom) return;
    final controller = VoiceRoomController();
    final me = controller.currentUser;
    if (me == null) return;
    _switchingRoom = true;
    try {
      _recommendedFetchedForRoomId = null;
      _recommendedRooms = const [];
      await controller.enterRoom(targetRoom, me);
    } finally {
      _switchingRoom = false;
    }
  }

  void _startFollowToastTimer() {
    _followToastTimer?.cancel();
    _followToastTimer = Timer(const Duration(seconds: 60), () {
      if (!mounted || _followToastShownThisVisit) return;
      final controller = VoiceRoomController();
      final room = controller.currentRoom;
      if (room == null || !room.isPermanent || controller.isHost || room.isRoomFan) return;
      setState(() {
        _followToastShownThisVisit = true;
        _showFollowToast = true;
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable().catchError((_) {});
    _followToastTimer?.cancel();
    VoiceRoomController().removeListener(_handleControllerUpdate);
    _giftFilmTimer?.cancel();
    _svgaController?.dispose();
    _chatTextController.dispose();
    super.dispose();
  }

  /// Closes this screen and anything open on top of it (sheets, dialogs, room
  /// settings) when the user was taken out of the room. [VoiceRoomMiniOverlay]
  /// shows the reason, since it is there with or without this screen.
  void _closeAfterForcedExit() {
    if (!mounted || _isClosing) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    _isClosing = true;
    final navigator = Navigator.of(context);
    navigator.popUntil((r) => identical(r, route));
    navigator.pop();
  }

  void _handleControllerUpdate() {
    if (!mounted) return;
    final controller = VoiceRoomController();

    if (controller.forcedExitToken != _lastHandledForcedExitToken) {
      _lastHandledForcedExitToken = controller.forcedExitToken;
      setState(() {});
      _closeAfterForcedExit();
      return;
    }

    // Show non-blocking floating pill toast for voice_room:error (rate limit, disabled chat/images)
    if (controller.chatErrorToken != _lastHandledChatErrorToken) {
      _lastHandledChatErrorToken = controller.chatErrorToken;
      final errMsg = controller.lastChatErrorMessage;
      if (errMsg != null && errMsg.isNotEmpty) {
        VoiceRoomChatToast.show(context, errMsg);
      }
    }

    // A gift that was not sent must not keep playing
    _activeImageGifts.removeWhere((g) => g.token == controller.undoneGiftToken);
    _giftScenes.undo(controller.undoneGiftToken);

    // Play Gift animation whenever a new gift token is emitted
    final activeGift = controller.activePlayingGift;
    if (activeGift != null) {
      if (_lastHandledGiftToken != controller.giftPlayToken) {
        _lastHandledGiftToken = controller.giftPlayToken;
        final isImageOverlayGift = activeGift.id == 'gift_rose' ||
            (activeGift.svgaUrl.isEmpty && activeGift.imageUrl.isNotEmpty);
        if (VoiceRoomGiftSceneOverlay.playsFor(activeGift)) {
          _giftScenes.add(controller.giftPlayToken, activeGift);
        } else if (isImageOverlayGift) {
          _activeImageGifts.add((token: controller.giftPlayToken, gift: activeGift));
          if (_activeImageGifts.length > 8) {
            _activeImageGifts.removeAt(0);
          }
        } else if (activeGift.svgaUrl.isNotEmpty) {
          _playSvgaGift(activeGift.svgaUrl, _lastHandledGiftToken);
        }
      }
    }

    _maybeLoadRecommendedRooms(controller);
    setState(() {});
  }

  void _removeImageGift(int token) {
    if (mounted) setState(() => _activeImageGifts.removeWhere((e) => e.token == token));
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

  final GlobalKey _chatAreaKey = GlobalKey();

  /// Where the gift banner with the combo count ends, on the screen.
  double? _giftBannerBottom() {
    final chat = _chatAreaKey.currentContext?.findRenderObject();
    if (chat is! RenderBox || !chat.hasSize) return null;
    return chat.localToGlobal(Offset.zero).dy + 44.h;
  }

  double? _chatBottom() {
    final box = _chatAreaKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.localToGlobal(Offset(0, box.size.height)).dy : null;
  }

  void _handleSeatTap(VoiceSeat seat) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;
    if (room == null) return;
    final myId = controller.currentUser?.id;
    final isHost = room.host.id.toString() == myId?.toString();
    final isViewerAdmin =
        room.admins.any((a) => a.id.toString() == myId?.toString());

    if (seat.user == null) {
      if (isHost || isViewerAdmin) {
        // Host or Room Admin tapped an empty seat -> Seat moderation (Close / Mute / Invite / Take Seat)
        _showHostSeatModeration(seat);
        return;
      }

      if (!controller.hasActiveRoomStaff) {
        VoiceRoomChatToast.show(
          context,
          'The room owner has exited from the room. Cannot use the mic',
        );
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

    // Host can moderate Admins & Normal Users; Admins can moderate other Admins & Normal Users, never Host
    final canModerate = !isMe && !isTargetOwner && (isHost || isViewerAdmin);
    VoiceRoomProfileCard.show(
      context,
      user: targetUser,
      isRoomOwner: isTargetOwner,
      isRoomAdmin: isTargetAdmin,
      isMe: isMe,
      isMuted: isMe ? controller.isMuted : seat.isForceMuted,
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
          ? () => controller.muteSeat(seat.seatIndex, !seat.isForceMuted)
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
    final controller = VoiceRoomController();
    if (controller.isRoomInactiveForNormalUser) {
      VoiceRoomChatToast.show(context, 'The room owner has exited from the room');
      return;
    }
    VoiceRoomActionSheets.showChatInput(
      context,
      textController: _chatTextController,
      onPickImage: _pickAndSendImage,
      onPickGif: _pickAndSendGif,
    );
  }

  Future<void> _toggleSpeaker() async {
    await VoiceRoomController().toggleSpeakerMute();
  }

  void _showQuickEmojiSheet() {
    final controller = VoiceRoomController();
    if (controller.isRoomInactiveForNormalUser) {
      VoiceRoomChatToast.show(context, 'The room owner has exited from the room');
      return;
    }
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

  double _pairSpeakingEnergy(
    VoiceSeat left,
    VoiceSeat right, {
    bool leftAway = false,
  }) {
    final leftLevel =
        (left.user != null && !leftAway && !left.isMuted) ? left.soundLevel : 0.0;
    final rightLevel =
        (right.user != null && !right.isMuted) ? right.soundLevel : 0.0;
    final maxLevel = math.max(leftLevel, rightLevel);
    if (maxLevel <= 6.0) return 0.0;
    return ((maxLevel - 6.0) / 40.0).clamp(0.0, 1.0);
  }

  Widget _buildVideoSeatPair(
    Widget leftSeat,
    Widget rightSeat, {
    CoupleHeartPair? couplePair,
    required CoupleHeartEntranceTracker entranceTracker,
    double speakingEnergy = 0.0,
    bool isPaused = false,
  }) {
    // Slim 29.w circles (34.w seat footprint) + 32.w center slot (37.w circle-to-circle)
    // leaves a generous 20.w (25.w circle-to-circle) gap between adjacent pairs in a 3-pair row.
    return SizedBox(
      width: 100.w,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (couplePair == null)
            Positioned(
              top: 0,
              left: 32.w,
              right: 32.w,
              height: 29.w,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    height: 18.h,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          Colors.black.withValues(alpha: 0.0),
                          Colors.black.withValues(alpha: 0.16),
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
              leftSeat,
              SizedBox(
                width: 32.w,
                height: 29.w,
                child: couplePair != null
                    ? IgnorePointer(
                        child: VoiceRoomCoupleHeartConnector(
                          key: ValueKey('couple_heart_${couplePair.slotId}'),
                          pair: couplePair,
                          entranceTracker: entranceTracker,
                          speakingEnergy: speakingEnergy,
                          compact: true,
                          isPaused: isPaused,
                        ),
                      )
                    : Center(
                        child: SizedBox(
                          width: 24.w,
                          height: 14.h,
                          child: CustomPaint(
                            painter: SoundWavePainter(
                              color: Colors.white.withValues(alpha: 0.38),
                            ),
                          ),
                        ),
                      ),
              ),
              rightSeat,
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSeatCluster(
    VoiceSeat seatA,
    VoiceSeat seatB, {
    bool showHeartbeat = false,
    CoupleHeartPair? couplePair,
    required CoupleHeartEntranceTracker entranceTracker,
    double speakingEnergy = 0.0,
    bool isPaused = false,
  }) {
    final showBackdrop = showHeartbeat && couplePair == null;
    return SizedBox(
      width: 135.w,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (showBackdrop)
            Positioned(
              top: 0,
              left: 40.w,
              right: 40.w,
              height: 42.w,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    height: 28.h,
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
                width: 35.w,
                height: 42.w,
                child: couplePair != null
                    ? IgnorePointer(
                        child: VoiceRoomCoupleHeartConnector(
                          key: ValueKey('couple_heart_${couplePair.slotId}'),
                          pair: couplePair,
                          entranceTracker: entranceTracker,
                          speakingEnergy: speakingEnergy,
                          isPaused: isPaused,
                        ),
                      )
                    : (showHeartbeat
                        ? Center(
                            child: SizedBox(
                              width: 24.w,
                              height: 16.h,
                              child: CustomPaint(
                                painter: SoundWavePainter(
                                  color: Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                            ),
                          )
                        : null),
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
    final controller = VoiceRoomController();
    if (controller.isRoomInactiveForNormalUser) {
      VoiceRoomChatToast.show(context, 'The room owner has exited from the room');
      return;
    }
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
    if (!controller.hasActiveRoomStaff) {
      VoiceRoomChatToast.show(
        context,
        controller.isRoomAdminOrOwner
            ? 'Take a seat first to activate the room and play music'
            : 'The room owner has exited from the room. Cannot use the music player',
      );
      return;
    }
    VoiceRoomMusicSheet.show(context, controller);
  }

  void _showRoomToolsSheet(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    if (controller.isRoomInactiveForNormalUser) {
      VoiceRoomChatToast.show(context, 'The room owner has exited from the room');
      return;
    }
    VoiceRoomToolsSheet.show(
      context,
      controller: controller,
    );
  }

  void _showRoomOptions(BuildContext context, VoiceRoom room, VoiceRoomController controller) {
    VoiceRoomOptionsSheets.showRoomOptions(
      context,
      room: room,
      controller: controller,
      selectedRoomMode: room.roomMode.isNotEmpty ? room.roomMode : _selectedRoomMode,
      selectedRoomTag: room.category.trim().isNotEmpty ? room.category.trim() : _selectedRoomTag,
      giftSoundsEnabled: _giftSoundsEnabled,
      onRoomModeChanged: (mode) {
        setState(() => _selectedRoomMode = mode);
        controller.updateRoomInfo(roomMode: mode);
      },
      onRoomTagChanged: (tag) {
        setState(() => _selectedRoomTag = tag);
        controller.updateRoomInfo(category: tag);
      },
      onRoomModeAndTagChanged: (mode, tag) {
        setState(() {
          _selectedRoomMode = mode;
          _selectedRoomTag = tag;
        });
        controller.updateRoomInfo(roomMode: mode, category: tag);
      },
      onGiftSoundsChanged: (enabled) => setState(() => _giftSoundsEnabled = enabled),
      onExitRoom: () => _handleExit(context, room, controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = VoiceRoomController();
    final room = controller.currentRoom;

    if (room == null) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: const Color(0xFF2A2B30),
          body: _isClosing
              ? null
              : const Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final seats = room.seats;
    final isInactiveForNormalUser = controller.isRoomInactiveForNormalUser;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          controller.minimize();
          Navigator.of(context).pop();
        },
        child: Scaffold(
        resizeToAvoidBottomInset: false,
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
              maintainBottomViewPadding: true,
              child: Column(
                children: [
                  // WePlay-Style Top Header Bar (Ultra-Compact, Top-Aligned)
                  VoiceRoomHeader(
                    room: room,
                    controller: controller,
                    formatGuardPoints: _formatGuardPoints,
                    onTapMinimize: () {
                      controller.minimize();
                      Navigator.of(context).pop();
                    },
                    onTapRoomInfo: () => _showRoomInfoSheet(context, room, controller),
                    onTapFollowRoom: () async {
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
                    onTapGuards: () => _showRoomGuardsSheet(context, room, controller),
                    onTapAudienceList: () => _showAudienceListSheet(context, room, controller),
                    onTapOptions: () => _showRoomOptions(context, room, controller),
                  ),

                SizedBox(height: 4.h),

                // Isolated ValueListenableBuilder for 200ms sound-level updates (prevents rebuilding chat & overlays 5x/sec)
                Stack(
                  children: [
                    IgnorePointer(
                      ignoring: isInactiveForNormalUser,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (controller.isVideoMode) ...[
                            VoiceRoomVideoStage(
                              controller: controller,
                              onOpenPicker: () => VoiceRoomVideoPickerSheet.show(
                                context,
                                controller,
                              ),
                            ),
                            SizedBox(height: 10.h),
                          ],
                          ValueListenableBuilder<int>(
                            valueListenable: controller.soundLevelTick,
                            builder: (_, __, ___) {
                    final liveHostSeat = VoiceSeat(
                      seatIndex: 99,
                      user: room.host,
                      isMuted: controller.isHostMuted,
                      soundLevel: controller.hostSoundLevel,
                    );
                    final hostAway = controller.isHostInRoom != true;
                    final couplePairs = resolveRoomCoupleHeartPairs(
                      room,
                      isHostInRoom: !hostAway,
                    );
                    final entranceTracker =
                        controller.coupleHeartEntranceTracker;
                    entranceTracker.syncActivePairs(couplePairs);
                    final heartsPaused =
                        _isAppBackgrounded || controller.isMinimized;
                    final ownerPartnerSeat = seats.firstWhere(
                      (s) => s.seatIndex == 8,
                      orElse: () => VoiceSeat(seatIndex: 8),
                    );
                    final hostSeatWidget = VoiceSeatWidget(
                      key: const ValueKey('voice_seat_host'),
                      seat: liveHostSeat,
                      isHost: true,
                      isAway: controller.isHostInRoom != true,
                      compact: controller.isVideoMode,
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
                    if (controller.isVideoMode) {
                      VoiceSeat seatAt(int idx) => seats.firstWhere(
                            (s) => s.seatIndex == idx,
                            orElse: () => VoiceSeat(seatIndex: idx),
                          );
                      Widget guestSeat(int idx) {
                        final s = seatAt(idx);
                        return VoiceSeatWidget(
                          key: ValueKey('video_voice_seat_$idx'),
                          seat: s,
                          isHost: false,
                          compact: true,
                          onTap: () => _handleSeatTap(s),
                        );
                      }

                      // WePlay Video Mode 12-seat layout: 2 rows x 3 pairs (6 equal circles per row)
                      return RepaintBoundary(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10.w),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Row 1: [Host - Seat 0]  [Seat 1 - Seat 2]  [Seat 3 - Seat 4]
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildVideoSeatPair(
                                    hostSeatWidget,
                                    guestSeat(0),
                                    couplePair: couplePairs['video_host_0'],
                                    entranceTracker: entranceTracker,
                                    speakingEnergy: _pairSpeakingEnergy(
                                      liveHostSeat,
                                      seatAt(0),
                                      leftAway: hostAway,
                                    ),
                                    isPaused: heartsPaused,
                                  ),
                                  _buildVideoSeatPair(
                                    guestSeat(1),
                                    guestSeat(2),
                                    couplePair: couplePairs['video_1_2'],
                                    entranceTracker: entranceTracker,
                                    speakingEnergy: _pairSpeakingEnergy(
                                      seatAt(1),
                                      seatAt(2),
                                    ),
                                    isPaused: heartsPaused,
                                  ),
                                  _buildVideoSeatPair(
                                    guestSeat(3),
                                    guestSeat(4),
                                    couplePair: couplePairs['video_3_4'],
                                    entranceTracker: entranceTracker,
                                    speakingEnergy: _pairSpeakingEnergy(
                                      seatAt(3),
                                      seatAt(4),
                                    ),
                                    isPaused: heartsPaused,
                                  ),
                                ],
                              ),
                              SizedBox(height: 6.h),
                              // Row 2: [Seat 5 - Seat 6]  [Seat 7 - Seat 8]  [Seat 9 - Seat 10]
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildVideoSeatPair(
                                    guestSeat(5),
                                    guestSeat(6),
                                    couplePair: couplePairs['video_5_6'],
                                    entranceTracker: entranceTracker,
                                    speakingEnergy: _pairSpeakingEnergy(
                                      seatAt(5),
                                      seatAt(6),
                                    ),
                                    isPaused: heartsPaused,
                                  ),
                                  _buildVideoSeatPair(
                                    guestSeat(7),
                                    guestSeat(8),
                                    couplePair: couplePairs['video_7_8'],
                                    entranceTracker: entranceTracker,
                                    speakingEnergy: _pairSpeakingEnergy(
                                      seatAt(7),
                                      seatAt(8),
                                    ),
                                    isPaused: heartsPaused,
                                  ),
                                  _buildVideoSeatPair(
                                    guestSeat(9),
                                    guestSeat(10),
                                    couplePair: couplePairs['video_9_10'],
                                    entranceTracker: entranceTracker,
                                    speakingEnergy: _pairSpeakingEnergy(
                                      seatAt(9),
                                      seatAt(10),
                                    ),
                                    isPaused: heartsPaused,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final hostCouplePair = couplePairs['normal_host_8'];
                    final seat0 = seats.isNotEmpty ? seats[0] : VoiceSeat(seatIndex: 0);
                    final seat1 = seats.length > 1 ? seats[1] : VoiceSeat(seatIndex: 1);
                    final seat2 = seats.length > 2 ? seats[2] : VoiceSeat(seatIndex: 2);
                    final seat3 = seats.length > 3 ? seats[3] : VoiceSeat(seatIndex: 3);
                    final seat4 = seats.length > 4 ? seats[4] : VoiceSeat(seatIndex: 4);
                    final seat5 = seats.length > 5 ? seats[5] : VoiceSeat(seatIndex: 5);
                    final seat6 = seats.length > 6 ? seats[6] : VoiceSeat(seatIndex: 6);
                    final seat7 = seats.length > 7 ? seats[7] : VoiceSeat(seatIndex: 7);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Host Stage Area (Center Top) + Optional Owner's Partner Seat beside it
                        Center(
                          child: room.partnerSeatForOwner
                              ? SizedBox(
                                  width: 174.w,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      if (room.normalPartnerSeat && hostCouplePair == null)
                                        Positioned(
                                          top: 0,
                                          left: 48.w,
                                          right: 48.w,
                                          height: 52.w,
                                          child: IgnorePointer(
                                            child: Center(
                                              child: Container(
                                                height: 34.h,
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
                                            width: 26.w,
                                            height: 52.w,
                                            child: hostCouplePair != null
                                                ? IgnorePointer(
                                                    child: VoiceRoomCoupleHeartConnector(
                                                      key: const ValueKey(
                                                          'couple_heart_normal_host_8'),
                                                      pair: hostCouplePair,
                                                      entranceTracker: entranceTracker,
                                                      speakingEnergy:
                                                          _pairSpeakingEnergy(
                                                        liveHostSeat,
                                                        ownerPartnerSeat,
                                                        leftAway: hostAway,
                                                      ),
                                                      isHostPair: true,
                                                      isPaused: heartsPaused,
                                                    ),
                                                  )
                                                : (room.normalPartnerSeat
                                                    ? Center(
                                                        child: SizedBox(
                                                          width: 24.w,
                                                          height: 16.h,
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
                                                    : null),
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
                                      seat0,
                                      seat1,
                                      showHeartbeat: room.normalPartnerSeat,
                                      couplePair: couplePairs['normal_0_1'],
                                      entranceTracker: entranceTracker,
                                      speakingEnergy:
                                          _pairSpeakingEnergy(seat0, seat1),
                                      isPaused: heartsPaused,
                                    ),
                                    SizedBox(width: 35.w),
                                    _buildSeatCluster(
                                      seat2,
                                      seat3,
                                      showHeartbeat: room.normalPartnerSeat,
                                      couplePair: couplePairs['normal_2_3'],
                                      entranceTracker: entranceTracker,
                                      speakingEnergy:
                                          _pairSpeakingEnergy(seat2, seat3),
                                      isPaused: heartsPaused,
                                    ),
                                  ],
                                ),
                                SizedBox(height: 16.h),
                                // Row 2: Left Pair (4, 5) & Right Pair (6, 7)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    _buildSeatCluster(
                                      seat4,
                                      seat5,
                                      showHeartbeat: room.normalPartnerSeat,
                                      couplePair: couplePairs['normal_4_5'],
                                      entranceTracker: entranceTracker,
                                      speakingEnergy:
                                          _pairSpeakingEnergy(seat4, seat5),
                                      isPaused: heartsPaused,
                                    ),
                                    SizedBox(width: 35.w),
                                    _buildSeatCluster(
                                      seat6,
                                      seat7,
                                      showHeartbeat: room.normalPartnerSeat,
                                      couplePair: couplePairs['normal_6_7'],
                                      entranceTracker: entranceTracker,
                                      speakingEnergy:
                                          _pairSpeakingEnergy(seat6, seat7),
                                      isPaused: heartsPaused,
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
                        ],
                      ),
                    ),
                    if (isInactiveForNormalUser)
                      Positioned.fill(
                        child: VoiceRoomInactiveOverlay(
                          recommendedRooms: _recommendedRooms,
                          isLoading: _loadingRecommendedRooms,
                          onSelectRoom: _switchToRecommendedRoom,
                        ),
                      ),
                  ],
                ),

                SizedBox(height: 6.h),

                // Live Floating Chat Stream (Directly under seats 5, 6, 7, 8)
                Expanded(
                  key: _chatAreaKey,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      VoiceRoomChatStream(controller: controller),
                      // Where the gift banner goes: left edge, directly below the seats
                      Positioned(
                        top: 2.h,
                        left: 0,
                        child: CompositedTransformTarget(
                          link: _giftBannerLink,
                          child: const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ),
                ),

                // Sleek Bottom Action Bar (#212227 circles & input pill matching chat bubbles)
                VoiceRoomBottomBar(
                  room: room,
                  controller: controller,
                  onToggleSpeaker: _toggleSpeaker,
                  onToggleMute: () {
                    controller.toggleMute();
                    setState(() {});
                  },
                  onTapChatInput: _showChatInputSheet,
                  onTapQuickEmoji: _showQuickEmojiSheet,
                  onTapGift: () {
                    if (isInactiveForNormalUser) {
                      VoiceRoomChatToast.show(
                        context,
                        'The room owner has exited from the room',
                      );
                      return;
                    }
                    VoiceRoomGiftSheet.show(context, room: room);
                  },
                  onTapVoiceEffects: _showVoiceEffectsSheet,
                  onTapTools: () => _showRoomToolsSheet(context, room, controller),
                ),
              ],
            ),
          ),

          // WePlay-Style Edge-Docked "Now Playing / No Songs" Pill (Right edge, owner-seat level)
          if (controller.isMusicPillVisible && !controller.isVideoMode)
            Positioned(
              top: MediaQuery.of(context).padding.top + 66.h,
              right: 0,
              child: IgnorePointer(
                ignoring: isInactiveForNormalUser,
                child: Opacity(
                  opacity: isInactiveForNormalUser ? 0.25 : 1.0,
                  child: VoiceRoomMusicPill(
                    controller: controller,
                    onTap: () => _openRoomMusicPicker(controller),
                  ),
                ),
              ),
            ),

          // Flirt Floating Heart Burst Overlay
          if (controller.activeFlirtSender != null &&
              controller.activeFlirtReceiver != null)
            Positioned.fill(
              child: IgnorePointer(
                child: VoiceRoomFlirtOverlay(
                  key: ValueKey('flirt_burst_${controller.flirtEventToken}'),
                  senderName: controller.activeFlirtSender!.fullName,
                  receiverName: controller.activeFlirtReceiver!.fullName,
                ),
              ),
            ),

          // Full-screen gift scenes, one at a time
          if (_giftScenes.current case final scene?)
            Positioned.fill(
              key: ValueKey('gift_scene_${scene.id}'),
              child: IgnorePointer(
                child: VoiceRoomGiftSceneOverlay(
                  gift: scene.gift,
                  boosts: scene.boosts,
                  muted: controller.isSpeakerMuted,
                  chatBottom: _chatBottom,
                  onCompleted: () {
                    if (mounted) setState(() => _giftScenes.finish(scene));
                  },
                ),
              ),
            ),

          // Stacked non-interrupting floating image gift animations (e.g. Red Rose, Cat Fish)
          for (final item in _activeImageGifts)
            Positioned.fill(
              key: ValueKey('image_gift_${item.token}'),
              child: IgnorePointer(
                child: VoiceRoomFloatingImageGiftOverlay(
                  gift: item.gift,
                  clearTop: _giftBannerBottom,
                  onCompleted: () => _removeImageGift(item.token),
                ),
              ),
            ),

          // Full Screen SVGA Gift Player Animation Overlay (SVGA gifts)
          if (controller.activePlayingGift != null &&
              controller.activePlayingGift!.id != 'gift_rose' &&
              controller.activePlayingGift!.svgaUrl.isNotEmpty &&
              _svgaController != null)
            Positioned.fill(
              child: IgnorePointer(
                child: SVGAImage(_svgaController!),
              ),
            ),

          // Slanted gift banner, above every gift animation so the sender's name and the combo count stay readable
          if (controller.activePlayingGift != null)
            Positioned(
              top: 0,
              left: 0,
              child: CompositedTransformFollower(
                link: _giftBannerLink,
                showWhenUnlinked: false,
                child: IgnorePointer(
                  child: VoiceRoomSlantedGiftBanner(
                    key: ValueKey(
                      'gift_banner_${controller.activeGiftSender?.id}_${controller.activeGiftReceiver?.id}_${controller.activePlayingGift?.id}',
                    ),
                    sender: controller.activeGiftSender,
                    receiver: controller.activeGiftReceiver,
                    gift: controller.activePlayingGift!,
                    comboCount: controller.activeGiftComboCount,
                    jackpotCoins: controller.giftJackpotCoins,
                    jackpotToken: controller.giftJackpotToken,
                  ),
                ),
              ),
            ),

          // Floating "Follow room" toast card (shown once after 60 seconds for non-host non-fans in permanent rooms)
          if (room.isPermanent && _showFollowToast && !controller.isHost && !room.isRoomFan)
            Positioned(
              left: 14.w,
              right: 14.w,
              bottom: MediaQuery.viewPaddingOf(context).bottom + 54.h,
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
              child: VoiceRoomGiftComboButton(
                key: ValueKey('combo_btn_${controller.comboGift!.id}_${controller.comboReceiver!.id}'),
                gift: controller.comboGift!,
                sessionToken: controller.comboSessionToken,
                onTap: () {
                  // No haptic here: a vibration while sending gifts means a jackpot (gift_jackpot_haptic.dart)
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
