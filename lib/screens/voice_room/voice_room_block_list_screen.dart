import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../models/voice_room.dart';
import '../../services/voice_room_controller.dart';
import '../../widgets/special_name_text.dart';

class VoiceRoomBlockListScreen extends StatefulWidget {
  const VoiceRoomBlockListScreen({
    super.key,
    required this.room,
    required this.controller,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;

  @override
  State<VoiceRoomBlockListScreen> createState() =>
      _VoiceRoomBlockListScreenState();
}

class _VoiceRoomBlockListScreenState extends State<VoiceRoomBlockListScreen> {
  bool _loading = true;
  List<VoiceRoomUser> _blockedUsers = <VoiceRoomUser>[];
  final Set<int> _unblockingIds = <int>{};

  @override
  void initState() {
    super.initState();
    _loadBlockedUsers();
  }

  Future<void> _loadBlockedUsers() async {
    final list = await widget.controller.fetchBlockedUsers(widget.room.id);
    if (!mounted) return;
    setState(() {
      _blockedUsers = list;
      _loading = false;
    });
  }

  Future<void> _unblock(VoiceRoomUser user) async {
    if (_unblockingIds.contains(user.id)) return;
    HapticFeedback.lightImpact();
    setState(() => _unblockingIds.add(user.id));

    final ok = await widget.controller.unblockUser(widget.room.id, user.id);
    if (!mounted) return;

    setState(() {
      _unblockingIds.remove(user.id);
      if (ok) {
        _blockedUsers.removeWhere((u) => u.id == user.id);
      }
    });

    final name =
        user.fullName.trim().isNotEmpty ? user.fullName.trim() : user.username;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? 'Unblocked $name' : 'Failed to unblock $name'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _initialsFor(VoiceRoomUser u) {
    final name = u.fullName.trim();
    if (name.isNotEmpty) return name.characters.first.toUpperCase();
    final uname = u.username.trim();
    if (uname.isNotEmpty) return uname.characters.first.toUpperCase();
    return '?';
  }

  @override
  Widget build(BuildContext context) {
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
          'Block List',
          style: TextStyle(
            color: const Color(0xFF111827),
            fontSize: 14.sp,
            fontWeight: FontWeight.w500,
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
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : _blockedUsers.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.block_rounded,
                        size: 36.sp,
                        color: const Color(0xFFD1D5DB),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        'No blocked users',
                        style: TextStyle(
                          color: const Color(0xFF6B7280),
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      SizedBox(height: 3.h),
                      Text(
                        'Blocked users cannot enter this room or take a seat',
                        style: TextStyle(
                          color: const Color(0xFF9CA3AF),
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadBlockedUsers,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: EdgeInsets.symmetric(
                      horizontal: 16.w,
                      vertical: 6.h,
                    ),
                    itemCount: _blockedUsers.length,
                    separatorBuilder: (_, __) => const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFF3F4F6),
                    ),
                    itemBuilder: (_, idx) {
                      final user = _blockedUsers[idx];
                      final displayName = user.fullName.trim().isNotEmpty
                          ? user.fullName.trim()
                          : user.username;
                      final isUnblocking = _unblockingIds.contains(user.id);

                      return Padding(
                        padding: EdgeInsets.symmetric(vertical: 9.h),
                        child: Row(
                          children: [
                            ClipOval(
                              child: SizedBox(
                                width: 38.w,
                                height: 38.w,
                                child: user.avatarUrl.trim().isNotEmpty
                                    ? CachedNetworkImage(
                                        imageUrl: user.avatarUrl.trim(),
                                        fit: BoxFit.cover,
                                        placeholder: (_, __) =>
                                            _initialsBox(user),
                                        errorWidget: (_, __, ___) =>
                                            _initialsBox(user),
                                      )
                                    : _initialsBox(user),
                              ),
                            ),
                            SizedBox(width: 10.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SpecialNameText(
                                    username: user.username,
                                    displayName: displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: const Color(0xFF111827),
                                      fontSize: 12.5.sp,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                  if (user.username.isNotEmpty)
                                    Text(
                                      '@${user.username}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: const Color(0xFF9CA3AF),
                                        fontSize: 10.5.sp,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(width: 8.w),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: isUnblocking ? null : () => _unblock(user),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 12.w,
                                  vertical: 5.h,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF3F4F6),
                                  borderRadius: BorderRadius.circular(14.r),
                                ),
                                child: isUnblocking
                                    ? SizedBox(
                                        width: 11.w,
                                        height: 11.w,
                                        child: const CircularProgressIndicator(
                                          strokeWidth: 1.6,
                                          color: Color(0xFF6B7280),
                                        ),
                                      )
                                    : Text(
                                        'Unblock',
                                        style: TextStyle(
                                          color: const Color(0xFF374151),
                                          fontSize: 11.sp,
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
    );
  }

  Widget _initialsBox(VoiceRoomUser user) {
    return Container(
      color: const Color(0xFFE5E7EB),
      alignment: Alignment.center,
      child: Text(
        _initialsFor(user),
        style: TextStyle(
          color: const Color(0xFF4B5563),
          fontSize: 13.sp,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }
}
