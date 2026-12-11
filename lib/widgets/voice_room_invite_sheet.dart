import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:share_plus/share_plus.dart';

import '../models/user.dart';
import '../models/voice_room.dart';
import '../services/auth_service.dart';
import '../services/feed_service.dart';
import '../services/voice_room_controller.dart';
import 'user_avatar_with_frame.dart';
import 'voice_room_chat_toast.dart';

/// WePlay-style expandable Invite Friends bottom sheet for Voice Rooms.
class VoiceRoomInviteFriendsSheet extends StatefulWidget {
  const VoiceRoomInviteFriendsSheet({
    super.key,
    required this.room,
    required this.controller,
    required this.roomCode,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;
  final String roomCode;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
    String? roomCode,
  }) {
    final effectiveCode = (roomCode != null && roomCode.trim().isNotEmpty)
        ? roomCode.trim()
        : (room.roomCode.isNotEmpty ? room.roomCode : room.id.toString());

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      useSafeArea: false,
      builder: (_) => VoiceRoomInviteFriendsSheet(
        room: room,
        controller: controller,
        roomCode: effectiveCode,
      ),
    );
  }

  @override
  State<VoiceRoomInviteFriendsSheet> createState() =>
      _VoiceRoomInviteFriendsSheetState();
}

class _VoiceRoomInviteFriendsSheetState
    extends State<VoiceRoomInviteFriendsSheet> {
  static const double _initialSize = 0.58;
  static const double _minSize = 0.30;
  static const double _maxSize = 0.92;

  // Keep per-room invited users in memory during the session so reopening the
  // sheet doesn't allow spamming the same user in the same room.
  static final Map<int, Set<String>> _invitedByRoom = {};

  static const String _forwardArrowSvg =
      '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M14 5L21 12L14 19V14.5C9.2 14.5 5.8 16.1 3 19.5C4.1 14.2 7.2 9.8 14 9.2V5Z" '
      'stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>'
      '</svg>';

  static const String _facebookSvg =
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M13.5 21V13.2H16.1L16.5 10.2H13.5V8.3C13.5 7.4 13.8 6.8 15 6.8H16.6V4.1C16.3 4.1 15.3 4 14.2 4C11.8 4 10.2 5.4 10.2 8V10.2H7.6V13.2H10.2V21H13.5Z" fill="white"/>'
      '</svg>';

  static const String _lineBubbleSvg =
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">'
      '<path d="M20.5 10.7C20.5 6.8 16.7 3.7 12 3.7C7.3 3.7 3.5 6.8 3.5 10.7C3.5 14.1 6.5 17 10.6 17.6C10.9 17.7 11.3 17.8 11.4 18.1C11.5 18.4 11.5 18.8 11.4 19.1L11.2 20.1C11.1 20.4 10.9 21.1 12.1 20.6C13.3 20.1 18.4 16.9 20 14.3C20.4 13.2 20.5 12 20.5 10.7Z" fill="white"/>'
      '</svg>';

  final FeedService _feedService = FeedService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();

  List<User> _friends = const [];
  List<User> _searchResults = const [];
  bool _isLoadingFriends = true;
  bool _isSearching = false;
  bool _isDismissing = false;
  String _searchQuery = '';
  int _searchRequestSeq = 0;
  Timer? _searchDebounce;

  final Set<String> _sendingKeys = <String>{};
  late final Set<String> _invitedKeys;

  String get _inviteText =>
      'Join "${widget.room.title}" on KatsKlub Voice Room! Room ID: ${widget.roomCode}';

  @override
  void initState() {
    super.initState();
    _invitedKeys = _invitedByRoom.putIfAbsent(widget.room.id, () => <String>{});
    _searchFocusNode.addListener(_handleSearchFocusChange);
    _loadRecentContacts();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchFocusNode.removeListener(_handleSearchFocusChange);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _sheetController.dispose();
    super.dispose();
  }

  void _handleSearchFocusChange() {
    if (_searchFocusNode.hasFocus && _sheetController.isAttached) {
      if (_sheetController.size < 0.85) {
        _sheetController.animateTo(
          _maxSize,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  ({Set<String> ids, Set<String> usernames}) _buildExcludedUsers() {
    final ids = <String>{};
    final usernames = <String>{};

    void addId(Object? rawId) {
      final clean = rawId?.toString().trim() ?? '';
      if (clean.isNotEmpty) ids.add(clean);
    }

    void addUsername(String? rawUsername) {
      final clean = (rawUsername ?? '').trim().toLowerCase();
      if (clean.isNotEmpty) usernames.add(clean);
    }

    final authUser = AuthService().currentUser;
    addId(authUser?.id);
    addUsername(authUser?.username);

    final ctrlUser = widget.controller.currentUser;
    addId(ctrlUser?.id);
    addUsername(ctrlUser?.username);

    final liveRoom = widget.controller.currentRoom ?? widget.room;
    if (widget.controller.isHostInRoom != false) {
      addId(liveRoom.host.id);
      addUsername(liveRoom.host.username);
    }

    for (final seat in liveRoom.seats) {
      final u = seat.user;
      if (u != null) {
        addId(u.id);
        addUsername(u.username);
      }
    }

    for (final member in widget.controller.audienceMembers) {
      addId(member.id);
      addUsername(member.username);
    }

    return (ids: ids, usernames: usernames);
  }

  List<User> _filterEligibleUsers(List<User> rawUsers) {
    final excluded = _buildExcludedUsers();
    final seen = <String>{};
    final filtered = <User>[];

    for (final user in rawUsers) {
      final id = (user.id ?? '').trim();
      final uname = (user.username ?? '').trim().toLowerCase();
      if (id.isNotEmpty && excluded.ids.contains(id)) continue;
      if (uname.isNotEmpty && excluded.usernames.contains(uname)) continue;

      final dedupKey = id.isNotEmpty ? 'id:$id' : 'u:$uname';
      if (dedupKey == 'u:' || !seen.add(dedupKey)) continue;
      filtered.add(user);
    }
    return filtered;
  }

  String _userKey(User user) {
    final id = (user.id ?? '').trim();
    if (id.isNotEmpty) return 'id:$id';
    return 'u:${(user.username ?? '').trim().toLowerCase()}';
  }

  Future<void> _loadRecentContacts() async {
    setState(() => _isLoadingFriends = true);
    try {
      final friends = await _feedService.loadFriends();
      if (!mounted) return;
      setState(() {
        _friends = _filterEligibleUsers(friends);
        _isLoadingFriends = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _friends = const [];
        _isLoadingFriends = false;
      });
    }
  }

  void _onSearchChanged(String raw) {
    final trimmed = raw.trim();
    _searchDebounce?.cancel();

    if (trimmed.isEmpty) {
      _searchRequestSeq++;
      setState(() {
        _searchQuery = '';
        _searchResults = const [];
        _isSearching = false;
      });
      return;
    }

    setState(() {
      _searchQuery = trimmed;
      _isSearching = true;
    });

    final seq = ++_searchRequestSeq;
    _searchDebounce = Timer(const Duration(milliseconds: 320), () async {
      try {
        final users = await _feedService.searchUsers(trimmed);
        if (!mounted || seq != _searchRequestSeq) return;
        setState(() {
          _searchResults = _filterEligibleUsers(users);
          _isSearching = false;
        });
      } catch (_) {
        if (!mounted || seq != _searchRequestSeq) return;
        setState(() {
          _searchResults = const [];
          _isSearching = false;
        });
      }
    });
  }

  Future<void> _sendInvite(User target) async {
    final key = _userKey(target);
    if (_invitedKeys.contains(key) || _sendingKeys.contains(key)) return;

    setState(() => _sendingKeys.add(key));

    try {
      final username = (target.username ?? '').trim();
      final userId = (target.id ?? '').trim();
      final thread = await _feedService.startMessageThread(
        username,
        targetUserId: userId.isNotEmpty ? userId : null,
      );
      if (thread == null || thread.id <= 0) {
        throw Exception('Could not open chat thread');
      }

      final liveRoom = widget.controller.currentRoom ?? widget.room;
      final effectiveCover = liveRoom.coverUrl.trim().isNotEmpty
          ? liveRoom.coverUrl.trim()
          : liveRoom.host.avatarUrl.trim();
      final effectiveCategory = liveRoom.category.trim().isNotEmpty
          ? liveRoom.category.trim()
          : (liveRoom.roomMode.trim().isNotEmpty
              ? liveRoom.roomMode.trim()
              : 'Voice');
      final effectiveCode =
          liveRoom.roomCode.isNotEmpty ? liveRoom.roomCode : widget.roomCode;

      final sent = await _feedService.sendDirectMessage(
        thread.id,
        "I'm having fun in Voice Room, join me.",
        metadata: {
          'type': 'room_invite',
          'roomId': liveRoom.id,
          'roomCode': effectiveCode,
          'title': liveRoom.title,
          'coverUrl': effectiveCover,
          'category': effectiveCategory,
        },
      );
      if (sent == null) {
        throw Exception('Could not send invite message');
      }

      HapticFeedback.lightImpact();
      if (!mounted) return;
      setState(() {
        _sendingKeys.remove(key);
        _invitedKeys.add(key);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sendingKeys.remove(key);
      });
      VoiceRoomChatToast.show(
        context,
        'Failed to send invite. Please try again.',
      );
    }
  }

  void _handleHeaderVerticalDragUpdate(
    DragUpdateDetails details,
    double screenHeight,
  ) {
    if (!_sheetController.isAttached || screenHeight <= 0 || _isDismissing) {
      return;
    }
    final deltaFraction = -details.delta.dy / screenHeight;
    final nextSize = (_sheetController.size + deltaFraction).clamp(0.15, _maxSize);
    if (nextSize <= 0.25) {
      _dismissSheet();
      return;
    }
    _sheetController.jumpTo(nextSize.clamp(_minSize, _maxSize));
  }

  void _handleHeaderVerticalDragEnd(DragEndDetails details) {
    if (!_sheetController.isAttached || _isDismissing) return;
    final velocity = details.primaryVelocity ?? 0;
    final current = _sheetController.size;

    if (velocity > 750 || (current <= _minSize + 0.03 && velocity >= 0)) {
      _dismissSheet();
      return;
    }
    if (velocity < -500) {
      _sheetController.animateTo(
        _maxSize,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
      return;
    }

    final target = (current - _initialSize).abs() < (current - _maxSize).abs()
        ? _initialSize
        : _maxSize;
    _sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  void _dismissSheet() {
    if (_isDismissing || !mounted) return;
    _isDismissing = true;
    Navigator.of(context).pop();
  }

  void _shareSystem() {
    HapticFeedback.lightImpact();
    Share.share(_inviteText);
  }

  Future<void> _copyLink() async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: _inviteText));
    if (!mounted) return;
    VoiceRoomChatToast.show(context, 'Copied');
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final bottomInset = mediaQuery.viewInsets.bottom;
    final isSearchingMode = _searchQuery.isNotEmpty;
    final displayedUsers = isSearchingMode ? _searchResults : _friends;
    final isLoading = isSearchingMode ? _isSearching : _isLoadingFriends;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        controller: _sheetController,
        initialChildSize: _initialSize,
        minChildSize: _minSize,
        maxChildSize: _maxSize,
        expand: false,
        snap: true,
        snapSizes: const [_initialSize],
        shouldCloseOnMinExtent: true,
        builder: (sheetContext, scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(20.r),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Pinned Header (Handle + Title + Search Field + Section Label)
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragUpdate: (d) =>
                        _handleHeaderVerticalDragUpdate(d, screenHeight),
                    onVerticalDragEnd: _handleHeaderVerticalDragEnd,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: 8.h),
                        Center(
                          child: Container(
                            width: 36.w,
                            height: 4.h,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD6D9E0),
                              borderRadius: BorderRadius.circular(2.r),
                            ),
                          ),
                        ),
                        SizedBox(height: 12.h),
                        Text(
                          'Invite Friends',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFF1F2329),
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.1,
                          ),
                        ),
                        SizedBox(height: 12.h),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16.w),
                          child: Container(
                            height: 38.h,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(20.r),
                            ),
                            alignment: Alignment.center,
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              onChanged: _onSearchChanged,
                              textInputAction: TextInputAction.search,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: const Color(0xFF1F2329),
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w500,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12.w,
                                  vertical: 9.h,
                                ),
                                hintText: 'Search Username',
                                hintStyle: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: const Color(0xFF9CA3AF),
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w400,
                                ),
                                prefixIcon: Padding(
                                  padding: EdgeInsets.only(left: 12.w, right: 6.w),
                                  child: Icon(
                                    Icons.search_rounded,
                                    color: const Color(0xFF9CA3AF),
                                    size: 19.r,
                                  ),
                                ),
                                prefixIconConstraints: BoxConstraints(
                                  minWidth: 34.w,
                                  minHeight: 20.h,
                                ),
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {
                                          _searchController.clear();
                                          _onSearchChanged('');
                                        },
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                              horizontal: 10.w),
                                          child: Icon(
                                            Icons.cancel_rounded,
                                            color: const Color(0xFF9CA3AF),
                                            size: 17.r,
                                          ),
                                        ),
                                      )
                                    : null,
                                suffixIconConstraints: BoxConstraints(
                                  minWidth: 32.w,
                                  minHeight: 20.h,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 12.h),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16.w),
                          child: Text(
                            isSearchingMode
                                ? 'Search Results'
                                : 'Recent Contacts',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: const Color(0xFF8C929C),
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        SizedBox(height: 6.h),
                      ],
                    ),
                  ),

                  // Scrollable Lazy Contact List (connected directly to DraggableScrollableSheet)
                  Expanded(
                    child: _buildContactList(
                      scrollController: scrollController,
                      users: displayedUsers,
                      isLoading: isLoading,
                      isSearchingMode: isSearchingMode,
                    ),
                  ),

                  // Pinned Bottom Share Row
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        top: BorderSide(
                          color: Color(0xFFF0F1F4),
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 10.h),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildShareAction(
                              label: 'Facebook',
                              color: const Color(0xFF1877F2),
                              icon: SvgPicture.string(
                                _facebookSvg,
                                width: 22.r,
                                height: 22.r,
                              ),
                              onTap: _shareSystem,
                            ),
                            _buildShareAction(
                              label: 'Line',
                              color: const Color(0xFF06C755),
                              icon: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SvgPicture.string(
                                    _lineBubbleSvg,
                                    width: 26.r,
                                    height: 26.r,
                                  ),
                                  Padding(
                                    padding: EdgeInsets.only(bottom: 2.5.h),
                                    child: Text(
                                      'LINE',
                                      style: TextStyle(
                                        color: const Color(0xFF06C755),
                                        fontSize: 5.8.sp,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.2,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              onTap: _shareSystem,
                            ),
                            _buildShareAction(
                              label: 'More',
                              color: const Color(0xFFFA5D86),
                              icon: Icon(
                                Icons.more_horiz_rounded,
                                color: Colors.white,
                                size: 24.r,
                              ),
                              onTap: _shareSystem,
                            ),
                            _buildShareAction(
                              label: 'Copy Link',
                              color: const Color(0xFFFF9526),
                              icon: Icon(
                                Icons.link_rounded,
                                color: Colors.white,
                                size: 23.r,
                              ),
                              onTap: _copyLink,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
    );
  }

  Widget _buildContactList({
    required ScrollController scrollController,
    required List<User> users,
    required bool isLoading,
    required bool isSearchingMode,
  }) {
    if (isLoading) {
      return ListView(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: 56.h),
          const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Color(0xFF06C8E0),
              ),
            ),
          ),
        ],
      );
    }

    if (users.isEmpty) {
      return ListView(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 48.h),
        children: [
          Center(
            child: Text(
              isSearchingMode
                  ? 'No matching users found'
                  : 'No recent contacts available to invite',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF9CA3AF),
                fontSize: 13.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: 8.h),
      itemExtent: 64.h,
      itemCount: users.length,
      itemBuilder: (context, index) {
        final user = users[index];
        final key = _userKey(user);
        final isInvited = _invitedKeys.contains(key);
        final isSending = _sendingKeys.contains(key);

        return RepaintBoundary(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w),
            child: Row(
              children: [
                UserAvatarWithFrame(
                  avatarUrl: user.avatarUrl ?? '',
                  avatarFrame: user.avatarFrame,
                  radius: 21.r,
                  preserveLayoutFootprint: true,
                  initials: user.initials,
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Text(
                    user.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF1F2329),
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                _buildInviteButton(
                  isInvited: isInvited,
                  isSending: isSending,
                  onTap: (isInvited || isSending)
                      ? null
                      : () => _sendInvite(user),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInviteButton({
    required bool isInvited,
    required bool isSending,
    required VoidCallback? onTap,
  }) {
    const cyan = Color(0xFF15CBE5);

    if (isInvited) {
      return Container(
        height: 29.h,
        padding: EdgeInsets.symmetric(horizontal: 12.w),
        decoration: BoxDecoration(
          color: const Color(0xFFF3F4F6),
          borderRadius: BorderRadius.circular(15.r),
          border: Border.all(
            color: const Color(0xFFE0E3E8),
            width: 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_rounded,
              color: const Color(0xFF8C929C),
              size: 14.r,
            ),
            SizedBox(width: 3.w),
            Text(
              'Invited',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF8C929C),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 58.w,
        height: 29.h,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15.r),
          border: Border.all(
            color: cyan,
            width: 1.2,
          ),
        ),
        alignment: Alignment.center,
        child: isSending
            ? SizedBox(
                width: 14.r,
                height: 14.r,
                child: const CircularProgressIndicator(
                  strokeWidth: 2.0,
                  color: cyan,
                ),
              )
            : SvgPicture.string(
                _forwardArrowSvg,
                width: 16.r,
                height: 16.r,
                colorFilter: const ColorFilter.mode(
                  cyan,
                  BlendMode.srcIn,
                ),
              ),
      ),
    );
  }

  Widget _buildShareAction({
    required String label,
    required Color color,
    required Widget icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 68.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44.r,
              height: 44.r,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: icon,
            ),
            SizedBox(height: 6.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF4B5563),
                fontSize: 11.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
