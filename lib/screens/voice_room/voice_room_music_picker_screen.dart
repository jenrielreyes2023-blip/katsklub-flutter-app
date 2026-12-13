import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../models/voice_room_music_track.dart';
import '../../services/voice_room_controller.dart';
import '../../services/voice_room_music_service.dart';
import '../../widgets/voice_room_chat_toast.dart';
import '../../widgets/voice_room_playlist_dialogs.dart';

/// WePlay-Style White & Cyan Full-Page Voice Room Music Picker.
/// Features:
/// - Top pill search bar ("Enter a singer's name/song's title")
/// - 3 Tabs: My Playlists | Shared (Top 20 VR tracks + Refresh) | Recent
/// - My Playlists: "Create Playlist", built-in "Favorites" card, and custom playlist cards
/// - Song rows: Title + Artist/Uploader + '+' (Add to Playlist) + Heart (Like) + cyan 'Pick' pill
class VoiceRoomMusicPickerScreen extends StatefulWidget {
  final VoiceRoomController controller;

  const VoiceRoomMusicPickerScreen({
    super.key,
    required this.controller,
  });

  static Future<void> open(BuildContext context, VoiceRoomController controller) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VoiceRoomMusicPickerScreen(controller: controller),
      ),
    );
  }

  @override
  State<VoiceRoomMusicPickerScreen> createState() => _VoiceRoomMusicPickerScreenState();
}

class _VoiceRoomMusicPickerScreenState extends State<VoiceRoomMusicPickerScreen> {
  static const Color _cyan = Color(0xFF1DBBFF);
  static const Color _iceCyan = Color(0xFFE8FAFF);
  static const Color _darkText = Color(0xFF1A1A1A);
  static const Color _mutedGray = Color(0xFF9E9EA7);
  static const Color _iconGray = Color(0xFFD2D5DC);
  static const Color _heartPink = Color(0xFFFF3B7F);

  final VoiceRoomMusicService _musicService = VoiceRoomMusicService();
  final TextEditingController _searchController = TextEditingController();

  // 0 = My Playlists, 1 = Shared (default), 2 = Recent
  int _selectedTabIndex = 1;

  List<VoiceRoomMusicTrack> _sharedTracks = [];
  List<VoiceRoomMusicTrack> _recentTracks = [];
  List<VoiceRoomMusicTrack> _favoriteTracks = [];
  Set<String> _favoriteTrackIds = {};
  List<VoiceRoomCustomPlaylist> _customPlaylists = [];

  // Search state
  List<VoiceRoomMusicTrack> _searchResults = [];
  bool _isSearching = false;
  Timer? _searchDebounce;
  int _searchSeq = 0;

  bool _isLoading = true;
  bool _isRefreshingShared = false;

  // Optional open playlist view inside "My Playlists" tab
  bool _viewingFavorites = false;
  String? _viewingCustomPlaylistId;

