import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/remote_theme_config.dart';
import '../models/voice_room.dart';
import '../providers/theme_provider.dart';
import '../screens/user_profile_screen.dart';
import '../services/voice_room_controller.dart';
import 'smooth_bottom_sheet.dart';
import 'special_name_text.dart';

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
class VoiceRoomMembersSheet extends StatefulWidget {
  static Future<void> show(
    BuildContext context, {
    required VoiceRoom room,
    required VoiceRoomController controller,
    int initialTabIndex = 0,
    required String Function(int) formatGuardPoints,
    required void Function(VoiceRoom liveRoom) onOpenManage,
  }) {
    return SmoothBottomSheetRoute.show<void>(
      context,
      barrierColor: const Color(0x8A000000),
      builder: (sheetCtx) {
        return VoiceRoomMembersSheet(
          parentContext: context,
          initialRoom: room,
          controller: controller,
          initialTabIndex: initialTabIndex,
          formatGuardPoints: formatGuardPoints,
          onOpenManage: (liveRoom) {
            Navigator.of(sheetCtx).pop();
            onOpenManage(liveRoom);
          },
        );
      },
    );
  }

  const VoiceRoomMembersSheet({
    super.key,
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
  State<VoiceRoomMembersSheet> createState() => _VoiceRoomMembersSheetState();
}

class _VoiceRoomMembersSheetState extends State<VoiceRoomMembersSheet> {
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
      child: Container(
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
                  Navigator.of(context).pop();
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

                  // Header Tab Row: Online N | Guard | Fans + Manage icon
                  AnimatedBuilder(
                    animation: widget.controller,
                    builder: (_, __) {
                      final liveRoom =
                          widget.controller.currentRoom ?? widget.initialRoom;
                      return SizedBox(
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
                                  : (liveRoom.fansCount > 0
                                      ? liveRoom.fansCount
                                      : null),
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
                                padding: EdgeInsets.symmetric(
                                    horizontal: 4.w, vertical: 2.h),
                                child: Icon(
                                  Icons.manage_accounts_rounded,
                                  color: _secondaryText,
                                  size: 16.r,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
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
              child: _selectedTabIndex == 2
                  ? _buildFansTab(context)
                  : (_selectedTabIndex == 1 && _selectedGuardPeriodIndex != 0)
                      ? _buildGuardTab(
                          context,
                          widget.controller.currentRoom ?? widget.initialRoom,
                          accentColor,
                        )
                      : AnimatedBuilder(
                          animation: widget.controller,
                          builder: (sheetCtx, _) {
                            final liveRoom =
                                widget.controller.currentRoom ??
                                    widget.initialRoom;
                            if (_selectedTabIndex == 0) {
                              final allMembers = _buildOnlineMembers(liveRoom);
                              return _buildOnlineTab(
                                  sheetCtx, liveRoom, allMembers, accentColor);
                            }
                            return _buildGuardTab(
                                sheetCtx, liveRoom, accentColor);
                          },
                        ),
            ),
          ],
        ),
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
                  cacheExtent: 500.h,
                  addAutomaticKeepAlives: false,
                  addRepaintBoundaries: false,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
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
                                    child: SpecialNameText(
                                      username: u.username,
                                      roleTitle: u.roleTitle,
                                      displayName: u.fullName.isNotEmpty
                                          ? u.fullName
                                          : u.username,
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
    return _buildLiteFanAvatar(u);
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
                      cacheExtent: 500.h,
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: false,
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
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
                                            child: SpecialNameText(
                                              username: u.username,
                                              roleTitle: u.roleTitle,
                                              displayName: u.fullName.isNotEmpty
                                                  ? u.fullName
                                                  : u.username,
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
                            child: SpecialNameText(
                              username: myRoomUser.username,
                              roleTitle: myRoomUser.roleTitle,
                              displayName: myRoomUser.fullName.isNotEmpty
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

  Widget _buildLiteFanAvatar(VoiceRoomUser u) {
    final size = 36.r;
    final cleanUrl = u.avatarUrl.trim();
    final initial = u.fullName.isNotEmpty
        ? u.fullName[0].toUpperCase()
        : (u.username.isNotEmpty ? u.username[0].toUpperCase() : '?');

    Widget fallback() => Container(
          width: size,
          height: size,
          color: const Color(0xFF2C2C2E),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              color: Colors.white70,
              fontSize: 13.sp,
              fontWeight: FontWeight.w500,
            ),
          ),
        );

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: cleanUrl.isNotEmpty && cleanUrl.startsWith('http')
            ? CachedNetworkImage(
                imageUrl: cleanUrl,
                width: size,
                height: size,
                memCacheWidth: 96,
                memCacheHeight: 96,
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

  Widget _buildFansTab(BuildContext sheetCtx) {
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
      cacheExtent: 500.h,
      addAutomaticKeepAlives: false,
      addRepaintBoundaries: false,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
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
                  _buildLiteFanAvatar(u),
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
                              child: SpecialNameText(
                                username: u.username,
                                roleTitle: u.roleTitle,
                                displayName: u.fullName.isNotEmpty
                                    ? u.fullName
                                    : u.username,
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

