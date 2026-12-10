import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../models/voice_room.dart';
import '../../services/voice_room_controller.dart';
import '../../widgets/voice_room_gift_sheet.dart';
import '../../widgets/voice_room_profile_card.dart';

class VoiceRoomAdminsScreen extends StatefulWidget {
  final VoiceRoom room;
  final VoiceRoomController controller;

  const VoiceRoomAdminsScreen({
    super.key,
    required this.room,
    required this.controller,
  });

  @override
  State<VoiceRoomAdminsScreen> createState() => _VoiceRoomAdminsScreenState();
}

class _VoiceRoomAdminsScreenState extends State<VoiceRoomAdminsScreen> {
  static const List<int> _adminCapsByLevel = [3, 4, 5, 6, 7, 8, 9, 10, 12, 15];

  bool _loading = true;
  final Set<int> _demotingUserIds = <int>{};

  @override
  void initState() {
    super.initState();
    _refreshAdmins();
  }

  Future<void> _refreshAdmins() async {
    await widget.controller.fetchAdmins(widget.room.id);
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  int _maxAdminsForLevel(int level) {
    final idx = (level - 1).clamp(0, _adminCapsByLevel.length - 1);
    return _adminCapsByLevel[idx];
  }

  String _initialsFor(VoiceRoomUser u) {
    final name = u.fullName.trim();
    if (name.isNotEmpty) return name.characters.first.toUpperCase();
    final uname = u.username.trim();
    if (uname.isNotEmpty) return uname.characters.first.toUpperCase();
    return '?';
  }

  Future<void> _confirmAndDemote(VoiceRoom liveRoom, VoiceRoomUser admin) async {
    if (_demotingUserIds.contains(admin.id)) return;
    HapticFeedback.lightImpact();

    final displayName =
        admin.fullName.trim().isNotEmpty ? admin.fullName.trim() : admin.username;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.r),
        ),
        title: Text(
          'Demote Admin',
          style: TextStyle(
            color: const Color(0xFF111827),
            fontSize: 13.sp,
            fontWeight: FontWeight.w400,
          ),
        ),
        content: Text(
          'Remove $displayName as a room admin?',
          style: TextStyle(
            color: const Color(0xFF4B5563),
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w400,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: const Color(0xFF6B7280),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              'Demote',
              style: TextStyle(
                color: const Color(0xFFEF4444),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _demotingUserIds.add(admin.id));
    final ok = await widget.controller.removeAdmin(liveRoom.id, admin.id);
    if (!mounted) return;
    setState(() => _demotingUserIds.remove(admin.id));

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '$displayName has been demoted.'
              : 'Failed to demote $displayName.',
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openAdminProfile(VoiceRoom liveRoom, VoiceRoomUser admin) {
    HapticFeedback.lightImpact();
    final myId = widget.controller.currentUser?.id?.toString();
    final isMe = myId != null && admin.id.toString() == myId;
    VoiceRoomProfileCard.show(
      context,
      user: admin,
      isRoomOwner: false,
      isRoomAdmin: true,
      isMe: isMe,
      onFlirt: isMe ? null : () => widget.controller.sendFlirt(admin),
      onSendGift: () => VoiceRoomGiftSheet.show(
        context,
        room: liveRoom,
        initialReceiver: admin,
      ),
    );
  }

  Widget _buildAdminAvatar(VoiceRoomUser admin) {
    final size = 34.w;
    final url = admin.avatarUrl.trim();
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, __) => _buildInitialsAvatar(admin, size),
                errorWidget: (_, __, ___) => _buildInitialsAvatar(admin, size),
              )
            : _buildInitialsAvatar(admin, size),
      ),
    );
  }

  Widget _buildInitialsAvatar(VoiceRoomUser admin, double size) {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFFE5E7EB),
      alignment: Alignment.center,
      child: Text(
        _initialsFor(admin),
        style: TextStyle(
          color: const Color(0xFF4B5563),
          fontSize: 12.sp,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }

  Widget _buildCharmFallbackBadge(int charmLevel) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.h),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF472B6), Color(0xFFEC4899)],
        ),
        borderRadius: BorderRadius.circular(6.r),
      ),
      child: Text(
        'Lv.$charmLevel',
        style: TextStyle(
          color: Colors.white,
          fontSize: 7.5.sp,
          fontWeight: FontWeight.w400,
          height: 1.1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final liveRoom = (widget.controller.currentRoom != null &&
                widget.controller.currentRoom!.id == widget.room.id)
            ? widget.controller.currentRoom!
            : widget.room;

        final admins = liveRoom.admins;
        final maxAdmins = _maxAdminsForLevel(liveRoom.level);
        final myId = widget.controller.currentUser?.id?.toString();
        final isOwner = myId != null && liveRoom.host.id.toString() == myId;

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            toolbarHeight: 46.h,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: const Color(0xFF111827),
                size: 16.sp,
              ),
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
              },
            ),
            title: Text(
              'Room Admins',
              style: TextStyle(
                color: const Color(0xFF111827),
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(
                height: 1,
                color: const Color(0xFFF3F4F6),
              ),
            ),
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Admin count header (e.g. Admins 3/3)
              Padding(
                padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 6.h),
                child: Row(
                  children: [
                    Text(
                      'Admins',
                      style: TextStyle(
                        color: const Color(0xFF6B7280),
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    SizedBox(width: 5.w),
                    Text(
                      '${admins.length}/$maxAdmins',
                      style: TextStyle(
                        color: const Color(0xFF111827),
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'Lv.${liveRoom.level} Room',
                      style: TextStyle(
                        color: const Color(0xFF9CA3AF),
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading && admins.isEmpty
                    ? const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : admins.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.admin_panel_settings_outlined,
                                  size: 32.sp,
                                  color: const Color(0xFFD1D5DB),
                                ),
                                SizedBox(height: 6.h),
                                Text(
                                  'No room admins yet',
                                  style: TextStyle(
                                    color: const Color(0xFF6B7280),
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  'Up to $maxAdmins admins for Lv.${liveRoom.level} rooms',
                                  style: TextStyle(
                                    color: const Color(0xFF9CA3AF),
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _refreshAdmins,
                            child: ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: EdgeInsets.symmetric(
                                horizontal: 14.w,
                                vertical: 2.h,
                              ),
                              itemCount: admins.length,
                              separatorBuilder: (_, __) => const Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFF3F4F6),
                              ),
                              itemBuilder: (_, idx) {
                                final admin = admins[idx];
                                final displayName =
                                    admin.fullName.trim().isNotEmpty
                                        ? admin.fullName.trim()
                                        : admin.username;
                                final isDemoting =
                                    _demotingUserIds.contains(admin.id);

                                return Padding(
                                  padding: EdgeInsets.symmetric(vertical: 7.5.h),
                                  child: Row(
                                    children: [
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () =>
                                            _openAdminProfile(liveRoom, admin),
                                        child: _buildAdminAvatar(admin),
                                      ),
                                      SizedBox(width: 9.w),
                                      Expanded(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _openAdminProfile(
                                              liveRoom, admin),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                displayName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color:
                                                      const Color(0xFF111827),
                                                  fontSize: 11.5.sp,
                                                  fontWeight: FontWeight.w400,
                                                ),
                                              ),
                                              SizedBox(height: 2.5.h),
                                              Image.asset(
                                                admin.charmBadgeAsset,
                                                height: 11.h,
                                                cacheHeight: 33,
                                                fit: BoxFit.contain,
                                                errorBuilder: (_, __, ___) =>
                                                    _buildCharmFallbackBadge(
                                                        admin.charmLevel),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (isOwner) ...[
                                        SizedBox(width: 8.w),
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: isDemoting
                                              ? null
                                              : () => _confirmAndDemote(
                                                  liveRoom, admin),
                                          child: Container(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 10.w,
                                              vertical: 4.h,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFFF1F2),
                                              borderRadius:
                                                  BorderRadius.circular(14.r),
                                              border: Border.all(
                                                color: const Color(0xFFFECACA),
                                                width: 0.8,
                                              ),
                                            ),
                                            child: isDemoting
                                                ? SizedBox(
                                                    width: 10.w,
                                                    height: 10.w,
                                                    child:
                                                        const CircularProgressIndicator(
                                                      strokeWidth: 1.6,
                                                      color: Color(0xFFEF4444),
                                                    ),
                                                  )
                                                : Text(
                                                    'Demote',
                                                    style: TextStyle(
                                                      color: const Color(
                                                          0xFFEF4444),
                                                      fontSize: 10.sp,
                                                      fontWeight:
                                                          FontWeight.w400,
                                                      height: 1.1,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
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