  @override
  void initState() {
    super.initState();
    _loadAllData();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAllData({bool forceRefreshShared = false}) async {
    if (forceRefreshShared) {
      if (mounted) setState(() => _isRefreshingShared = true);
    } else if (_sharedTracks.isEmpty) {
      if (mounted) setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait([
        _musicService.getTrendingTracks(forceRefresh: forceRefreshShared),
        _musicService.getRecentTracks(),
        _musicService.getFavoriteTracks(),
        _musicService.getFavoriteTrackIds(),
        _musicService.getCustomPlaylists(),
      ]);

      if (!mounted) return;
      setState(() {
        _sharedTracks = results[0] as List<VoiceRoomMusicTrack>;
        _recentTracks = results[1] as List<VoiceRoomMusicTrack>;
        _favoriteTracks = results[2] as List<VoiceRoomMusicTrack>;
        _favoriteTrackIds = results[3] as Set<String>;
        _customPlaylists = results[4] as List<VoiceRoomCustomPlaylist>;
        _isLoading = false;
        _isRefreshingShared = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isRefreshingShared = false;
      });
    }
  }

  Future<void> _refreshPlaylistsAndFavorites() async {
    final results = await Future.wait([
      _musicService.getFavoriteTracks(),
      _musicService.getFavoriteTrackIds(),
      _musicService.getCustomPlaylists(),
    ]);
    if (!mounted) return;
    setState(() {
      _favoriteTracks = results[0] as List<VoiceRoomMusicTrack>;
      _favoriteTrackIds = results[1] as Set<String>;
      _customPlaylists = results[2] as List<VoiceRoomCustomPlaylist>;
    });
  }

  void _onSearchChanged(String raw) {
    final q = raw.trim();
    _searchDebounce?.cancel();
    if (q.isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
      return;
    }

    // Immediate local filter across shared + recent + favorites
    final lower = q.toLowerCase();
    final localPool = <VoiceRoomMusicTrack>[
      ..._sharedTracks,
      ..._recentTracks,
      ..._favoriteTracks,
    ];
    final seen = <String>{};
    final localMatches = <VoiceRoomMusicTrack>[];
    for (final t in localPool) {
      if (seen.add(t.id) &&
          (t.title.toLowerCase().contains(lower) ||
              t.artist.toLowerCase().contains(lower))) {
        localMatches.add(t);
      }
    }

    setState(() {
      _searchResults = localMatches;
      _isSearching = true;
    });

    final seq = ++_searchSeq;
    _searchDebounce = Timer(const Duration(milliseconds: 420), () async {
      try {
        final remote = await _musicService.getTracks(query: q);
        if (!mounted || seq != _searchSeq) return;
        final merged = <VoiceRoomMusicTrack>[];
        final mergedIds = <String>{};
        for (final t in remote.tracks) {
          if (mergedIds.add(t.id)) merged.add(t);
        }
        for (final t in localMatches) {
          if (mergedIds.add(t.id)) merged.add(t);
        }
        setState(() {
          _searchResults = merged;
          _isSearching = false;
        });
      } catch (_) {
        if (mounted && seq == _searchSeq) {
          setState(() => _isSearching = false);
        }
      }
    });
  }

  Future<void> _toggleFavorite(VoiceRoomMusicTrack track) async {
    HapticFeedback.lightImpact();
    final isNowFav = await _musicService.toggleFavorite(track);
    await _refreshPlaylistsAndFavorites();
    if (!mounted) return;
    VoiceRoomChatToast.show(
      context,
      isNowFav ? 'Added to Favorites' : 'Removed from Favorites',
    );
  }

  void _handlePickTrack(VoiceRoomMusicTrack track) {
    HapticFeedback.lightImpact();
    final alreadyInQueue = widget.controller.musicQueue.any((t) => t.id == track.id) ||
        widget.controller.roomCdnTrack?.id == track.id;
    if (alreadyInQueue) {
      VoiceRoomChatToast.show(
        context,
        'Already on queue',
        showAppLogo: true,
      );
      return;
    }

    widget.controller.addToQueue(track);

    _musicService.addRecentTrack(track).then((_) async {
      final recents = await _musicService.getRecentTracks();
      if (mounted) setState(() => _recentTracks = recents);
    });

    VoiceRoomChatToast.show(
      context,
      'Added successfully',
      showAppLogo: true,
    );
  }

  Future<void> _handleCreatePlaylist() async {
    HapticFeedback.lightImpact();
    final created = await showCreateVoiceRoomPlaylistDialog(context);
    if (created != null) {
      await _refreshPlaylistsAndFavorites();
      if (mounted) {
        VoiceRoomChatToast.show(context, 'Created "${created.name}"');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isQueryActive = _searchController.text.trim().isNotEmpty;
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // 1. Top Search Row: Back chevron + gray pill search input
              Padding(
                padding: EdgeInsets.fromLTRB(8.w, 8.h, 14.w, 6.h),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_viewingFavorites || _viewingCustomPlaylistId != null) {
                          setState(() {
                            _viewingFavorites = false;
                            _viewingCustomPlaylistId = null;
                          });
                        } else {
                          Navigator.of(context).pop();
                        }
                      },
                      child: Padding(
                        padding: EdgeInsets.all(8.r),
                        child: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          color: _darkText,
                          size: 18.r,
                        ),
                      ),
                    ),
                    SizedBox(width: 4.w),
                    Expanded(
                      child: Container(
                        height: 32.h,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F6F8),
                          borderRadius: BorderRadius.circular(16.r),
                        ),
                        padding: EdgeInsets.symmetric(horizontal: 10.w),
                        child: Row(
                          children: [
                            Icon(
                              Icons.search_rounded,
                              color: _mutedGray,
                              size: 16.r,
                            ),
                            SizedBox(width: 6.w),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: _onSearchChanged,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color: _darkText,
                                  fontSize: 11.sp,
                                ),
                                decoration: InputDecoration(
                                  hintText: "Enter a singer's name/song's title",
                                  hintStyle: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: const Color(0xFFB5B7BF),
                                    fontSize: 11.sp,
                                  ),
                                  isDense: true,
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            if (isQueryActive)
                              GestureDetector(
                                onTap: () {
                                  _searchController.clear();
                                  _onSearchChanged('');
                                },
                                child: Icon(
                                  Icons.cancel_rounded,
                                  color: const Color(0xFFC4C7CE),
                                  size: 16.r,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 2. 3-Tab Header: My Playlists | Shared | Recent
              if (!isQueryActive) _buildTabBar(),

              // 3. Body Content
              Expanded(
                child: isQueryActive
                    ? _buildSearchResultsBody(bottomSafe)
                    : _selectedTabIndex == 0
                        ? _buildMyPlaylistsTab(bottomSafe)
                        : _selectedTabIndex == 1
                            ? _buildSharedTab(bottomSafe)
                            : _buildRecentTab(bottomSafe),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    const tabs = ['My Playlists', 'Shared', 'Recent'];
    return Padding(
      padding: EdgeInsets.only(top: 6.h, bottom: 8.h),
      child: Row(
        children: List.generate(tabs.length, (i) {
          final isSelected = _selectedTabIndex == i;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _selectedTabIndex = i;
                  _viewingFavorites = false;
                  _viewingCustomPlaylistId = null;
                });
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tabs[i],
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: isSelected ? _darkText : _mutedGray,
                      fontSize: 12.sp,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: isSelected ? 12.w : 0,
                    height: 2.2.h,
                    decoration: BoxDecoration(
                      color: _cyan,
                      borderRadius: BorderRadius.circular(999.r),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  // ==========================================
  // TAB 0: MY PLAYLISTS (Create + Favorites + Custom Playlists)
  // ==========================================
  Widget _buildMyPlaylistsTab(double bottomSafe) {
    if (_viewingFavorites) {
      return _buildPlaylistDetailView(
        title: 'Favorites',
        tracks: _favoriteTracks,
        bottomSafe: bottomSafe,
      );
    }

    if (_viewingCustomPlaylistId != null) {
      final pl = _customPlaylists
          .where((p) => p.id == _viewingCustomPlaylistId)
          .firstOrNull;
      if (pl != null) {
        return _buildPlaylistDetailView(
          title: pl.name,
          tracks: pl.tracks,
          bottomSafe: bottomSafe,
          customPlaylistId: pl.id,
        );
      }
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16.w,
        4.h,
        16.w,
        bottomSafe > 0 ? bottomSafe + 24.h : 28.h,
      ),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      children: [
        // Ice-cyan "Create Playlist" button
        GestureDetector(
          onTap: _handleCreatePlaylist,
          child: Container(
            width: double.infinity,
            height: 38.h,
            decoration: BoxDecoration(
              color: _iceCyan,
              borderRadius: BorderRadius.circular(11.r),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.playlist_add_rounded, color: _cyan, size: 17.r),
                SizedBox(width: 5.w),
                Text(
                  'Create Playlist',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: _cyan,
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 11.h),

        // Built-in "Favorites" card
        _buildPlaylistCard(
          title: 'Favorites',
          songCount: _favoriteTracks.length,
          isFavorites: true,
          onTap: () => setState(() => _viewingFavorites = true),
        ),
        SizedBox(height: 12.h),

        // User's Custom Playlists
        for (final pl in _customPlaylists) ...[
          _buildPlaylistCard(
            title: pl.name,
            songCount: pl.tracks.length,
            isFavorites: false,
            onTap: () => setState(() => _viewingCustomPlaylistId = pl.id),
          ),
          SizedBox(height: 12.h),
        ],
      ],
    );
  }

  Widget _buildPlaylistCard({
    required String title,
    required int songCount,
    required bool isFavorites,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(13.r),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.055),
              blurRadius: 12,
              offset: const Offset(0, 2.5),
            ),
          ],
        ),
        child: Row(
          children: [
            // Glossy rounded-square cover with dark vinyl disc peeking on the right
            SizedBox(
              width: 46.r,
              height: 38.r,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Positioned(
                    right: 0,
                    child: Container(
                      width: 29.r,
                      height: 29.r,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            Color(0xFF3E404A),
                            Color(0xFF181920),
                            Color(0xFF0A0B0E),
                          ],
                          stops: [0.0, 0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: 38.r,
                    height: 38.r,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10.r),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isFavorites
                            ? const [Color(0xFFFF8DBB), Color(0xFFFFD1E4)]
                            : const [Color(0xFF4FD1FF), Color(0xFFA9ECFF)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (isFavorites
                                  ? const Color(0xFFFF8DBB)
                                  : const Color(0xFF4FD1FF))
                              .withValues(alpha: 0.28),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isFavorites ? Icons.favorite_rounded : Icons.queue_music_rounded,
                      color: Colors.white,
                      size: 19.r,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 12.w),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: _darkText,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    '$songCount ${songCount == 1 ? 'song' : 'songs'}',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: _mutedGray,
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w400,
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

  Widget _buildPlaylistDetailView({
    required String title,
    required List<VoiceRoomMusicTrack> tracks,
    required double bottomSafe,
    String? customPlaylistId,
  }) {
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.w, 4.h, 14.w, 8.h),
          child: Row(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _viewingFavorites = false;
                  _viewingCustomPlaylistId = null;
                }),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.chevron_left_rounded, color: _cyan, size: 20.r),
                    Text(
                      'All Playlists',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _cyan,
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Text(
                '$title (${tracks.length})',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: _darkText,
                  fontSize: 11.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (customPlaylistId != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    HapticFeedback.lightImpact();
                    await _musicService.deleteCustomPlaylist(customPlaylistId);
                    await _refreshPlaylistsAndFavorites();
                    if (mounted) {
                      setState(() => _viewingCustomPlaylistId = null);
                      VoiceRoomChatToast.show(context, 'Deleted "$title"');
                    }
                  },
                  child: Icon(
                    Icons.delete_outline_rounded,
                    color: _mutedGray,
                    size: 19.r,
                  ),
                )
              else
                SizedBox(width: 19.r),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFFF1F2F5)),
        Expanded(
          child: tracks.isEmpty
              ? _buildEmptyState(
                  'No songs in $title yet',
                  'Tap the + or heart icon on any song to save it here',
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    16.w,
                    6.h,
                    14.w,
                    bottomSafe > 0 ? bottomSafe + 24.h : 24.h,
                  ),
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  itemCount: tracks.length,
                  itemBuilder: (_, i) => _buildWePlaySongRow(tracks[i]),
                ),
        ),
      ],
    );
  }

  // ==========================================
  // TAB 1: SHARED (Top 20 VR Songs + Bottom Refresh)
  // ==========================================
  Widget _buildSharedTab(double bottomSafe) {
    if (_isLoading && _sharedTracks.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation<Color>(_cyan),
        ),
      );
    }

    if (_sharedTracks.isEmpty) {
      return _buildEmptyState(
        'No shared songs available',
        'Pull or tap Refresh to load top Voice Room tracks',
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(16.w, 4.h, 14.w, 12.h),
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            itemCount: _sharedTracks.length,
            itemBuilder: (_, i) => _buildWePlaySongRow(_sharedTracks[i]),
          ),
        ),
        // Bottom centered cyan Refresh button
        Container(
          width: double.infinity,
          padding: EdgeInsets.only(
            top: 8.h,
            bottom: bottomSafe > 0 ? bottomSafe + 10.h : 14.h,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Color(0xFFF3F4F6), width: 0.8),
            ),
          ),
          child: Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _isRefreshingShared
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      _loadAllData(forceRefreshShared: true);
                    },
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isRefreshingShared)
                      SizedBox(
                        width: 14.r,
                        height: 14.r,
                        child: const CircularProgressIndicator(
                          strokeWidth: 1.8,
                          valueColor: AlwaysStoppedAnimation<Color>(_cyan),
                        ),
                      )
                    else
                      Icon(Icons.refresh_rounded, color: _cyan, size: 15.r),
                    SizedBox(width: 4.w),
                    Text(
                      'Refresh',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: _cyan,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // TAB 2: RECENT
  // ==========================================
  Widget _buildRecentTab(double bottomSafe) {
    if (_recentTracks.isEmpty) {
      return _buildEmptyState(
        'No recent songs yet',
        'Songs you pick or play in Voice Rooms will appear here',
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        16.w,
        4.h,
        14.w,
        bottomSafe > 0 ? bottomSafe + 24.h : 24.h,
      ),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemCount: _recentTracks.length,
      itemBuilder: (_, i) => _buildWePlaySongRow(_recentTracks[i]),
    );
  }

  // ==========================================
  // SEARCH RESULTS
  // ==========================================
  Widget _buildSearchResultsBody(double bottomSafe) {
    if (_isSearching && _searchResults.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation<Color>(_cyan),
        ),
      );
    }

