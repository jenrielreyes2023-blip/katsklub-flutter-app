import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../services/feed_service.dart';
import '../../services/voice_room_controller.dart';
import '../../widgets/special_name_text.dart';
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

  void _openAddAdminSheet(VoiceRoom liveRoom, int maxAdmins) {
    HapticFeedback.lightImpact();
    if (liveRoom.admins.length >= maxAdmins) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Maximum limit of $maxAdmins admins reached for Lv.${liveRoom.level} rooms.',
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      barrierColor: const Color(0x8A000000),
      elevation: 0,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (sheetCtx) => _AddRoomAdminSheet(
        room: liveRoom,
        controller: widget.controller,
        maxAdmins: maxAdmins,
        parentContext: context,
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
            actions: [
              if (isOwner)
                Padding(
                  padding: EdgeInsets.only(right: 12.w),
                  child: Center(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _openAddAdminSheet(liveRoom, maxAdmins),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10.w,
                          vertical: 4.5.h,
                        ),
                        decoration: BoxDecoration(
                          color: admins.length >= maxAdmins
                              ? const Color(0xFFF3F4F6)
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(14.r),
                          border: Border.all(
                            color: admins.length >= maxAdmins
                                ? const Color(0xFFE5E7EB)
                                : const Color(0xFFBFDBFE),
                            width: 0.8,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_rounded,
                              size: 13.sp,
                              color: admins.length >= maxAdmins
                                  ? const Color(0xFF9CA3AF)
                                  : const Color(0xFF2563EB),
                            ),
                            SizedBox(width: 2.w),
                            Text(
                              'Add',
                              style: TextStyle(
                                color: admins.length >= maxAdmins
                                    ? const Color(0xFF9CA3AF)
                                    : const Color(0xFF2563EB),
                                fontSize: 10.5.sp,
                                fontWeight: FontWeight.w500,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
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
                                if (isOwner) ...[
                                  SizedBox(height: 14.h),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () =>
                                        _openAddAdminSheet(liveRoom, maxAdmins),
                                    child: Container(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 16.w,
                                        vertical: 7.h,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF2563EB),
                                        borderRadius:
                                            BorderRadius.circular(18.r),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.person_add_alt_1_rounded,
                                            size: 13.sp,
                                            color: Colors.white,
                                          ),
                                          SizedBox(width: 5.w),
                                          Text(
                                            'Add Admin',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.sp,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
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
                                              SpecialNameText(
                                                username: admin.username,
                                                displayName: displayName,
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

class _AdminCandidate {
  const _AdminCandidate({
    required this.id,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
  });

  final int id;
  final String username;
  final String fullName;
  final String avatarUrl;

  String get displayName =>
      fullName.trim().isNotEmpty ? fullName.trim() : username;
}

class _AddRoomAdminSheet extends StatefulWidget {
  const _AddRoomAdminSheet({
    required this.room,
    required this.controller,
    required this.maxAdmins,
    required this.parentContext,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;
  final int maxAdmins;
  final BuildContext parentContext;

  @override
  State<_AddRoomAdminSheet> createState() => _AddRoomAdminSheetState();
}

class _AddRoomAdminSheetState extends State<_AddRoomAdminSheet> {
  final TextEditingController _searchController = TextEditingController();
  final FeedService _feedService = FeedService();

  int _selectedTab = 0; // 0: Friends, 1: In Room
  List<_AdminCandidate> _friendCandidates = [];
  bool _loadingFriends = true;

  List<_AdminCandidate> _searchResults = [];
  bool _isSearching = false;
  Timer? _debounce;
  int? _addingUserId;
  bool _addingByIdentifier = false;

  @override
  void initState() {
    super.initState();
    _loadFriends();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  VoiceRoom get _liveRoom {
    final current = widget.controller.currentRoom;
    if (current != null && current.id == widget.room.id) {
      return current;
    }
    return widget.room;
  }

  List<_AdminCandidate> _buildInRoomCandidates(VoiceRoom room) {
    final hostId = room.host.id;
    final seen = <int>{hostId};
    final result = <_AdminCandidate>[];

    for (final seat in room.seats) {
      final u = seat.user;
      if (u != null && seen.add(u.id)) {
        result.add(
          _AdminCandidate(
            id: u.id,
            username: u.username,
            fullName: u.fullName,
            avatarUrl: u.avatarUrl,
          ),
        );
      }
    }

    for (final u in widget.controller.audienceMembers) {
      if (seen.add(u.id)) {
        result.add(
          _AdminCandidate(
            id: u.id,
            username: u.username,
            fullName: u.fullName,
            avatarUrl: u.avatarUrl,
          ),
        );
      }
    }

    return result;
  }

  _AdminCandidate? _fromUser(User u, int hostId) {
    final uid = int.tryParse(u.id?.toString() ?? '');
    if (uid == null || uid == hostId) return null;
    return _AdminCandidate(
      id: uid,
      username: u.username ?? '',
      fullName: u.fullName ?? u.username ?? '',
      avatarUrl: u.avatarUrl ?? '',
    );
  }

  Future<void> _loadFriends() async {
    setState(() => _loadingFriends = true);
    try {
      final users = await _feedService.loadFriends();
      final hostId = _liveRoom.host.id;
      final mapped = <_AdminCandidate>[];
      final seen = <int>{};
      for (final u in users) {
        final c = _fromUser(u, hostId);
        if (c != null && seen.add(c.id)) {
          mapped.add(c);
        }
      }
      if (mounted) {
        setState(() {
          _friendCandidates = mapped;
          _loadingFriends = false;
        });
      }
      return;
    } catch (e) {
      debugPrint('[AddRoomAdminSheet] Error loading friends: $e');
    }
    if (mounted) {
      setState(() => _loadingFriends = false);
    }
  }

  void _onSearchChanged(String raw) {
    _debounce?.cancel();
    final query = raw.trim();
    if (query.isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    setState(() => _isSearching = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final users = await _feedService.searchUsers(query);
        final hostId = _liveRoom.host.id;
        final mapped = <_AdminCandidate>[];
        final seen = <int>{};
        for (final u in users) {
          final c = _fromUser(u, hostId);
          if (c != null && seen.add(c.id)) {
            mapped.add(c);
          }
        }
        if (mounted && _searchController.text.trim() == query) {
          setState(() {
            _searchResults = mapped;
            _isSearching = false;
          });
        }
      } catch (e) {
        debugPrint('[AddRoomAdminSheet] Search error: $e');
        if (mounted) {
          setState(() => _isSearching = false);
        }
      }
    });
  }

  void _showFeedback(String message, {bool isError = false}) {
    final targetCtx =
        widget.parentContext.mounted ? widget.parentContext : context;
    ScaffoldMessenger.of(targetCtx).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? const Color(0xFFEF4444) : const Color(0xFF10B981),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _addCandidate(_AdminCandidate candidate) async {
    if (_addingUserId != null || _addingByIdentifier) return;
    HapticFeedback.lightImpact();

    setState(() => _addingUserId = candidate.id);
    final res = await widget.controller.addAdmin(
      _liveRoom.id,
      targetUserId: candidate.id,
    );
    if (!mounted) return;
    setState(() => _addingUserId = null);

    if (res['ok'] == true) {
      HapticFeedback.mediumImpact();
      final msg = res['message']?.toString() ??
          '${candidate.displayName} is now a room admin.';
      _showFeedback(msg);
      if (_liveRoom.admins.length >= widget.maxAdmins && mounted) {
        Navigator.of(context).pop();
      }
    } else {
      _showFeedback(
        res['error']?.toString() ?? 'Could not add admin.',
        isError: true,
      );
    }
  }

  Future<void> _addByIdentifier(String identifier) async {
    final clean = identifier.trim();
    if (clean.isEmpty || _addingUserId != null || _addingByIdentifier) return;
    HapticFeedback.lightImpact();

    setState(() => _addingByIdentifier = true);
    final res = await widget.controller.addAdmin(
      _liveRoom.id,
      identifier: clean,
    );
    if (!mounted) return;
    setState(() => _addingByIdentifier = false);

    if (res['ok'] == true) {
      HapticFeedback.mediumImpact();
      _showFeedback(
        res['message']?.toString() ?? 'Added room admin.',
      );
      if (_liveRoom.admins.length >= widget.maxAdmins && mounted) {
        Navigator.of(context).pop();
      }
    } else {
      _showFeedback(
        res['error']?.toString() ?? 'User not found or cannot be added.',
        isError: true,
      );
    }
  }

  String _initialsFor(_AdminCandidate c) {
    final name = c.displayName.trim();
    if (name.isNotEmpty) return name.characters.first.toUpperCase();
    return '?';
  }

  Widget _buildCandidateAvatar(_AdminCandidate c) {
    final size = 34.w;
    final url = c.avatarUrl.trim();
    Widget fallback() => Container(
          width: size,
          height: size,
          color: const Color(0xFFE5E7EB),
          alignment: Alignment.center,
          child: Text(
            _initialsFor(c),
            style: TextStyle(
              color: const Color(0xFF4B5563),
              fontSize: 12.sp,
              fontWeight: FontWeight.w400,
            ),
          ),
        );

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
                placeholder: (_, __) => fallback(),
                errorWidget: (_, __, ___) => fallback(),
              )
            : fallback(),
      ),
    );
  }

  Widget _buildTabPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF111827) : const Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(14.r),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF4B5563),
            fontSize: 10.5.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildCandidateRow(
    _AdminCandidate candidate, {
    required bool isAlreadyAdmin,
    required bool isCapReached,
  }) {
    final isAdding = _addingUserId == candidate.id;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 7.5.h),
      child: Row(
        children: [
          _buildCandidateAvatar(candidate),
          SizedBox(width: 9.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SpecialNameText(
                  username: candidate.username,
                  displayName: candidate.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFF111827),
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (candidate.username.trim().isNotEmpty) ...[
                  SizedBox(height: 1.5.h),
                  Text(
                    '@${candidate.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFF9CA3AF),
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(width: 8.w),
          if (isAlreadyAdmin)
            Container(
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.5.h),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(14.r),
              ),
              child: Text(
                'Admin',
                style: TextStyle(
                  color: const Color(0xFF9CA3AF),
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w400,
                ),
              ),
            )
          else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: (isAdding || isCapReached)
                  ? null
                  : () => _addCandidate(candidate),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 5.h),
                decoration: BoxDecoration(
                  color: isCapReached
                      ? const Color(0xFFF3F4F6)
                      : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(14.r),
                  border: Border.all(
                    color: isCapReached
                        ? const Color(0xFFE5E7EB)
                        : const Color(0xFFBFDBFE),
                    width: 0.8,
                  ),
                ),
                child: isAdding
                    ? SizedBox(
                        width: 11.w,
                        height: 11.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: Color(0xFF2563EB),
                        ),
                      )
                    : Text(
                        'Add',
                        style: TextStyle(
                          color: isCapReached
                              ? const Color(0xFF9CA3AF)
                              : const Color(0xFF2563EB),
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.72;

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final liveRoom = _liveRoom;
        final adminIds = liveRoom.admins.map((a) => a.id).toSet();
        final isCapReached = liveRoom.admins.length >= widget.maxAdmins;
        final query = _searchController.text.trim();
        final isSearchMode = query.isNotEmpty;

        final inRoomCandidates = _buildInRoomCandidates(liveRoom);
        final activeList = isSearchMode
            ? _searchResults
            : (_selectedTab == 0 ? _friendCandidates : inRoomCandidates);
        final isLoading = isSearchMode
            ? _isSearching
            : (_selectedTab == 0 && _loadingFriends);

        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 12.h, 10.w, 8.h),
                    child: Row(
                      children: [
                        Text(
                          'Add Room Admin',
                          style: TextStyle(
                            color: const Color(0xFF111827),
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        SizedBox(width: 6.w),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 7.w,
                            vertical: 2.h,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(10.r),
                          ),
                          child: Text(
                            '${liveRoom.admins.length}/${widget.maxAdmins}',
                            style: TextStyle(
                              color: const Color(0xFF4B5563),
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints(
                            minWidth: 30.w,
                            minHeight: 30.w,
                          ),
                          icon: Icon(
                            Icons.close_rounded,
                            color: const Color(0xFF6B7280),
                            size: 18.sp,
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),

                  // Search field
                  Padding(
                    padding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 10.h),
                    child: Container(
                      height: 36.h,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: _onSearchChanged,
                        onSubmitted: (val) {
                          if (val.trim().isNotEmpty &&
                              _searchResults.isEmpty &&
                              !_isSearching) {
                            _addByIdentifier(val);
                          }
                        },
                        style: TextStyle(
                          color: const Color(0xFF111827),
                          fontSize: 11.5.sp,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search username or user ID...',
                          hintStyle: TextStyle(
                            color: const Color(0xFF9CA3AF),
                            fontSize: 11.sp,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: const Color(0xFF9CA3AF),
                            size: 16.sp,
                          ),
                          suffixIcon: isSearchMode
                              ? GestureDetector(
                                  onTap: () {
                                    _searchController.clear();
                                    _onSearchChanged('');
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: const Color(0xFF9CA3AF),
                                    size: 15.sp,
                                  ),
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 9.h),
                        ),
                      ),
                    ),
                  ),

                  // Tabs (hidden while actively searching)
                  if (!isSearchMode)
                    Padding(
                      padding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 8.h),
                      child: Row(
                        children: [
                          _buildTabPill(
                            label: _loadingFriends
                                ? 'Friends'
                                : 'Friends (${_friendCandidates.length})',
                            selected: _selectedTab == 0,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedTab = 0);
                            },
                          ),
                          SizedBox(width: 8.w),
                          _buildTabPill(
                            label: 'In Room (${inRoomCandidates.length})',
                            selected: _selectedTab == 1,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedTab = 1);
                            },
                          ),
                        ],
                      ),
                    ),

                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFF3F4F6),
                  ),

                  // List body
                  Flexible(
                    child: isLoading
                        ? Padding(
                            padding: EdgeInsets.symmetric(vertical: 32.h),
                            child: const Center(
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          )
                        : activeList.isEmpty
                            ? Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: 26.h,
                                  horizontal: 18.w,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isSearchMode
                                          ? 'No matching users found'
                                          : (_selectedTab == 0
                                              ? 'No friends found yet'
                                              : 'No other users currently in this room'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: const Color(0xFF6B7280),
                                        fontSize: 11.5.sp,
                                      ),
                                    ),
                                    if (isSearchMode && !isCapReached) ...[
                                      SizedBox(height: 10.h),
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: _addingByIdentifier
                                            ? null
                                            : () => _addByIdentifier(query),
                                        child: Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 14.w,
                                            vertical: 6.h,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEFF6FF),
                                            borderRadius:
                                                BorderRadius.circular(14.r),
                                            border: Border.all(
                                              color: const Color(0xFFBFDBFE),
                                              width: 0.8,
                                            ),
                                          ),
                                          child: _addingByIdentifier
                                              ? SizedBox(
                                                  width: 12.w,
                                                  height: 12.w,
                                                  child:
                                                      const CircularProgressIndicator(
                                                    strokeWidth: 1.6,
                                                    color: Color(0xFF2563EB),
                                                  ),
                                                )
                                              : Text(
                                                  'Add "$query" by ID / Username',
                                                  style: TextStyle(
                                                    color: const Color(
                                                        0xFF2563EB),
                                                    fontSize: 10.5.sp,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14.w,
                                  vertical: 4.h,
                                ),
                                itemCount: activeList.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: Color(0xFFF3F4F6),
                                ),
                                itemBuilder: (_, idx) {
                                  final candidate = activeList[idx];
                                  return _buildCandidateRow(
                                    candidate,
                                    isAlreadyAdmin:
                                        adminIds.contains(candidate.id),
                                    isCapReached: isCapReached,
                                  );
                                },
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
