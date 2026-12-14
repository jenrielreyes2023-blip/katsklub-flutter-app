import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';
import '../../widgets/voice_room_card.dart';
import 'create_voice_room_screen.dart';
import 'voice_room_pin_screen.dart';

enum _LobbySubTab { follow, popular, myRoom }

/// WePlay-inspired bright white & cyan Party Rooms Lobby.
///
/// Layout:
/// - Fixed top category header with soft ice-cyan wash, KatsKlub categories,
///   inline search toggle, and cyan '+' Create Room button.
/// - Scrollable promo/ads banner between the header and subheader (scrolls off
///   as the user swipes down).
/// - Sticky `Follow | Popular | My Room` subheader (`SliverPersistentHeader(pinned: true)`)
///   that stays anchored below the top bar while browsing rooms.
/// - Clean horizontal room rows (`VoiceRoomCard`).
class VoiceRoomsLobbyScreen extends StatefulWidget {
  const VoiceRoomsLobbyScreen({super.key});

  @override
  State<VoiceRoomsLobbyScreen> createState() => _VoiceRoomsLobbyScreenState();
}

class _VoiceRoomsLobbyScreenState extends State<VoiceRoomsLobbyScreen> {
  static const Color _cyan = Color(0xFF1DBBFF);
  static const Color _cyanDeep = Color(0xFF0FB5EA);
  static const Color _iceCyan = Color(0xFFE9F9FF);
  static const Color _darkText = Color(0xFF181C24);
  static const Color _mutedGray = Color(0xFF8D94A2);

  static const List<String> _categories = [
    'All',
    'Chill',
    'Music',
    'Gaming',
    'Chat',
  ];

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  List<VoiceRoom> _rooms = [];
  Set<String> _followedUsernames = {};
  bool _isLoading = true;
  String _selectedCategory = 'All';
  _LobbySubTab _selectedSubTab = _LobbySubTab.popular;
  bool _isSearchOpen = false;
  String _searchQuery = '';
  User? _currentUser;