    if (_searchResults.isEmpty) {
      return _buildEmptyState(
        'No songs found',
        'Try searching another artist or song title',
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        16.w,
        6.h,
        14.w,
        bottomSafe > 0 ? bottomSafe + 24.h : 24.h,
      ),
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      itemCount: _searchResults.length,
      itemBuilder: (_, i) => _buildWePlaySongRow(_searchResults[i]),
    );
  }

  // ==========================================
  // WEPLAY CLEAN SONG ROW (Title + Subtitle | '+' + Heart + 'Pick')
  // ==========================================
  Widget _buildWePlaySongRow(VoiceRoomMusicTrack track) {
    final isLiked = _favoriteTrackIds.contains(track.id);
    final subtitleParts = <String>[];
    if (track.artist.trim().isNotEmpty) {
      subtitleParts.add(track.artist.trim());
    }
    if (track.addedByUsername != null && track.addedByUsername!.trim().isNotEmpty) {
      subtitleParts.add('Uploaded by: ${track.addedByUsername!.trim()}');
    } else if (track.genre.trim().isNotEmpty && track.genre.trim() != 'General') {
      subtitleParts.add(track.genre.trim());
    }
    final subtitle = subtitleParts.isNotEmpty ? subtitleParts.join(' | ') : 'Music';

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 7.5.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Title & Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: _darkText,
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: _mutedGray,
                    fontSize: 9.5.sp,
                    fontWeight: FontWeight.w400,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),

          SizedBox(width: 6.w),

          // '+' Add to Playlist
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.lightImpact();
              showAddToVoiceRoomPlaylistSheet(
                context,
                track,
                onUpdated: _refreshPlaylistsAndFavorites,
              );
            },
            child: Padding(
              padding: EdgeInsets.all(5.r),
              child: Icon(
                Icons.add_rounded,
                color: _iconGray,
                size: 17.r,
              ),
            ),
          ),

          SizedBox(width: 1.w),

          // Heart (Like / Favorites)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggleFavorite(track),
            child: Padding(
              padding: EdgeInsets.all(5.r),
              child: Icon(
                isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: isLiked ? _heartPink : _iconGray,
                size: 16.r,
              ),
            ),
          ),

          SizedBox(width: 5.w),

          // Ice-cyan 'Pick' pill button
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _handlePickTrack(track),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 10.5.w, vertical: 4.5.h),
              decoration: BoxDecoration(
                color: _iceCyan,
                borderRadius: BorderRadius.circular(12.r),
              ),
              child: Text(
                'Pick',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: _cyan,
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(String title, String subtitle) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.music_note_rounded, color: const Color(0xFFD5D8DF), size: 38.r),
            SizedBox(height: 8.h),
            Text(
              title,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: const Color(0xFF6B7280),
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: _mutedGray,
                fontSize: 9.5.sp,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
