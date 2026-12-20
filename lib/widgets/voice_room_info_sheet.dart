import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import '../config/api_config.dart';
import '../models/voice_room.dart';
import '../screens/voice_room/voice_room_admins_screen.dart';
import '../screens/voice_room/voice_room_settings_screen.dart';
import '../services/auth_service.dart';
import '../services/voice_room_controller.dart';
import 'special_name_text.dart';
import 'voice_room_gift_sheet.dart';
import 'voice_room_profile_card.dart';

class VoiceRoomInfoSheet extends StatefulWidget {
  const VoiceRoomInfoSheet({
    super.key,
    required this.parentContext,
    required this.initialRoom,
    required this.controller,
    required this.onOpenOptions,
    required this.onOpenMembers,
    required this.onOpenFans,
    required this.onOpenLevelPage,
  });

  final BuildContext parentContext;
  final VoiceRoom initialRoom;
  final VoiceRoomController controller;
  final void Function(VoiceRoom liveRoom) onOpenOptions;
  final void Function(VoiceRoom liveRoom) onOpenMembers;
  final void Function(VoiceRoom liveRoom) onOpenFans;
  final void Function(VoiceRoom liveRoom) onOpenLevelPage;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
    required void Function(VoiceRoom liveRoom) onOpenOptions,
    required void Function(VoiceRoom liveRoom) onOpenMembers,
    required void Function(VoiceRoom liveRoom) onOpenFans,
    required void Function(VoiceRoom liveRoom) onOpenLevelPage,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x8A000000),
      elevation: 0,
      builder: (sheetCtx) => VoiceRoomInfoSheet(
        parentContext: context,
        initialRoom: room,
        controller: controller,
        onOpenOptions: onOpenOptions,
        onOpenMembers: onOpenMembers,
        onOpenFans: onOpenFans,
        onOpenLevelPage: onOpenLevelPage,
      ),
    );
  }

  @override
  State<VoiceRoomInfoSheet> createState() => _VoiceRoomInfoSheetState();
}

class _VoiceRoomInfoSheetState extends State<VoiceRoomInfoSheet> {
  static const int _kDefaultDailyRoomCap = 55000;

  bool _loadingLevel = true;
  bool _followBusy = false;
  late int _level;
  int _dailyTotalExp = 0;
  int _dailyRoomCap = _kDefaultDailyRoomCap;

  @override
  void initState() {
    super.initState();
    _level = widget.initialRoom.level.clamp(1, 10);
    if (widget.initialRoom.isPermanent) {
      _fetchDailyLevelStats();
    } else {
      _loadingLevel = false;
    }
  }

