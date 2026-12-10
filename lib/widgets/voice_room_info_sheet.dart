import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import '../config/api_config.dart';
import '../models/voice_room.dart';
import '../services/auth_service.dart';
import '../services/voice_room_controller.dart';
import 'user_avatar_with_frame.dart';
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
  });

  final BuildContext parentContext;
  final VoiceRoom initialRoom;
  final VoiceRoomController controller;
  final void Function(VoiceRoom liveRoom) onOpenOptions;
  final void Function(VoiceRoom liveRoom) onOpenMembers;
  final void Function(VoiceRoom liveRoom) onOpenFans;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
    required void Function(VoiceRoom liveRoom) onOpenOptions,
    required void Function(VoiceRoom liveRoom) onOpenMembers,
    required void Function(VoiceRoom liveRoom) onOpenFans,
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
      ),
    );
  }

  @override
  State<VoiceRoomInfoSheet> createState() => _VoiceRoomInfoSheetState();
}

class _VoiceRoomInfoSheetState extends State<VoiceRoomInfoSheet> {
  static const int _kDefaultDailyRoomCap = 55000;

  bool _loadingLevel = true;
  late int _level;
  int _dailyTotalExp = 0;
  int _dailyRoomCap = _kDefaultDailyRoomCap;

  @override
  void initState() {
    super.initState();
    _level = widget.initialRoom.level.clamp(1, 10);
    _fetchDailyLevelStats();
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

  void _copyRoomCode(String code) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: code));
    ScaffoldMessenger.of(widget.parentContext).showSnackBar(
      SnackBar(
        content: Text('Room ID $code copied!'),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _shareRoom(VoiceRoom liveRoom) {
    HapticFeedback.lightImpact();
    final roomCode =
        liveRoom.roomCode.isNotEmpty ? liveRoom.roomCode : liveRoom.id.toString();
    Share.share(
      'Join "${liveRoom.title}" on KatsKlub Voice Room! Room ID: $roomCode',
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
          fontSize: 36.sp,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildFallbackLevelBadge(int level) {
    return Container(
      width: 38.w,
      height: 38.w,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF38BDF8), Color(0xFF2563EB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(10.r),
      ),
      alignment: Alignment.center,
      child: Text(
        'Lv.$level',
        style: TextStyle(
          color: Colors.white,
          fontSize: 10.sp,
          fontWeight: FontWeight.w800,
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
        width: 36.w,
        height: 36.w,
        decoration: const BoxDecoration(
          color: Color(0xFFF3F4F6),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 19.sp,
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
        width: 68.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UserAvatarWithFrame(
              avatarUrl: user.avatarUrl,
              avatarFrame: user.avatarFrame,
              radius: 28.r,
              preserveLayoutFootprint: true,
              initials: _initialsForUser(user),
            ),
            SizedBox(height: 6.h),
            Text(
              displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFF1F2937),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 4.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
              decoration: BoxDecoration(
                gradient: isOwner
                    ? const LinearGradient(
                        colors: [Color(0xFFFFB74D), Color(0xFFF57C00)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      )
                    : null,
                color: isOwner ? null : const Color(0xFF3B82F6),
                borderRadius: BorderRadius.circular(10.r),
              ),
              child: Text(
                isOwner ? 'Owner' : 'Admin',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 9.5.sp,
                  fontWeight: FontWeight.w700,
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
        padding: EdgeInsets.symmetric(vertical: 14.h),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: const Color(0xFF6B7280),
                fontSize: 14.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            Text(
              value,
              style: TextStyle(
                color: const Color(0xFF111827),
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(width: 4.w),
            Icon(
              Icons.chevron_right_rounded,
              color: const Color(0xFF9CA3AF),
              size: 20.sp,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    final double avatarSize = 96.w;
    final double avatarOverlap = 44.w;

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (sheetCtx, _) {
        final liveRoom = widget.controller.currentRoom ?? widget.initialRoom;
        final effectiveLevel = _loadingLevel ? liveRoom.level.clamp(1, 10) : _level;
        final badgeUrl = _badgeUrlFor(effectiveLevel);
        final displayCode = liveRoom.roomCode.isNotEmpty
            ? liveRoom.roomCode
            : liveRoom.id.toString();
        final categoryText = liveRoom.category.trim().isNotEmpty
            ? liveRoom.category.trim()
            : 'Voice';
        final progress =
            (_dailyRoomCap > 0 ? (_dailyTotalExp / _dailyRoomCap) : 0.0)
                .clamp(0.0, 1.0);

        // Host first, then unique admins
        final staff = <_RoomStaffEntry>[
          _RoomStaffEntry(user: liveRoom.host, isOwner: true),
        ];
        final seenIds = <int>{liveRoom.host.id};
        for (final admin in liveRoom.admins) {
          if (seenIds.add(admin.id)) {
            staff.add(_RoomStaffEntry(user: admin, isOwner: false));
          }
        }

        final noticeText = liveRoom.description.trim().isNotEmpty
            ? liveRoom.description.trim()
            : '-';

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // White sheet container shifted down so the room avatar overlaps its top edge
              Container(
                margin: EdgeInsets.only(top: avatarOverlap),
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(24.r),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Drag handle
                    Center(
                      child: Container(
                        width: 36.w,
                        height: 4.h,
                        margin: EdgeInsets.only(top: 10.h),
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
                        left: 20.w + avatarSize + 12.w,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _buildTopCircleButton(
                            icon: Icons.settings_outlined,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              Navigator.of(sheetCtx).pop();
                              widget.onOpenOptions(liveRoom);
                            },
                          ),
                          SizedBox(width: 10.w),
                          _buildTopCircleButton(
                            icon: Icons.share_outlined,
                            onTap: () => _shareRoom(liveRoom),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 14.h),
                    // Scrollable body
                    Flexible(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          20.w,
                          4.h,
                          20.w,
                          20.h + bottomSafe,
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
                                      fontSize: 22.sp,
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                SizedBox(width: 12.w),
                                Column(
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
                                          width: 40.w,
                                          height: 40.w,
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
                                        SizedBox(width: 6.w),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Exp Today',
                                              style: TextStyle(
                                                color: const Color(0xFF9CA3AF),
                                                fontSize: 10.sp,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            SizedBox(height: 1.h),
                                            Text(
                                              _loadingLevel
                                                  ? '...'
                                                  : '$_dailyTotalExp',
                                              style: TextStyle(
                                                color: const Color(0xFF111827),
                                                fontSize: 13.sp,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    SizedBox(height: 5.h),
                                    // Thin daily EXP progress bar
                                    SizedBox(
                                      width: 112.w,
                                      height: 4.h,
                                      child: ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(2.r),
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
                              ],
                            ),
                            SizedBox(height: 10.h),
                            // Category pill + "Advanced Voice Room" + ID with copy
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8.w,
                              runSpacing: 6.h,
                              children: [
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8.w,
                                    vertical: 3.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFF3E0),
                                    borderRadius: BorderRadius.circular(10.r),
                                  ),
                                  child: Text(
                                    categoryText,
                                    style: TextStyle(
                                      color: const Color(0xFFF97316),
                                      fontSize: 11.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  'Advanced Voice Room',
                                  style: TextStyle(
                                    color: const Color(0xFF6B7280),
                                    fontSize: 12.sp,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _copyRoomCode(displayCode),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'ID: $displayCode',
                                        style: TextStyle(
                                          color: const Color(0xFF6B7280),
                                          fontSize: 12.sp,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      SizedBox(width: 4.w),
                                      Icon(
                                        Icons.copy_rounded,
                                        size: 13.sp,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 16.h),
                            const Divider(
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFF3F4F6),
                            ),
                            SizedBox(height: 12.h),
                            // Members row (Host + Admins horizontal scroll + ">" chevron)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 112.h,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      physics: const BouncingScrollPhysics(),
                                      padding: EdgeInsets.only(
                                        top: 8.h,
                                        left: 4.w,
                                        right: 8.w,
                                      ),
                                      itemCount: staff.length,
                                      separatorBuilder: (_, __) =>
                                          SizedBox(width: 12.w),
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
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    Navigator.of(sheetCtx).pop();
                                    widget.onOpenMembers(liveRoom);
                                  },
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      left: 6.w,
                                      top: 10.h,
                                      bottom: 10.h,
                                    ),
                                    child: Icon(
                                      Icons.chevron_right_rounded,
                                      color: const Color(0xFF9CA3AF),
                                      size: 22.sp,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: 8.h),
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
                            SizedBox(height: 14.h),
                            // Notice section
                            Text(
                              'Notice',
                              style: TextStyle(
                                color: const Color(0xFF6B7280),
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            SizedBox(height: 8.h),
                            Text(
                              noticeText,
                              style: TextStyle(
                                color: const Color(0xFF111827),
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w400,
                                height: 1.45,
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
                left: 20.w,
                child: Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F2937),
                    borderRadius: BorderRadius.circular(20.r),
                    border: Border.all(
                      color: Colors.white,
                      width: 3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(17.r),
                    child: liveRoom.coverUrl.trim().isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: liveRoom.coverUrl.trim(),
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