  @override
  void initState() {
    super.initState();
    _loadCurrentUserAndFollowing();
    _fetchRooms();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentUserAndFollowing() async {
    final user = await AuthService().getSavedUser();
    if (!mounted) return;
    setState(() {
      _currentUser = user;
    });
    final username = user?.username?.trim() ?? '';
    if (username.isNotEmpty) {
      await _fetchFollowedUsernames(username);
    }
  }

  Future<void> _fetchFollowedUsernames(String username) async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/users/${Uri.encodeComponent(username)}/following'),
        headers: {
          'Accept': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final list = decoded is Map
            ? (decoded['users'] ?? decoded['following'])
            : null;
        if (list is List && mounted) {
          final names = list
              .whereType<Map>()
              .map((u) => (u['username'] ?? '').toString().trim().toLowerCase())
              .where((s) => s.isNotEmpty)
              .toSet();
          setState(() => _followedUsernames = names);
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchRooms() async {
    if (_rooms.isEmpty && mounted) {
      setState(() => _isLoading = true);
    }
    try {
      final res = await http
          .get(ApiConfig.uri('/api/voice-rooms'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['rooms'] is List) {
          final list = (data['rooms'] as List)
              .map((r) => VoiceRoom.fromJson(Map<String, dynamic>.from(r)))
              .toList();
          if (mounted) {
            setState(() {
              _rooms = list;
              _isLoading = false;
            });
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('[VoiceRoomsLobby] Error fetching rooms: $e');
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _navigateToCreateRoom() async {
    if (_currentUser == null) return;
    HapticFeedback.lightImpact();
    final didCreate = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (ctx) => CreateVoiceRoomScreen(
          currentUser: _currentUser!,
          existingRooms: _rooms,
        ),
      ),
    );
    if (didCreate == true) {
      _fetchRooms();
    }
  }

  void _toggleSearch(bool open) {
    HapticFeedback.selectionClick();
    setState(() {
      _isSearchOpen = open;
      if (!open) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
    if (open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    } else {
      _searchFocusNode.unfocus();
    }
  }

  List<VoiceRoom> _computeFilteredRooms() {
    Iterable<VoiceRoom> list = _rooms;

    // 1. Top KatsKlub category filter
    if (_selectedCategory != 'All') {
      final catLower = _selectedCategory.toLowerCase();
      list = list.where((r) => r.category.toLowerCase().contains(catLower));
    }

    // 2. Sticky sub-tab filter
    switch (_selectedSubTab) {
      case _LobbySubTab.follow:
        final myId = _currentUser?.id;
        list = list.where((r) {
          if (myId != null && r.host.id.toString() == myId.toString()) {
            return true;
          }
          return _followedUsernames.contains(r.host.username.trim().toLowerCase());
        });
        break;
      case _LobbySubTab.myRoom:
        final myId = _currentUser?.id;
        if (myId == null) {
          list = const <VoiceRoom>[];
        } else {
          list = list.where((r) => r.host.id.toString() == myId.toString());
        }
        break;
      case _LobbySubTab.popular:
        break;
    }

    // 3. Inline search filter
    final q = _searchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where((r) {
        return r.title.toLowerCase().contains(q) ||
            r.host.fullName.toLowerCase().contains(q) ||
            r.host.username.toLowerCase().contains(q) ||
            r.category.toLowerCase().contains(q) ||
            r.id.toString() == q ||
            r.roomCode.toLowerCase().contains(q);
      });
    }

    final result = list.toList();
    // Sort by activity (audience + occupied seats) descending, then room level
    result.sort((a, b) {
      final scoreA = (a.audienceCount > 0 ? a.audienceCount : a.occupiedSeatsCount);
      final scoreB = (b.audienceCount > 0 ? b.audienceCount : b.occupiedSeatsCount);
      if (scoreB != scoreA) return scoreB.compareTo(scoreA);
      if (b.isPermanent != a.isPermanent) return b.isPermanent ? 1 : -1;
      return b.level.compareTo(a.level);
    });
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final filteredRooms = _computeFilteredRooms();
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            // Fixed Top Header with soft ice-cyan gradient wash
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFFDDF7FF),
                    Color(0xFFF1FCFF),
                    Colors.white,
                  ],
                  stops: [0.0, 0.72, 1.0],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: _buildTopHeaderBar(),
              ),
            ),

            // Scrollable Body: Banner (scrolls away) -> Sticky Subheader -> Rooms List
            Expanded(
              child: RefreshIndicator(
                onRefresh: _fetchRooms,
                color: _cyan,
                backgroundColor: Colors.white,
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  scrollCacheExtent: ScrollCacheExtent.pixels(600),
                  slivers: [
                    // 1. Promo / Ads Banner between Top Header and Subheader (scrolls off)
                    if (!_isSearchOpen)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(14.w, 6.h, 14.w, 6.h),
                          child: _buildPromoBanner(),
                        ),
                      ),

                    // 2. Sticky Subheader: Follow | Popular | My Room (stays pinned on scroll)
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _StickySubHeaderDelegate(
                        height: 46.h,
                        selectedTab: _selectedSubTab,
                        onSelect: (tab) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedSubTab = tab);
                        },
                      ),
                    ),

                    // 3. Rooms List / Loading / Empty State
                    if (_isLoading && _rooms.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: _cyan,
                          ),
                        ),
                      )
                    else if (filteredRooms.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _buildEmptyState(),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.only(
                          top: 2.h,
                          bottom: bottomSafe > 0 ? bottomSafe + 24.h : 28.h,
                        ),
                        sliver: SliverList.builder(
                          itemCount: filteredRooms.length,
                          itemBuilder: (context, index) {
                            final room = filteredRooms[index];
                            return VoiceRoomCard(
                              room: room,
                              onTap: () {
                                if (_currentUser != null) {
                                  VoiceRoomPinScreen.tryOpen(
                                    context,
                                    room,
                                    _currentUser!,
                                  );
                                }
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeaderBar() {
    if (_isSearchOpen) {
      return Padding(
        padding: EdgeInsets.fromLTRB(10.w, 8.h, 14.w, 8.h),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 36.h,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F6F9),
                  borderRadius: BorderRadius.circular(18.r),
                ),
                padding: EdgeInsets.symmetric(horizontal: 12.w),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, color: _mutedGray, size: 18.r),
                    SizedBox(width: 7.w),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: _darkText,
                          fontSize: 13.sp,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search room title, host, or ID',
                          hintStyle: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFFA7AEBC),
                            fontSize: 12.5.sp,
                          ),
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    if (_searchQuery.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        child: Icon(
                          Icons.cancel_rounded,
                          color: const Color(0xFFC3C9D4),
                          size: 16.r,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(width: 8.w),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleSearch(false),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 6.h),
                child: Text(
                  'Cancel',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: _cyanDeep,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      height: 48.h,
      child: Padding(
        padding: EdgeInsets.fromLTRB(6.w, 4.h, 14.w, 4.h),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Compact Back Chevron
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 8.h),
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: _darkText,
                  size: 17.r,
                ),
              ),
            ),

            // Horizontal KatsKlub Category Tabs
            Expanded(
              child: Stack(
                children: [
                  ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.only(left: 2.w, right: 20.w),
                    itemCount: _categories.length,
                    separatorBuilder: (_, __) => SizedBox(width: 16.w),
                    itemBuilder: (context, index) {
                      final cat = _categories[index];
                      final isSelected = cat == _selectedCategory;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedCategory = cat);
                        },
                        child: Align(
                          alignment: Alignment.center,
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 160),
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: isSelected ? _darkText : _mutedGray,
                              fontSize: isSelected ? 20.sp : 14.5.sp,
                              fontWeight:
                                  isSelected ? FontWeight.w800 : FontWeight.w600,
                              letterSpacing: isSelected ? -0.4 : -0.1,
                              height: 1.1,
                            ),
                            child: Text(cat),
                          ),
                        ),
                      );
                    },
                  ),
                  // Subtle right-edge fade into action icons
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    width: 22.w,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              const Color(0xFFF1FCFF).withValues(alpha: 0.0),
                              const Color(0xFFF3FCFF),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(width: 4.w),

            // Search Icon
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _toggleSearch(true),
              child: Padding(
                padding: EdgeInsets.all(6.r),
                child: Icon(
                  Icons.search_rounded,
                  color: _darkText,
                  size: 22.r,
                ),
              ),
            ),

            SizedBox(width: 6.w),

            // Cyan Circular '+' Create Room Button
            GestureDetector(
              onTap: _navigateToCreateRoom,
              child: Container(
                width: 28.r,
                height: 28.r,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF39D7FF), Color(0xFF15B4F5)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x401DBBFF),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.add_rounded,
                  color: Colors.white,
                  size: 20.r,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Airy sky-blue KatsKlub promo / ad banner between Top Header and Sticky Subheader.
  /// Scrolls away smoothly when swiping down.
  Widget _buildPromoBanner() {
    return GestureDetector(
      onTap: _navigateToCreateRoom,
      child: Container(
        height: 98.h,
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16.r),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF6DD5FA),
              Color(0xFFA7E8FF),
              Color(0xFFDDF6FF),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1DBBFF).withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Soft decorative cloud bubbles
            Positioned(
              right: -18.w,
              top: -22.h,
              child: Container(
                width: 96.r,
                height: 96.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.25),
                ),
              ),
            ),
            Positioned(
              left: -14.w,
              bottom: -26.h,
              child: Container(
                width: 78.r,
                height: 78.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.22),
                ),
              ),
            ),
            Positioned(
              right: 14.w,
              bottom: 12.h,
              child: Container(
                width: 52.r,
                height: 52.r,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFFFFA94D).withValues(alpha: 0.92),
                      const Color(0xFFFF6B35).withValues(alpha: 0.92),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFF7A45).withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.headphones_rounded,
                  color: Colors.white,
                  size: 26.r,
                ),
              ),
            ),

            // Banner Copy
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 12.h, 76.w, 12.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8.w,
                      vertical: 2.5.h,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF9A3E), Color(0xFFFF6E40)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'KATSKLUB LIVE PARTY',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white,
                        fontSize: 9.sp,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  SizedBox(height: 5.h),
                  Text(
                    'Host Your Voice Room',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF0B3B5B),
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      height: 1.15,
                    ),
                  ),
                  SizedBox(height: 3.h),
                  Text(
                    'HD Stereo Music · Gifts · Hangout with Friends',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF1F5D82),
                      fontSize: 10.5.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    String title = 'No live party rooms right now';
    String subtitle = 'Tap + to start a live voice room';
    if (_searchQuery.trim().isNotEmpty) {
      title = 'No rooms matched "${_searchQuery.trim()}"';
      subtitle = 'Try another room title, host name, or category';
    } else if (_selectedSubTab == _LobbySubTab.follow) {
      title = 'No followed hosts live right now';
      subtitle = 'Check Popular rooms to discover active parties';
    } else if (_selectedSubTab == _LobbySubTab.myRoom) {
      title = 'You don\'t have a live room yet';
      subtitle = 'Create your own party room with music and friends';
    }

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32.w, vertical: 36.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60.r,
              height: 60.r,
              decoration: const BoxDecoration(
                color: _iceCyan,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.mic_none_rounded,
                size: 30.r,
                color: _cyan,
              ),
            ),
            SizedBox(height: 12.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: _darkText,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 4.h),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: _mutedGray,
                fontSize: 12.sp,
              ),
            ),
            if (_selectedSubTab == _LobbySubTab.myRoom ||
                _searchQuery.trim().isEmpty) ...[
              SizedBox(height: 14.h),
              GestureDetector(
                onTap: _navigateToCreateRoom,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 18.w,
                    vertical: 9.h,
                  ),
                  decoration: BoxDecoration(
                    color: _iceCyan,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '+ Create Room',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: _cyanDeep,
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pinned sticky subheader delegate (`Follow | Popular | My Room`) that stays
/// anchored below the top bar after the promo banner scrolls away.
class _StickySubHeaderDelegate extends SliverPersistentHeaderDelegate {
  _StickySubHeaderDelegate({
    required this.height,
    required this.selectedTab,
    required this.onSelect,
  });

  final double height;
  final _LobbySubTab selectedTab;
  final ValueChanged<_LobbySubTab> onSelect;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final isStuck = shrinkOffset > 0 || overlapsContent;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        border: isStuck
            ? const Border(
                bottom: BorderSide(color: Color(0xFFF1F3F6), width: 0.8),
              )
            : null,
      ),
      padding: EdgeInsets.symmetric(horizontal: 14.w),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildSubPill('Follow', _LobbySubTab.follow),
          SizedBox(width: 8.w),
          _buildSubPill('Popular', _LobbySubTab.popular),
          SizedBox(width: 8.w),
          _buildSubPill('My Room', _LobbySubTab.myRoom),
        ],
      ),
    );
  }

  Widget _buildSubPill(String label, _LobbySubTab tab) {
    final isSelected = selectedTab == tab;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelect(tab),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6.h),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFE9F9FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: isSelected
                ? const Color(0xFF12B5F0)
                : const Color(0xFF7D8594),
            fontSize: 13.sp,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            height: 1.1,
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _StickySubHeaderDelegate oldDelegate) {
    return oldDelegate.selectedTab != selectedTab ||
        oldDelegate.height != height;
  }
}