  Future<void> _fetchDailyLevelStats() async {
    try {
      final token = await AuthService().getToken();
      final roomId = (widget.controller.currentRoom ?? widget.initialRoom).id;
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/$roomId/level'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          final parsedLevel = data['level'] is int
              ? data['level'] as int
              : int.tryParse(data['level']?.toString() ?? '') ?? _level;
          final parsedDailyExp = data['dailyTotalExp'] is int
              ? data['dailyTotalExp'] as int
              : int.tryParse(data['dailyTotalExp']?.toString() ?? '') ?? 0;
          final parsedDailyCap = data['dailyRoomCap'] is int
              ? data['dailyRoomCap'] as int
              : int.tryParse(data['dailyRoomCap']?.toString() ?? '') ??
                  _kDefaultDailyRoomCap;
          setState(() {
            _level = parsedLevel.clamp(1, 10);
            _dailyTotalExp = parsedDailyExp < 0 ? 0 : parsedDailyExp;
            _dailyRoomCap =
                parsedDailyCap > 0 ? parsedDailyCap : _kDefaultDailyRoomCap;
            _loadingLevel = false;
          });
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _loadingLevel = false);
    }
  }

  String _badgeUrlFor(int level) {
    final padded = level.clamp(1, 10).toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }

  String _formattedRoomId(VoiceRoom room) => '${10000 + room.id}';

  String _firstLetterOf(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 'R';
    return trimmed.characters.first.toUpperCase();
  }

  String _initialsForUser(VoiceRoomUser u) {
    final name = u.fullName.trim();
    if (name.isNotEmpty) return name.characters.first.toUpperCase();
    final uname = u.username.trim();
    if (uname.isNotEmpty) return uname.characters.first.toUpperCase();
    return '?';
  }

  void _copyRoomId(String displayId) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: displayId));
    ScaffoldMessenger.of(widget.parentContext).showSnackBar(
      SnackBar(
        content: Text('Room ID $displayId copied!'),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _shareRoom(VoiceRoom liveRoom) {
    HapticFeedback.lightImpact();
    final displayId = _formattedRoomId(liveRoom);
    Share.share(
      'Join "${liveRoom.title}" on KatsKlub Voice Room! Room ID: $displayId',
    );
  }

  void _openMemberProfile(
    VoiceRoom liveRoom,
    VoiceRoomUser user, {
    required bool isOwner,
    required bool isAdmin,
  }) {
    HapticFeedback.lightImpact();
    final myId = widget.controller.currentUser?.id?.toString();
    final isMe = myId != null && user.id.toString() == myId;
    VoiceRoomProfileCard.show(
      widget.parentContext,
      user: user,
      isRoomOwner: isOwner,
      isRoomAdmin: isAdmin,
      isMe: isMe,
      onFlirt: isMe ? null : () => widget.controller.sendFlirt(user),
      onSendGift: () => VoiceRoomGiftSheet.show(
        widget.parentContext,
        room: liveRoom,
        initialReceiver: user,
      ),
    );
  }

  Widget _buildCoverPlaceholder(String title) {
    return Container(
      color: const Color(0xFF1F2937),
      alignment: Alignment.center,
      child: Text(
        _firstLetterOf(title),
        style: TextStyle(
          color: Colors.white,
          fontSize: 26.sp,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildFallbackLevelBadge(int level) {
    return Container(
      width: 24.w,
      height: 24.w,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF38BDF8), Color(0xFF2563EB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(6.r),
      ),
      alignment: Alignment.center,
      child: Text(
        'Lv.$level',
        style: TextStyle(
          color: Colors.white,
          fontSize: 7.5.sp,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Future<void> _toggleFollowRoom(VoiceRoom liveRoom) async {
    if (_followBusy) return;
    HapticFeedback.lightImpact();
    setState(() => _followBusy = true);
    try {
      if (liveRoom.isRoomFan) {
        await widget.controller.unfollowRoom(liveRoom.id);
      } else {
        await widget.controller.followRoom(liveRoom.id);
      }
    } finally {
      if (mounted) {
        setState(() => _followBusy = false);
      }
    }
  }

  Widget _buildFollowPillButton(VoiceRoom liveRoom) {
    final isFollowing = liveRoom.isRoomFan;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _followBusy ? null : () => _toggleFollowRoom(liveRoom),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 32.w,
        padding: EdgeInsets.symmetric(horizontal: 12.w),
        decoration: BoxDecoration(
          color: isFollowing ? const Color(0xFFF3F4F6) : const Color(0xFF2CC5F8),
          borderRadius: BorderRadius.circular(16.r),
          border: isFollowing
              ? Border.all(color: const Color(0xFFE5E7EB), width: 0.8)
              : null,
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isFollowing) ...[
              Icon(
                Icons.add_rounded,
                size: 14.sp,
                color: Colors.white,
              ),
              SizedBox(width: 2.w),
            ],
            Text(
              isFollowing ? 'Following' : 'Follow',
              style: TextStyle(
                color: isFollowing ? const Color(0xFF4B5563) : Colors.white,
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w500,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopCircleButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 32.w,
        height: 32.w,
        decoration: const BoxDecoration(
          color: Color(0xFFF3F4F6),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 16.sp,
          color: const Color(0xFF374151),
        ),
      ),
    );
  }

  Widget _buildMemberCard({
    required VoiceRoom liveRoom,
    required VoiceRoomUser user,
    required bool isOwner,
  }) {
    final displayName =
        user.fullName.trim().isNotEmpty ? user.fullName.trim() : user.username;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openMemberProfile(
        liveRoom,
        user,
        isOwner: isOwner,
        isAdmin: !isOwner,
      ),
      child: SizedBox(
        width: 50.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipOval(
              child: SizedBox(
                width: 36.r,
                height: 36.r,
                child: user.avatarUrl.trim().isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: user.avatarUrl.trim(),
                        memCacheWidth: 96,
                        memCacheHeight: 96,
                        fit: BoxFit.cover,
                        fadeInDuration: Duration.zero,
                        fadeOutDuration: Duration.zero,
                        placeholder: (_, __) => Container(
                          color: const Color(0xFFE5E7EB),
                          alignment: Alignment.center,
                          child: Text(
                            _initialsForUser(user),
                            style: TextStyle(
                              color: const Color(0xFF4B5563),
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        errorWidget: (_, __, ___) => Container(
                          color: const Color(0xFFE5E7EB),
                          alignment: Alignment.center,
                          child: Text(
                            _initialsForUser(user),
                            style: TextStyle(
                              color: const Color(0xFF4B5563),
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : Container(
                        color: const Color(0xFFE5E7EB),
                        alignment: Alignment.center,
                        child: Text(
                          _initialsForUser(user),
                          style: TextStyle(
                            color: const Color(0xFF4B5563),
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
              ),
            ),
            SizedBox(height: 4.h),
            SpecialNameText(
              username: user.username,
              roleTitle: user.roleTitle,
              displayName: displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFF1F2937),
                fontSize: 10.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
            SizedBox(height: 3.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.5.h),
              decoration: BoxDecoration(
                gradient: isOwner
                    ? const LinearGradient(
                        colors: [Color(0xFFFFB74D), Color(0xFFF57C00)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      )
                    : null,
                color: isOwner ? null : const Color(0xFF3B82F6),
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: Text(
                isOwner ? 'Owner' : 'Admin',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 8.5.sp,
                  fontWeight: FontWeight.w500,
                  height: 1.15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 10.h),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: const Color(0xFF6B7280),
                fontSize: 12.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                color: const Color(0xFF111827),
                fontSize: 12.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
            SizedBox(width: 2.w),
            Icon(
              Icons.chevron_right_rounded,
              color: const Color(0xFF9CA3AF),
              size: 17.sp,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = screenHeight * 0.85;
    final double avatarSize = 76.w;
    final double avatarOverlap = 34.w;
    final double minSheetHeight = (screenHeight * 0.62).clamp(
      0.0,
      (maxHeight - avatarOverlap).clamp(0.0, double.infinity),
    );

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (sheetCtx, _) {
        final liveRoom = widget.controller.currentRoom ?? widget.initialRoom;
        final effectiveLevel = _loadingLevel ? liveRoom.level.clamp(1, 10) : _level;
        final badgeUrl = _badgeUrlFor(effectiveLevel);
        final displayId = _formattedRoomId(liveRoom);
        final categoryText = liveRoom.category.trim().isNotEmpty
            ? liveRoom.category.trim()
            : 'Voice';
        final progress =
            (_dailyRoomCap > 0 ? (_dailyTotalExp / _dailyRoomCap) : 0.0)
                .clamp(0.0, 1.0);

        // Host first, then unique admins (permanent rooms only; temporary rooms show Owner only)
        final staff = <_RoomStaffEntry>[
          _RoomStaffEntry(user: liveRoom.host, isOwner: true),
        ];
        if (liveRoom.isPermanent) {
          final seenIds = <int>{liveRoom.host.id};
          for (final admin in liveRoom.admins) {
            if (seenIds.add(admin.id)) {
              staff.add(_RoomStaffEntry(user: admin, isOwner: false));
            }
          }
        }

        final noticeText = liveRoom.announcement.trim().isNotEmpty
            ? liveRoom.announcement.trim()
            : (liveRoom.description.trim().isNotEmpty
                ? liveRoom.description.trim()
                : '-');
        final myId = widget.controller.currentUser?.id?.toString();
        final isHost = widget.controller.isHost ||
            (myId != null && liveRoom.host.id.toString() == myId);

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // White sheet container shifted down so the room avatar overlaps its top edge
              Container(
                margin: EdgeInsets.only(top: avatarOverlap),
                constraints: BoxConstraints(minHeight: minSheetHeight),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(20.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Drag handle
                    Center(
                      child: Container(
                        width: 32.w,
                        height: 3.5.h,
                        margin: EdgeInsets.only(top: 8.h),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD1D5DB),
                          borderRadius: BorderRadius.circular(2.r),
                        ),
                      ),
                    ),
                    // Top-right action buttons (aligned beside overlapping avatar)
                    Padding(
                      padding: EdgeInsets.only(
                        top: 2.h,
                        right: 16.w,
                        left: 16.w + avatarSize + 10.w,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (isHost) ...[
                            _buildTopCircleButton(
                              icon: Icons.settings_outlined,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                Navigator.of(sheetCtx).pop();
                                VoiceRoomSettingsScreen.open(
                                  widget.parentContext,
                                  liveRoom,
                                  widget.controller,
                                );
                              },
                            ),
                            SizedBox(width: 8.w),
                          ],
                          _buildTopCircleButton(
                            icon: Icons.share_outlined,
                            onTap: () => _shareRoom(liveRoom),
                          ),
                          if (!isHost && liveRoom.isPermanent) ...[
                            SizedBox(width: 8.w),
                            _buildFollowPillButton(liveRoom),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: 8.h),
                    // Scrollable body
                    Flexible(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          16.w,
                          2.h,
                          16.w,
                          24.h + bottomSafe,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Name row + Level/Exp Today on the right
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Text(
                                    liveRoom.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: const Color(0xFF111827),
                                      fontSize: 16.sp,
                                      fontWeight: FontWeight.w500,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                if (liveRoom.isPermanent) ...[
                                  SizedBox(width: 10.w),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      Navigator.of(sheetCtx).pop();
                                      widget.onOpenLevelPage(liveRoom);
                                    },
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            CachedNetworkImage(
                                              imageUrl: badgeUrl,
                                              width: 24.w,
                                              height: 24.w,
                                              fit: BoxFit.contain,
                                              fadeInDuration: Duration.zero,
                                              fadeOutDuration: Duration.zero,
                                              placeholder: (_, __) =>
                                                  _buildFallbackLevelBadge(
                                                      effectiveLevel),
                                              errorWidget: (_, __, ___) =>
                                                  _buildFallbackLevelBadge(
                                                      effectiveLevel),
                                            ),
                                            SizedBox(width: 5.w),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      'Exp Today',
                                                      style: TextStyle(
                                                        color: const Color(0xFF9CA3AF),
                                                        fontSize: 9.sp,
                                                        fontWeight: FontWeight.w400,
                                                      ),
                                                    ),
                                                    Icon(
                                                      Icons.chevron_right_rounded,
                                                      size: 11.sp,
                                                      color: const Color(0xFF9CA3AF),
                                                    ),
                                                  ],
                                                ),
                                                Text(
                                                  _loadingLevel
                                                      ? '...'
                                                      : '$_dailyTotalExp',
                                                  style: TextStyle(
                                                    color: const Color(0xFF111827),
                                                    fontSize: 11.sp,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        SizedBox(height: 4.h),
                                        // Thin daily EXP progress bar
                                        SizedBox(
                                          width: 92.w,
                                          height: 3.h,
                                          child: ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(1.5.r),
                                            child: LinearProgressIndicator(
                                              value: progress,
                                              backgroundColor:
                                                  const Color(0xFFE5E7EB),
                                              valueColor:
                                                  const AlwaysStoppedAnimation<
                                                      Color>(Color(0xFFF59E0B)),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            SizedBox(height: 6.h),
                            // Category pill + "Advanced Voice Room" + ID with copy
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6.w,
                              runSpacing: 4.h,
                              children: [
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6.w,
                                    vertical: 2.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF3E0),
                                    borderRadius: BorderRadius.circular(8.r),
                                  ),
                                  child: Text(
                                    categoryText,
                                    style: TextStyle(
                                      color: const Color(0xFFF97316),
                                      fontSize: 9.5.sp,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Text(
                                  'Advanced Voice Room',
                                  style: TextStyle(
                                    color: const Color(0xFF6B7280),
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _copyRoomId(displayId),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'ID:$displayId',
                                        style: TextStyle(
                                          color: const Color(0xFF6B7280),
                                          fontSize: 10.sp,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                      SizedBox(width: 3.w),
                                      Icon(
                                        Icons.copy_rounded,
                                        size: 11.sp,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 10.h),
                            const Divider(
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFF3F4F6),
                            ),
                            SizedBox(height: 8.h),
                            // Members row (Host + Admins horizontal scroll + ">" chevron)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 76.h,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      physics: const BouncingScrollPhysics(),
                                      padding: EdgeInsets.only(
                                        top: 4.h,
                                        left: 2.w,
                                        right: 6.w,
                                      ),
                                      itemCount: staff.length,
                                      separatorBuilder: (_, __) =>
                                          SizedBox(width: 10.w),
                                      itemBuilder: (_, idx) {
                                        final entry = staff[idx];
                                        return _buildMemberCard(
                                          liveRoom: liveRoom,
                                          user: entry.user,
                                          isOwner: entry.isOwner,
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                if (liveRoom.isPermanent)
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      HapticFeedback.lightImpact();
                                      Navigator.of(sheetCtx).pop();
                                      Navigator.of(widget.parentContext).push(
                                        MaterialPageRoute(
                                          builder: (_) => VoiceRoomAdminsScreen(
                                            room: liveRoom,
                                            controller: widget.controller,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        left: 4.w,
                                        top: 8.h,
                                        bottom: 8.h,
                                      ),
                                      child: Icon(
                                        Icons.chevron_right_rounded,
                                        color: const Color(0xFF9CA3AF),
                                        size: 18.sp,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(height: 6.h),
                            const Divider(
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFF3F4F6),
                            ),
                            // Online row
                            _buildStatRow(
                              label: 'Online',
                              value: '${liveRoom.participantCount}',
                              onTap: () {
                                HapticFeedback.lightImpact();
                                Navigator.of(sheetCtx).pop();
                                widget.onOpenMembers(liveRoom);
                              },
                            ),
                            const Divider(
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFF3F4F6),
                            ),
                            if (liveRoom.isPermanent) ...[
                              // Fans row
                              _buildStatRow(
                                label: 'Fans',
                                value: '${liveRoom.fansCount}',
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  Navigator.of(sheetCtx).pop();
                                  widget.onOpenFans(liveRoom);
                                },
                              ),
                              const Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFF3F4F6),
                              ),
                            ],
                            SizedBox(height: 10.h),
                            // Notice section
                            Text(
                              'Notice',
                              style: TextStyle(
                                color: const Color(0xFF6B7280),
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                            SizedBox(height: 6.h),
                            ConstrainedBox(
                              constraints: BoxConstraints(minHeight: 120.h),
                              child: Text(
                                noticeText,
                                style: TextStyle(
                                  color: const Color(0xFF111827),
                                  fontSize: 11.5.sp,
                                  fontWeight: FontWeight.w400,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Overlapping Room Avatar at top-left
              Positioned(
                top: 0,
                left: 16.w,
                child: Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F2937),
                    borderRadius: BorderRadius.circular(16.r),
                    border: Border.all(
                      color: Colors.white,
                      width: 2.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(13.5.r),
                    child: liveRoom.coverUrl.trim().isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: liveRoom.coverUrl.trim(),
                            memCacheWidth: 200,
                            memCacheHeight: 200,
                            fit: BoxFit.cover,
                            fadeInDuration: Duration.zero,
                            fadeOutDuration: Duration.zero,
                            placeholder: (_, __) =>
                                _buildCoverPlaceholder(liveRoom.title),
                            errorWidget: (_, __, ___) =>
                                _buildCoverPlaceholder(liveRoom.title),
                          )
                        : _buildCoverPlaceholder(liveRoom.title),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RoomStaffEntry {
  const _RoomStaffEntry({
    required this.user,
    required this.isOwner,
  });

  final VoiceRoomUser user;
  final bool isOwner;
}
