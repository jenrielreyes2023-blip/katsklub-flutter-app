import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'dart:async';
import 'dart:math' as math;

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../utils/shimmer_clock.dart';
import '../models/couple.dart';
import '../models/post.dart';
import '../models/user.dart';
import '../models/story.dart';
import '../models/voice_room.dart';
import 'voice_room/voice_room_pin_screen.dart';
import 'story_viewer_screen.dart';
import '../services/feed_service.dart';
import '../services/auth_service.dart';
import '../services/couple_service.dart';
import '../widgets/comments_modal.dart';
import '../widgets/couple/couple_sheet.dart';
import '../widgets/loading_skeletons.dart';
import '../widgets/post_card.dart';
import '../widgets/share_post_sheet.dart';
import '../widgets/avatar_with_border.dart';
import '../widgets/profile_music_panel.dart';
import '../widgets/profile_music_badge.dart';
import '../widgets/user_avatar_with_frame.dart';
import '../widgets/featured_photos_section.dart';
import '../widgets/gifts/gift_wall_card.dart';
import '../widgets/feed_momentum_scroll_physics.dart';
import '../widgets/media_post_snap_coordinator.dart';
import '../widgets/profile_effect_widget.dart';
import '../widgets/profile_cover_media.dart';
import 'image_viewer_screen.dart';
import 'post_detail_screen.dart';
import 'repost_post_screen.dart';
import 'reels_viewer_screen.dart';
import 'user_profile_screen.dart';
import 'vertical_gallery_screen.dart';
import 'notifications_screen.dart';
import 'messages_screen.dart';
import 'admin_dashboard_screen.dart';
import 'settings_screen.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'edit_profile_screen.dart';
import 'cover_photo_editor_screen.dart';
import 'user_relations_screen.dart';
import 'visitors_screen.dart';
import 'package:image_picker/image_picker.dart';
import '../utils/animated_image_utils.dart';
import '../widgets/profile/profile_hero_header.dart';
import '../widgets/profile/profile_sections.dart';
import '../widgets/profile/profile_slivers.dart';
import '../widgets/profile/profile_sheets.dart';
import '../widgets/profile/profile_visitors_preview.dart';
export '../widgets/profile/profile_sheets.dart' show showProfileAboutSheet;

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    required this.user,
    required this.refreshToken,
    this.isTabActive = true,
    this.onLogout,
    this.onOpenCurrentUserProfile,
    this.onOpenUserProfile,
    this.onOpenNotifications,
    this.onBack,
    this.extraHeaderAction,
    this.onUserUpdated,
    super.key,
  });

  final User user;
  final int refreshToken;
  final bool isTabActive;
  final Future<void> Function()? onLogout;
  final VoidCallback? onOpenCurrentUserProfile;
  final ValueChanged<String>? onOpenUserProfile;
  final VoidCallback? onOpenNotifications;
  final VoidCallback? onBack;
  final Widget? extraHeaderAction;
  final ValueChanged<User>? onUserUpdated;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  final FeedService _feedService = FeedService();
  final AuthService _authService = AuthService();
  bool _isUpdatingCover = false;
  bool get isOwnProfile {
    if (widget.onLogout != null) return true;
    final currentMemUser = AuthService.currentMemoryUser ?? _authService.currentUser;
    final currentUsername = currentMemUser?.username?.trim().toLowerCase();
    final profileUsername = (_profileUser.username ?? widget.user.username)?.trim().toLowerCase();
    if (currentUsername != null &&
        currentUsername.isNotEmpty &&
        profileUsername != null &&
        profileUsername.isNotEmpty &&
        currentUsername == profileUsername) {
      return true;
    }
    final currentId = AuthService.currentUserIdSync;
    final profileId = _profileUser.id ?? widget.user.id;
    if (currentId.isNotEmpty && profileId != null && currentId == profileId.toString()) {
      return true;
    }
    return false;
  }
  late TabController _tabController;
  late final ProfileTabBar _tabBar = ProfileTabBar(controller: _tabController);
  final GlobalKey _tabBarKey = GlobalKey();
  static const int _kMusicTab = 2;
  int _shownTab = 0;
  // Tabs that were opened stay alive; the others are not built at all.
  final Set<int> _openedTabs = {0};
  int? _firstOpenedTab;
  // How far each tab was scrolled past the point where the tab bar is pinned.
  final Map<int, double> _tabScrollOffsets = {};
  // A hidden tab keeps its last content until it is shown again.
  final Map<int, (int, Widget)> _tabContents = {};
  int _contentVersion = 0;
  int _musicRefreshToken = 0;
  // Same post, same widget: a rebuild of the profile skips unchanged cards.
  Expando<PostCard> _postCards = Expando<PostCard>();
  List<Post> _profilePostsValue = [];
  List<Post> _cachedProfilePosts = const [];
  List<Post> _cachedDiscussionPosts = const [];
  List<Post> _cachedMediaReels = const [];
  Map<String, int> _profilePostIndexById = const {};
  Map<String, int> _discussionPostIndexById = const {};
  Map<String, int> _mediaReelIndexById = const {};

  List<Post> get _profilePosts => _profilePostsValue;

  set _profilePosts(List<Post> value) {
    _profilePostsValue = value;
    _cachedProfilePosts =
        value.where((post) => !post.isReel && !post.isDiscussion).toList();
    _cachedDiscussionPosts =
        value.where((post) => post.isDiscussion).toList();
    _cachedMediaReels = value
        .where((post) =>
            post.isReel &&
            (post.videoUrl.trim().isNotEmpty || post.imageUrls.isNotEmpty))
        .toList();
    _profilePostIndexById = {
      for (var i = 0; i < _cachedProfilePosts.length; i++)
        _cachedProfilePosts[i].id: i,
    };
    _discussionPostIndexById = {
      for (var i = 0; i < _cachedDiscussionPosts.length; i++)
        _cachedDiscussionPosts[i].id: i,
    };
    _mediaReelIndexById = {
      for (var i = 0; i < _cachedMediaReels.length; i++)
        _cachedMediaReels[i].id: i,
    };
  }

  Map<String, int> _indexMapFor(List<Post> posts) {
    if (identical(posts, _cachedProfilePosts)) return _profilePostIndexById;
    if (identical(posts, _cachedDiscussionPosts)) {
      return _discussionPostIndexById;
    }
    return const {};
  }

  List<Story> _stories = [];
  bool _isLoadingProfilePosts = true;
  bool _hasLoadedInitialContent = false;
  late User _profileUser;
  bool _isUpdatingFollow = false;
  bool _isOpeningMessage = false;
  bool _hasStartedInitialLoad = false;
  bool _pendingRefresh = false;
  int? _profilePostCount;
  int _nextOffset = 0;
  bool _hasMore = true;
  bool _isLoadingMore = false;
  // Bumped on every full (re)load so responses from older requests are ignored.
  int _postsLoadGeneration = 0;
  DateTime? _loadMoreRetryAfter;
  bool _isRefreshingPosts = false;
  bool _postsLoadFailed = false;
  static const double _kProfileToolbarHeight = 52.0;
  static const Duration _kLoadMoreRetryDelay = Duration(seconds: 5);

  final ScrollController _scrollController = ScrollController();
  final GlobalKey<GiftWallCardState> _giftWallKey = GlobalKey<GiftWallCardState>();
  final ValueNotifier<bool> _headerEffectActiveNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _isTopBarCollapsedNotifier = ValueNotifier<bool>(false);
  late final ValueNotifier<VisitorsPreview> _visitorsNotifier =
      ValueNotifier(VisitorsPreview.fromUser(widget.user));
  int _visitorsRequest = 0;
  final ValueNotifier<double> _effectScrollOffsetNotifier = ValueNotifier<double>(0.0);
  double _lastTopBarFadeThreshold = 40.0;
  late final MediaPostSnapCoordinator _mediaSnapCoordinator;
  ProfileHeroSliverDelegate? _heroDelegate;

  ProfileHeroSliverDelegate _reuseHeroDelegate(
    ProfileHeroSliverDelegate candidate,
  ) {
    final cached = _heroDelegate;
    if (cached != null &&
        !candidate.shouldRebuild(cached) &&
        cached.fadeStart == candidate.fadeStart &&
        cached.fadeEnd == candidate.fadeEnd) {
      return cached;
    }
    _heroDelegate = candidate;
    return candidate;
  }

  bool get _hasProfileEffect {
    final effect = _profileUser.profileEffect?.trim();
    return effect != null && effect.isNotEmpty && effect != 'none';
  }
  StreamSubscription<String>? _postDeletedSubscription;
  StreamSubscription<String>? _postHiddenSubscription;
  StreamSubscription<Post>? _postCreatedSubscription;
  StreamSubscription<Post>? _postUpdatedSubscription;
  StreamSubscription<CommentCountChange>? _commentCountSubscription;
  StreamSubscription<ProfileStatsChange>? _profileStatsSubscription;
  StreamSubscription<void>? _postcardThemesResetSubscription;
  int _effectVersion = 0;
  // Effect whose intro was already shown; scrolling back up resumes on the loop.
  String? _playedEffectIntroKey;

  String get _effectKey =>
      'profile_effect_${_profileUser.username}_${_profileUser.profileEffect}_$_effectVersion';
  List<User> _followSuggestions = [];
  final Set<String> _loadingSuggestedUsernames = {};
  List<Post> _reelsSuggestions = [];
  VoiceRoom? _activeVoiceRoom;
  CoupleState? _couple;
  int _coupleRequest = 0;

  Future<void> _loadSuggestions() async {
    try {
      final suggestions = await _feedService.loadFollowSuggestions();
      if (mounted) {
        setState(() {
          _followSuggestions = suggestions;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadReelsSuggestions() async {
    try {
      final result = await _feedService.loadReels(limit: 6);
      if (mounted) {
        setState(() {
          _reelsSuggestions = result.posts;
        });
      }
    } catch (_) {}
  }

  String _equippedAdminFrame = equippedAdminFrameNotifier.value;

  void _handleAdminFrameChanged() {
    if (mounted) {
      setState(() {
        _equippedAdminFrame = equippedAdminFrameNotifier.value;
      });
    }
  }

  Future<void> _loadEquippedAdminFrame() async {
    if (!isOwnProfile) return;
    final serverFrame = _profileUser.avatarFrame?.trim();
    if (serverFrame != null && serverFrame.isNotEmpty && serverFrame != 'none') {
      equippedAdminFrameNotifier.value = serverFrame;
    } else {
      equippedAdminFrameNotifier.value = 'none';
    }
    final next = equippedAdminFrameNotifier.value;
    if (mounted && _equippedAdminFrame != next) {
      setState(() {
        _equippedAdminFrame = next;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    equippedAdminFrameNotifier.addListener(_handleAdminFrameChanged);
    _profileUser = widget.user;
    _profilePostCount =
        widget.user.postCount > 0 ? widget.user.postCount : null;
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_handleTabChanged);
    _scrollController.addListener(_handleScroll);
    _mediaSnapCoordinator = MediaPostSnapCoordinator(
      controller: _scrollController,
      topInsetBuilder: () =>
          (mounted ? MediaQuery.paddingOf(context).top : 0.0) +
          _kProfileToolbarHeight +
          kProfileTabBarHeight,
    );
    _headerEffectActiveNotifier.value = widget.isTabActive;
    if (AuthService.currentMemoryUser == null) {
      _authService.getSavedUser().then((saved) {
        if (saved != null && mounted) {
          // The cards read the signed-in user while building
          setState(() => _postCards = Expando<PostCard>());
        }
      });
    }
    _bindFeedEvents();
    if (widget.isTabActive) {
      _triggerInitialLoads();
    }
  }

  bool _suggestionsRequested = false;
  bool _reelsSuggestionsRequested = false;

  void _maybeLoadSuggestionsIfEmpty() {
    if (_suggestionsRequested) return;
    if (_cachedProfilePosts.isNotEmpty || _cachedDiscussionPosts.isNotEmpty) {
      return;
    }
    _suggestionsRequested = true;
    _loadSuggestions();
  }

  void _maybeLoadReelsSuggestionsIfEmpty() {
    if (_reelsSuggestionsRequested) return;
    if (_cachedMediaReels.isNotEmpty) return;
    _reelsSuggestionsRequested = true;
    _loadReelsSuggestions();
  }

  void _triggerInitialLoads() {
    _hasStartedInitialLoad = true;
    _pendingRefresh = false;
    _reloadUserProfile();
    _loadProfilePosts();
    _loadStories();
    _loadEquippedAdminFrame();
    _loadActiveVoiceRoom();
    _loadCouple();
  }

  @override
  void didUpdateWidget(ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final becameActive = !oldWidget.isTabActive && widget.isTabActive;
    if (becameActive) {
      _effectVersion++;
      _headerEffectActiveNotifier.value =
          _scrollController.hasClients ? _scrollController.offset < 360 : true;
    } else if (oldWidget.isTabActive && !widget.isTabActive) {
      _headerEffectActiveNotifier.value = false;
    }

    final userChanged = oldWidget.user.username != widget.user.username;
    final refreshChanged = oldWidget.refreshToken != widget.refreshToken;

    if (refreshChanged || userChanged) {
      _profileUser = widget.user;
      _profilePostCount =
          widget.user.postCount > 0 ? widget.user.postCount : null;
      if (userChanged) {
        _visitorsRequest++;
        _coupleRequest++;
        _couple = null;
        _visitorsNotifier.value = VisitorsPreview.fromUser(widget.user);
        _hasLoadedInitialContent = false;
        _postsLoadGeneration++;
        _profilePosts = [];
        _isLoadingProfilePosts = true;
        _isLoadingMore = false;
        _isRefreshingPosts = false;
        _postsLoadFailed = false;
        _nextOffset = 0;
        _hasMore = true;
        _loadMoreRetryAfter = null;
        _isTopBarCollapsedNotifier.value = false;
        _effectScrollOffsetNotifier.value = 0.0;
        _suggestionsRequested = false;
        _reelsSuggestionsRequested = false;
        _followSuggestions = [];
        _reelsSuggestions = [];
        _openedTabs
          ..clear()
          ..add(_shownTab);
        _tabContents.clear();
        _tabScrollOffsets.clear();
      }
      if (widget.isTabActive) {
        _triggerInitialLoads();
      } else {
        _pendingRefresh = true;
      }
    } else if (becameActive && (!_hasStartedInitialLoad || _pendingRefresh)) {
      _triggerInitialLoads();
    } else if (becameActive) {
      // The partner may have answered in the meantime
      _loadCouple();
    }
  }

  @override
  void dispose() {
    SharedShimmerClock.resumeAfterScroll();
    equippedAdminFrameNotifier.removeListener(_handleAdminFrameChanged);
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _scrollController.removeListener(_handleScroll);
    _mediaSnapCoordinator.clearKeys();
    _mediaSnapCoordinator.dispose();
    _scrollController.dispose();
    _headerEffectActiveNotifier.dispose();
    _isTopBarCollapsedNotifier.dispose();
    _effectScrollOffsetNotifier.dispose();
    _visitorsNotifier.dispose();
    _postDeletedSubscription?.cancel();
    _postHiddenSubscription?.cancel();
    _postCreatedSubscription?.cancel();
    _postUpdatedSubscription?.cancel();
    _commentCountSubscription?.cancel();
    _profileStatsSubscription?.cancel();
    _postcardThemesResetSubscription?.cancel();
    super.dispose();
  }

  void _bindFeedEvents() {
    _postDeletedSubscription =
        FeedService.postDeletedStream.listen(_removePostById);
    _postHiddenSubscription =
        FeedService.postHiddenStream.listen(_removePostById);
    _postCreatedSubscription =
        FeedService.postCreatedStream.listen(_handleCreatedPost);
    _postUpdatedSubscription =
        FeedService.postUpdatedStream.listen(_replacePost);
    _commentCountSubscription =
        FeedService.commentCountChangedStream.listen(_applyCommentCountChange);
    _profileStatsSubscription =
        FeedService.profileStatsChangedStream.listen(_applyProfileStatsChange);
    _postcardThemesResetSubscription = FeedService.postcardThemesResetStream
        .listen((_) => _clearAllPostcardThemes());
  }

  void _applyProfileStatsChange(ProfileStatsChange event) {
    if (!mounted) {
      return;
    }

    final profileUsername = _profileUser.username?.trim().toLowerCase() ?? '';
    final eventUsername = event.username.trim().toLowerCase();
    if (profileUsername.isEmpty || profileUsername != eventUsername) {
      return;
    }

    final nextUser = event.user ??
        _profileUser.copyWith(
          followersCount: event.followersCount,
          followingCount: event.followingCount,
          isFollowing: event.isFollowing,
        );
    final nextTheme = nextUser.postcardTheme ?? '';

    setState(() {
      _profileUser = nextUser;
      _profilePosts = _profilePosts
          .map(
            (item) => item.authorUsername.trim().toLowerCase() == eventUsername
                ? item.copyWith(authorPostcardTheme: nextTheme)
                : item,
          )
          .toList();
    });
  }

  void _removePostById(String postId) {
    if (!mounted) {
      return;
    }

    var removedCount = 0;
    final nextPosts = _profilePosts.where((item) {
      final shouldKeep = item.id != postId;
      if (!shouldKeep) {
        removedCount++;
      }
      return shouldKeep;
    }).toList();

    if (removedCount == 0) {
      return;
    }

    setState(() {
      _profilePosts = nextPosts;
      if (_profilePostCount != null && _profilePostCount! > 0) {
        _profilePostCount =
            (_profilePostCount! - removedCount).clamp(0, 1 << 31);
      }
    });
  }

  void _handleCreatedPost(Post createdPost) {
    if (!mounted || createdPost.isReel) {
      return;
    }

    final profileUsername = _profileUser.username?.trim().toLowerCase() ?? '';
    final authorUsername = createdPost.authorUsername.trim().toLowerCase();
    if (profileUsername.isEmpty || profileUsername != authorUsername) {
      return;
    }

    final alreadyExists =
        _profilePosts.any((item) => item.id == createdPost.id);
    setState(() {
      _profilePosts = [
        createdPost,
        ..._profilePosts.where((item) => item.id != createdPost.id),
      ];
      if (!alreadyExists) {
        _profilePostCount = (_profilePostCount ?? 0) + 1;
      }
    });
  }

  void _applyCommentCountChange(CommentCountChange event) {
    if (!mounted) {
      return;
    }
    if (!_profilePosts.any((item) => item.id == event.postId)) {
      return;
    }

    setState(() {
      _profilePosts = _profilePosts
          .map(
            (item) => item.id == event.postId
                ? item.copyWith(commentCount: event.commentCount)
                : item,
          )
          .toList();
    });
  }

  void _handleTabChanged() {
    final index = _tabController.index;
    if (index != _shownTab) {
      _keepTabBarInPlace(from: _shownTab, to: index);
      _shownTab = index;
      _firstOpenedTab = _openedTabs.add(index) ? index : null;
      if (index == _kMusicTab) {
        // Shows the playlists it already has while it checks for changes
        _musicRefreshToken++;
        _tabContents.remove(_kMusicTab);
      }
    }
    // Loading more waits for the tab animation, so they don't share frames
    if (_tabController.indexIsChanging) return;
    if (index == 1) _maybeLoadReelsSuggestionsIfEmpty();
    _schedulePostsFill();
  }

  /// All tabs share one scroll view. While the tab bar is pinned it stays
  /// pinned, and each tab opens where it was left. While the header is still
  /// visible nothing moves.
  void _keepTabBarInPlace({required int from, required int to}) {
    final tabBar = _tabBarKey.currentContext?.findRenderObject();
    if (!_scrollController.hasClients || tabBar is! RenderSliver) return;
    final position = _scrollController.position;
    final pinnedAt = tabBar.constraints.precedingScrollExtent -
        MediaQuery.paddingOf(context).top -
        _kProfileToolbarHeight;
    final past = position.pixels - pinnedAt;
    if (past < -0.5) {
      _tabScrollOffsets.clear();
      return;
    }
    _tabScrollOffsets[from] = math.max(0.0, past);
    // Stops a fling that belongs to the tab that is going away
    position.jumpTo(position.pixels);
    // The next layout, with the new tab, uses this without a frame in between
    position.correctPixels(pinnedAt + (_tabScrollOffsets[to] ?? 0));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _handleScroll();
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }

    final offset = _scrollController.offset;
    final isCollapsed = offset >= _lastTopBarFadeThreshold;
    if (_isTopBarCollapsedNotifier.value != isCollapsed) {
      _isTopBarCollapsedNotifier.value = isCollapsed;
    }

    final isEffectActive = widget.isTabActive && offset < 360;
    if (_headerEffectActiveNotifier.value != isEffectActive) {
      _headerEffectActiveNotifier.value = isEffectActive;
    }
    if (_hasProfileEffect && isEffectActive) {
      // Track every pixel so the effect stays locked to the header. This only
      // updates a transform/clip; the effect itself is a cached child.
      _effectScrollOffsetNotifier.value = offset.clamp(0.0, 420.0);
    }

    if (_isLoadingProfilePosts || _isLoadingMore || !_hasMore) {
      return;
    }
    final retryAfter = _loadMoreRetryAfter;
    if (retryAfter != null && DateTime.now().isBefore(retryAfter)) {
      return;
    }

    if (_scrollController.position.extentAfter < 1200) {
      _loadMoreProfilePosts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwnProfile = this.isOwnProfile;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _contentVersion++;
    final displayedPostCount = _profilePostCount ??
        (_isLoadingProfilePosts && _profilePosts.isEmpty
            ? null
            : _profilePosts.length);
    final canGoBack = widget.onBack != null || Navigator.of(context).canPop();

    final topPadding = MediaQuery.paddingOf(context).top;
    final pinnedBarHeight = topPadding + _kProfileToolbarHeight;
    final hasCover = (_profileUser.coverUrl?.trim() ?? '').isNotEmpty;
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35);
    final double avatarSize = 76.0.r;
    // The same with or without a cover, so adding, removing or loading one
    // never moves the avatar and everything below it.
    final double rawCoverHeight = topPadding + 114.h;
    final double coverHeight =
        math.max(rawCoverHeight, pinnedBarHeight + 24.0);
    // Half of the avatar sits on the cover. The photo fades out about 22.h above
    // the bottom of the cover area, so that is where its edge is seen. On short
    // screens the avatar stays just clear of the top bar instead.
    final double overlap = math.min(
      avatarSize / 2 + 22.h,
      coverHeight - pinnedBarHeight - 6.0,
    );
    final double belowCover =
        math.max(avatarSize - overlap + 6.0, (58.h * textScale) + 2.0);
    const double bottomPad = 4.0;
    final double fadeEnd = math.max(
      16.0,
      (coverHeight + belowCover + bottomPad) - pinnedBarHeight - 10.0,
    );
    final double fadeStart = fadeEnd * 0.20;
    _lastTopBarFadeThreshold = (fadeStart + fadeEnd) * 0.5;

    final scaffold = Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            RefreshIndicator(
              edgeOffset: pinnedBarHeight,
              onRefresh: () async {
                await Future.wait([
                  _reloadUserProfile(),
                  _loadProfilePosts(),
                  _loadStories(),
                  _loadActiveVoiceRoom(),
                  _loadCouple(),
                  if (_openedTabs.contains(_kMusicTab)) _refreshMusic(),
                  if (_giftWallKey.currentState case final wall?) wall.reload(),
                ]);
                await Future.delayed(const Duration(milliseconds: 300));
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) =>
                    _handleProfileScrollNotification(
                  notification,
                  _snapCandidatePosts(),
                ),
                child: CustomScrollView(
                  controller: _scrollController,
                  cacheExtent: 600,
                  physics: const FeedMomentumScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  slivers: [
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _reuseHeroDelegate(ProfileHeroSliverDelegate(
                        theme: Theme.of(context),
                        user: _profileUser,
                        stories: _stories,
                        isOwnProfile: isOwnProfile,
                        canGoBack: canGoBack,
                        equippedAdminFrame: _equippedAdminFrame,
                        isUpdatingCover: _isUpdatingCover,
                        topPadding: topPadding,
                        pinnedBarHeight: pinnedBarHeight,
                        coverHeight: coverHeight,
                        avatarSize: avatarSize,
                        overlap: overlap,
                        belowCover: belowCover,
                        bottomPad: bottomPad,
                        fadeStart: fadeStart,
                        fadeEnd: fadeEnd,
                        onBack: _goBack,
                        onOpenNotifications: _openNotifications,
                        onShowMenu: () => _showMenu(context),
                        onTapStory: () =>
                            _openUserStories(_profileUser.username ?? ''),
                        postCount: displayedPostCount,
                        onTapFollowing: () => _openUserList(false),
                        onTapFollowers: () => _openUserList(true),
                        onChangeCover:
                            isOwnProfile ? _handleChangeCoverPhoto : null,
                        onViewCover: _handleViewCoverPhoto,
                        extraHeaderAction: widget.extraHeaderAction,
                        voiceRoom: _activeVoiceRoom,
                        onOpenVoiceRoom: _openVoiceRoom,
                        couple: _couple,
                        onOpenCouple: _openCouple,
                      )),
                    ),
                    AnchoredSliverToBoxAdapter(
                      child: RepaintBoundary(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!isOwnProfile &&
                                (_profileUser.username?.trim().isNotEmpty ??
                                    false)) ...[
                              ProfileActionRow(
                                user: _profileUser,
                                isOwnProfile: isOwnProfile,
                                isUpdatingFollow: _isUpdatingFollow,
                                onToggleFollow: _toggleFollow,
                                isOpeningMessage: _isOpeningMessage,
                                onMessage: _openMessage,
                              ),
                              const SizedBox(height: 10),
                            ],
                            ListenableBuilder(
                              listenable: _tabController,
                              builder: (context, _) => ProfileBio(
                                user: _profileUser,
                                isOwnProfile: isOwnProfile,
                                isTabActive: widget.isTabActive &&
                                    _tabController.index == 0,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ProfileMetadataRow(user: _profileUser),
                            const SizedBox(height: 16),
                            FeaturedPhotosSection(
                              key: ValueKey(
                                  'featured_photos_${_profileUser.username}'),
                              user: _profileUser,
                              isOwnProfile: isOwnProfile,
                              visitorsPreview: isOwnProfile
                                  ? ProfileVisitorsPreview(
                                      preview: _visitorsNotifier,
                                      onTap: _openVisitors,
                                    )
                                  : null,
                              onUpdated: (updatedUser) {
                                if (!mounted) return;
                                setState(() {
                                  _profileUser = updatedUser;
                                });
                                widget.onUserUpdated?.call(updatedUser);
                              },
                            ),
                            GiftWallCard(
                              key: _giftWallKey,
                              user: _profileUser,
                              isOwnProfile: isOwnProfile,
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    SliverPersistentHeader(
                      key: _tabBarKey,
                      pinned: true,
                      delegate: ProfileTabBarHeaderDelegate(child: _tabBar),
                    ),
                    for (var tab = 0; tab < _tabController.length; tab++)
                      ListenableBuilder(
                        key: ValueKey('profile_tab_$tab'),
                        listenable: _tabController,
                        builder: (context, _) => _buildTabSliver(
                          tab,
                          pinnedBarHeight + kProfileTabBarHeight,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_hasProfileEffect)
              Positioned.fill(
                child: ValueListenableBuilder<bool>(
                  valueListenable: _headerEffectActiveNotifier,
                  builder: (context, isEffectActive, _) {
                    if (!isEffectActive) {
                      return const SizedBox.shrink();
                    }
                    return IgnorePointer(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _effectScrollOffsetNotifier,
                        builder: (context, scrollOffset, effectChild) {
                          final rawT = ((scrollOffset - fadeStart) /
                                  (fadeEnd - fadeStart))
                              .clamp(0.0, 1.0);
                          final clipTop = pinnedBarHeight *
                              Curves.easeOut.transform(rawT);
                          final effectLayer = Transform.translate(
                            offset: Offset(0, -scrollOffset),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: effectChild,
                            ),
                          );
                          if (clipTop <= 0) {
                            return ClipRect(child: effectLayer);
                          }
                          return ClipRect(
                            clipper: TopInsetClipper(topInset: clipTop),
                            child: effectLayer,
                          );
                        },
                        child: RepaintBoundary(
                          child: ProfileEffectWidget(
                            key: ValueKey(_effectKey),
                            effect: _profileUser.profileEffect!,
                            isActive: isEffectActive,
                            skipIntro: _playedEffectIntroKey == _effectKey,
                            onIntroStarted: () =>
                                _playedEffectIntroKey = _effectKey,
                            applyBottomFade: false,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );

    return ValueListenableBuilder<bool>(
      valueListenable: _isTopBarCollapsedNotifier,
      builder: (context, isCollapsed, child) {
        final useLightStatusIcons = isDark || (hasCover && !isCollapsed);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                useLightStatusIcons ? Brightness.light : Brightness.dark,
            statusBarBrightness:
                useLightStatusIcons ? Brightness.dark : Brightness.light,
            systemNavigationBarColor:
                isDark ? const Color(0xFF18191A) : Colors.white,
            systemNavigationBarIconBrightness:
                isDark ? Brightness.light : Brightness.dark,
            systemNavigationBarDividerColor:
                isDark ? const Color(0xFF18191A) : Colors.white,
          ),
          child: child!,
        );
      },
      child: scaffold,
    );
  }

  void _goBack() {
    final onBack = widget.onBack;
    if (onBack != null) {
      onBack();
      return;
    }

    Navigator.of(context).maybePop();
  }

  Future<void> _refreshMusic() async {
    setState(() => _musicRefreshToken++);
  }

  Widget _buildTabSliver(int tab, double pinnedExtent) {
    final active = _tabController.index == tab;
    if (!_openedTabs.contains(tab)) {
      return const SliverToBoxAdapter();
    }
    var content = _tabContents[tab];
    if (content == null || (active && content.$1 != _contentVersion)) {
      content = (_contentVersion, _buildTabContent(tab));
      _tabContents[tab] = content;
    }
    return ProfileTabSliver(
      active: active,
      pinnedExtent: pinnedExtent,
      precache: !(_tabController.indexIsChanging && _firstOpenedTab == tab),
      sliver: TickerMode(enabled: active, child: content.$2),
    );
  }

  Widget _buildTabContent(int tab) {
    final isOwnProfile = this.isOwnProfile;
    final isLockedPrivate =
        _profileUser.isPrivate && !isOwnProfile && !_profileUser.isFollowing;
    if (isLockedPrivate) {
      return _buildPrivateLockedSliver();
    }

    if (_isLoadingProfilePosts) {
      return SliverList(
        delegate: SliverChildListDelegate.fixed(
          const [
            PostSkeletonCard(variant: 0),
            PostSkeletonCard(variant: 1),
          ],
        ),
      );
    }

    switch (tab) {
      case 1:
        return _buildReelsGridSliver();
      case _kMusicTab:
        return SliverToBoxAdapter(
          child: ProfileMusicPanel(
            username: _profileUser.username?.trim() ?? '',
            canManagePlaylists: isOwnProfile,
            refreshToken: _musicRefreshToken,
          ),
        );
      case 3:
        return _buildPostListSliver(
          posts: _cachedDiscussionPosts,
          emptyMessage: 'No discussions yet',
        );
      default:
        return _buildPostListSliver(
          posts: _cachedProfilePosts,
          emptyMessage: 'No posts yet',
        );
    }
  }

  Widget _buildPrivateLockedSliver() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 56),
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF242526) : const Color(0xFFF3F4F6),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.lock_outline_rounded,
                color:
                    isDark ? const Color(0xFFB0B3B8) : const Color(0xFF6B7280),
                size: 30,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'This account is private',
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                color:
                    isDark ? const Color(0xFFE4E6EB) : const Color(0xFF111827),
                fontWeight: FontWeight.w700,
                fontSize: 17.sp,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _profileUser.isRequested
                  ? 'Your follow request is pending approval.'
                  : 'Follow this account to see their posts.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                color:
                    isDark ? const Color(0xFFB0B3B8) : const Color(0xFF6B7280),
                fontSize: 14.sp,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostListSliver({
    required List<Post> posts,
    required String emptyMessage,
  }) {
    if (posts.isEmpty) {
      if (_isSearchingMorePosts) return _buildSearchingSliver();
      return _buildEmptyStateWithSuggestions(
        _postsLoadFailed ? _kPostsLoadFailedMessage : emptyMessage,
      );
    }

    final itemCount = posts.length + (_isLoadingMore ? 3 : 0);
    final indexById = _indexMapFor(posts);

    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          if (index >= posts.length) {
            return PostSkeletonCard(variant: index % 4);
          }
          return _buildSnappablePostCard(posts[index]);
        },
        childCount: itemCount,
        findChildIndexCallback: (Key key) {
          if (key is ValueKey<String>) {
            final id = key.value.replaceFirst('profile-post-card-', '');
            return indexById[id];
          }
          return null;
        },
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: true,
      ),
    );
  }

  List<Post> _snapCandidatePosts() {
    if (_tabController.index == 0) {
      return _cachedProfilePosts;
    }
    if (_tabController.index == 3) {
      return _cachedDiscussionPosts;
    }
    return const <Post>[];
  }

  bool _handleProfileScrollNotification(
    ScrollNotification notification,
    List<Post> posts,
  ) {
    if (notification is ScrollStartNotification) {
      SharedShimmerClock.pauseForScroll();
    } else if (notification is ScrollEndNotification) {
      SharedShimmerClock.resumeAfterScroll();
    }
    _mediaSnapCoordinator.handleNotification(
      notification,
      posts: posts,
      enabled: (_tabController.index == 0 || _tabController.index == 3) &&
          posts.isNotEmpty,
      isMediaPost: hasSnappableMedia,
    );
    return false;
  }

  Widget _buildSnappablePostCard(Post post) {
    if (hasSnappableMedia(post)) {
      return KeyedSubtree(
        key: _mediaSnapCoordinator.keyForPost(post),
        child: _postCard(post),
      );
    }
    return _postCard(post);
  }

  static const String _kPostsLoadFailedMessage =
      "Couldn't load posts. Pull down to retry.";

  /// Later pages may still contain posts for the selected (empty) tab.
  bool get _isSearchingMorePosts => _hasMore && !_postsLoadFailed;

  Widget _buildSearchingSliver() {
    // Also covers a tab that became empty without a load (e.g. after a delete).
    _schedulePostsFill();
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 56),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFFFF7A45),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReelsGridSliver() {
    final reels = _cachedMediaReels;
    if (reels.isEmpty) {
      if (_isSearchingMorePosts) return _buildSearchingSliver();
      return _buildEmptyReelsWithSuggestions(
        _postsLoadFailed ? _kPostsLoadFailedMessage : 'No reels yet',
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.all(2),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          childAspectRatio: 0.62,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final reel = reels[index];
            return ReelCoverTile(
              key: ValueKey<String>('profile-reel-tile-${reel.id}'),
              reel: reel,
              onTap: () => _openProfileReel(reel),
            );
          },
          childCount: reels.length,
          findChildIndexCallback: (Key key) {
            if (key is ValueKey<String>) {
              final id = key.value.replaceFirst('profile-reel-tile-', '');
              return _mediaReelIndexById[id];
            }
            return null;
          },
          addAutomaticKeepAlives: false,
          addRepaintBoundaries: true,
        ),
      ),
    );
  }

  Future<void> _loadStories() async {
    try {
      final stories = await _feedService.loadStories();
      if (mounted && (stories.isNotEmpty || _stories.isNotEmpty)) {
        setState(() {
          _stories = stories;
        });
      }
    } catch (_) {}
  }

  void _openUserStories(String username) {
    if (username.isEmpty) return;
    final targetLower = username.trim().toLowerCase();
    final userStories = _stories.where((s) => s.authorUsername.trim().toLowerCase() == targetLower).toList();
    
    if (userStories.isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StoryViewerScreen(
            storyGroups: [userStories],
            initialGroupIndex: 0,
            initialStoryIndex: 0,
          ),
        ),
      );
    }
  }

  Future<void> _reloadUserProfile() async {
    final username = _profileUser.username?.trim().toLowerCase() ?? '';
    if (username.isEmpty) return;
    final visitorsLoad =
        isOwnProfile ? _loadVisitorsPreview(username) : Future.value();
    var profileLoaded = false;
    try {
      final user = await _feedService.loadUserProfile(username);
      if (user != null && mounted && _isShowingUser(username)) {
        setState(() {
          _profileUser = _withVisitors(user);
        });
        profileLoaded = true;
      }
    } catch (_) {}
    await visitorsLoad;
    await _saveOwnProfile(username, withProfile: profileLoaded);
  }

  bool _isShowingUser(String username) =>
      _profileUser.username?.trim().toLowerCase() == username;

  User _withVisitors(User user) => isOwnProfile
      ? user.copyWith(
          recentVisitors: _visitorsNotifier.value.visitors,
          newVisitorsCount: _visitorsNotifier.value.newCount,
        )
      : user;

  /// Updates only the visitors row; the rest of the profile is not rebuilt.
  Future<void> _loadVisitorsPreview(String username) async {
    final request = ++_visitorsRequest;
    final preview = await _feedService.loadVisitorsPreview(username);
    if (preview == null ||
        !mounted ||
        request != _visitorsRequest ||
        !_isShowingUser(username)) {
      return;
    }
    _visitorsNotifier.value = preview;
  }

  /// Keeps the saved copy current, so the next start opens with it. Without a
  /// freshly loaded profile only the visitors in it are updated.
  Future<void> _saveOwnProfile(
    String username, {
    required bool withProfile,
  }) async {
    if (!mounted || !_isShowingUser(username)) return;
    try {
      final saved = await AuthService().getSavedUser();
      if (saved == null || saved.username?.trim().toLowerCase() != username) {
        return;
      }
      if (!mounted || !_isShowingUser(username)) return;
      await AuthService()
          .saveCurrentUser(_withVisitors(withProfile ? _profileUser : saved));
    } catch (_) {}
  }

  Future<void> _openVisitors() async {
    final username = _profileUser.username?.trim().toLowerCase() ?? '';
    if (username.isEmpty) return;
    // Opening the list clears the badge; a count still loading is outdated.
    _visitorsRequest++;
    _visitorsNotifier.value =
        VisitorsPreview(visitors: _visitorsNotifier.value.visitors);
    unawaited(_feedService.markVisitorsAsChecked(username));

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => VisitorsScreen(currentUser: _profileUser),
      ),
    );
    if (!mounted) return;
    await _feedService.markVisitorsAsChecked(username);
    await _loadVisitorsPreview(username);
    await _saveOwnProfile(username, withProfile: false);
  }

  Future<void> _loadActiveVoiceRoom() async {
    final userId = _profileUser.id?.trim();
    final username = _profileUser.username?.trim();
    final identifier = (userId != null && userId.isNotEmpty)
        ? userId
        : (username ?? '');
    if (identifier.isEmpty) return;

    try {
      final res = await http.get(ApiConfig.uri('/api/voice-rooms/user/$identifier'));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['ok'] == true && data['hasRoom'] == true && data['room'] != null) {
          final room = VoiceRoom.fromJson(Map<String, dynamic>.from(data['room']));
          if (mounted) {
            setState(() {
              _activeVoiceRoom = room;
            });
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('[ProfileScreen] Error loading active voice room: $e');
    }
    if (mounted && _activeVoiceRoom != null) {
      setState(() {
        _activeVoiceRoom = null;
      });
    }
  }

  Future<void> _loadCouple() async {
    final username = _profileUser.username?.trim() ?? '';
    if (username.isEmpty) return;
    final request = ++_coupleRequest;
    try {
      final couple = await CoupleService().load(username);
      if (!mounted || request != _coupleRequest) return;
      setState(() => _couple = couple);
    } on CoupleException {
      // The ring that is already shown stays
    }
  }

  Future<void> _openCouple(CoupleState couple) async {
    final username = _profileUser.username?.trim() ?? '';
    if (username.isEmpty) return;
    await openCoupleEntry(context, username, seed: couple);
    if (mounted) _loadCouple();
  }

  Future<void> _openVoiceRoom(VoiceRoom room) async {
    final currentUser = await AuthService().getSavedUser();
    if (!mounted || currentUser == null) return;
    ProfileMusicBadge.pauseAll();
    await VoiceRoomPinScreen.tryOpen(context, room, currentUser);
    if (mounted) {
      _loadActiveVoiceRoom();
    }
  }

  Future<void> _loadProfilePosts() async {
    final generation = ++_postsLoadGeneration;
    final username = _profileUser.username?.trim() ?? '';
    if (username.isEmpty) {
      setState(() {
        _profilePosts = [];
        _isLoadingProfilePosts = false;
        _isLoadingMore = false;
        _nextOffset = 0;
        _hasMore = false;
      });
      return;
    }

    _loadMoreRetryAfter = null;
    _isRefreshingPosts = true;

    setState(() {
      _isLoadingProfilePosts =
          !_hasLoadedInitialContent && _profilePosts.isEmpty;
      _isLoadingMore = false;
    });

    try {
      final page = await _feedService.loadUserPosts(
        username,
        offset: 0,
        limit: 20,
      );
      if (!mounted || generation != _postsLoadGeneration) return;
      _mediaSnapCoordinator.clearKeys();
      setState(() {
        _profilePosts = page.posts;
        _profilePostCount =
            page.totalCount > 0 ? page.totalCount : page.posts.length;
        _isLoadingProfilePosts = false;
        _isRefreshingPosts = false;
        _postsLoadFailed = false;
        _hasLoadedInitialContent = true;
        _nextOffset = page.offset + page.posts.length;
        _hasMore = page.hasMore;
      });
      _schedulePostsFill();
      _maybeLoadSuggestionsIfEmpty();
    } catch (_) {
      if (!mounted || generation != _postsLoadGeneration) return;
      // Keep whatever is already on screen when a refresh fails.
      setState(() {
        _isLoadingProfilePosts = false;
        _isRefreshingPosts = false;
        _postsLoadFailed = true;
        _hasLoadedInitialContent = true;
      });
      _maybeLoadSuggestionsIfEmpty();
    }
  }

  /// The API pages all of a user's posts together, so the selected tab can be
  /// empty (or too short to scroll) while matching posts sit on later pages.
  /// Keeps loading until the tab is filled or there is nothing left.
  void _schedulePostsFill() {
    if (_tabController.index == _kMusicTab) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !widget.isTabActive ||
          _tabController.index == _kMusicTab ||
          _tabController.indexIsChanging ||
          _isLoadingProfilePosts ||
          _postsLoadFailed ||
          !_scrollController.hasClients ||
          (_profileUser.isPrivate &&
              !isOwnProfile &&
              !_profileUser.isFollowing)) {
        return;
      }
      if (_scrollController.position.extentAfter < 1200) {
        _loadMoreProfilePosts();
      }
    });
  }

  Future<void> _loadMoreProfilePosts() async {
    final username = _profileUser.username?.trim() ?? '';
    if (username.isEmpty ||
        _isLoadingMore ||
        _isRefreshingPosts ||
        !_hasMore) {
      return;
    }

    final generation = _postsLoadGeneration;
    setState(() {
      _isLoadingMore = true;
      _postsLoadFailed = false;
    });

    try {
      final page = await _feedService.loadUserPosts(
        username,
        offset: _nextOffset,
        limit: 20,
      );

      if (!mounted || generation != _postsLoadGeneration) return;

      setState(() {
        final seenPostIds = <String>{};
        final mergedPosts = <Post>[];

        for (final post in [..._profilePosts, ...page.posts]) {
          if (seenPostIds.add(post.id)) {
            mergedPosts.add(post);
          }
        }

        _profilePosts = mergedPosts;
        _nextOffset = page.offset + page.posts.length;
        _hasMore = page.hasMore;
        _isLoadingMore = false;
      });
      _schedulePostsFill();
    } catch (_) {
      if (!mounted || generation != _postsLoadGeneration) return;

      // Keep _hasMore so scrolling retries, but back off briefly so an offline
      // device does not fire a request on every scroll tick.
      _loadMoreRetryAfter = DateTime.now().add(_kLoadMoreRetryDelay);
      setState(() {
        _isLoadingMore = false;
        _postsLoadFailed = true;
      });
    }
  }

  Widget _postCard(Post post) {
    return _postCards[post] ??= PostCard(
      key: ValueKey<String>('profile-post-card-${post.id}'),
      post: post,
      onOpenPost: _openPost,
      onOpenImages: _openImages,
      onOpenAuthor: _openAuthor,
      onLike: _feedService.toggleLike,
      onPollVote: _feedService.votePoll,
      onDelete: _deletePost,
      onHide: _hidePost,
      onUpdate: _replacePost,
      onComment: _openComments,
      onRepost: _openRepostComposer,
      onShare: _showSharePlaceholder,
      onBookmark: _toggleBookmark,
      showPinnedBadge: true,
    );
  }

  Future<void> _openRepostComposer(Post post) async {
    final repostedPost = await Navigator.of(context).push<Post>(
      MaterialPageRoute(
        builder: (_) => RepostPostScreen(originalPost: post),
      ),
    );

    if (!mounted || repostedPost == null) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Post reposted.')),
    );
  }

  void _replacePost(Post updatedPost) {
    if (!mounted) {
      return;
    }

    final existsLocally = _profilePosts.any((item) => item.id == updatedPost.id);
    final profileUsername = _profileUser.username?.trim().toLowerCase() ?? '';
    final postAuthor = updatedPost.authorUsername.trim().toLowerCase();
    final isOwnPinnedUpdate =
        updatedPost.isPinned && profileUsername.isNotEmpty && profileUsername == postAuthor;

    if (!existsLocally && !isOwnPinnedUpdate) {
      return;
    }

    // Do not clear the snap keys here: they are GlobalKeys, so replacing them
    // remounts every visible media post (runs on each like).
    bool shouldReload = false;

    setState(() {
      if (isOwnPinnedUpdate) {
        final others = _profilePosts
            .where((item) => item.id != updatedPost.id)
            .map((item) => item.isPinned ? item.copyWith(isPinned: false) : item)
            .toList();
        _profilePosts = [updatedPost, ...others];
      } else {
        final wasPinnedLocally = _profilePosts.any((item) => item.id == updatedPost.id && item.isPinned);
        _profilePosts = _profilePosts
            .map((item) => item.id == updatedPost.id ? updatedPost : item)
            .toList();
        if (wasPinnedLocally && !updatedPost.isPinned) {
          shouldReload = true;
        }
      }
    });

    if (shouldReload) {
      _loadProfilePosts();
    }
  }

  void _clearAllPostcardThemes() {
    if (!mounted) {
      return;
    }

    setState(() {
      _profilePosts = _profilePosts.map((item) {
        Post? cleanOriginal;
        if (item.originalPost != null) {
          cleanOriginal = item.originalPost!.copyWith(authorPostcardTheme: '');
        }
        return item.copyWith(
          authorPostcardTheme: '',
          originalPost: cleanOriginal,
        );
      }).toList();
    });
  }

  Future<void> _openComments(Post post) async {
    final commentCount = await showCommentsModal(context: context, post: post);
    if (!mounted || commentCount == null) {
      return;
    }

    setState(() {
      _profilePosts = _profilePosts
          .map(
            (item) => item.id == post.id
                ? item.copyWith(commentCount: commentCount)
                : item,
          )
          .toList();
    });
  }

  Future<void> _deletePost(Post post) async {
    await _feedService.deletePost(post.id);
    if (!mounted) return;
    setState(() {
      _profilePosts =
          _profilePosts.where((item) => item.id != post.id).toList();
      if (_profilePostCount != null && _profilePostCount! > 0) {
        _profilePostCount = _profilePostCount! - 1;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Post successfully deleted.')),
    );
  }

  Future<void> _hidePost(Post post) async {
    final previousPosts = List<Post>.from(_profilePosts);
    final previousCount = _profilePostCount;

    setState(() {
      _profilePosts =
          _profilePosts.where((item) => item.id != post.id).toList();
      if (_profilePostCount != null && _profilePostCount! > 0) {
        _profilePostCount = _profilePostCount! - 1;
      }
    });

    try {
      await _feedService.hidePost(post.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Post hidden')),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profilePosts = previousPosts;
        _profilePostCount = previousCount;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to hide post.')),
      );
    }
  }

  void _openPost(Post post) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PostDetailScreen(
          postId: post.id,
          initialPost: post,
          currentUser: isOwnProfile ? _profileUser : (AuthService.currentMemoryUser ?? _authService.currentUser),
          onOpenCurrentUserProfile: widget.onOpenCurrentUserProfile,
          onOpenUserProfile: widget.onOpenUserProfile,
        ),
      ),
    );
  }

  void _openProfileReel(Post reel) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReelsViewerScreen(
          initialReel: reel,
          initialReelId: reel.id,
          initialPlaylist: _cachedMediaReels,
          loadMoreFromFeed: false,
        ),
      ),
    );
  }

  Future<void> _openImages(Post post, int index) async {
    if (post.imageUrls.length == 1) {
      final updated = await Navigator.of(context).push<Post>(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              ImageViewerScreen(
            imageUrls: post.imageUrls,
            initialIndex: index,
            post: post,
            currentUser: isOwnProfile ? _profileUser : (AuthService.currentMemoryUser ?? _authService.currentUser),
            postId: post.id,
            uploaderName: post.authorFullName,
            createdAt: post.createdAt,
            privacyLabel: post.privacyLabel,
            caption: post.text,
            likeCount: post.likeCount,
            commentCount: post.commentCount,
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(
              opacity: animation,
              child: child,
            );
          },
          transitionDuration: const Duration(milliseconds: 200),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          opaque: true,
          barrierColor: Colors.black,
        ),
      );
      if (updated != null && mounted) {
        _replacePost(updated);
      }
      return;
    }

    final updated = await Navigator.of(context).push<Post>(
      MaterialPageRoute(
        builder: (_) => VerticalGalleryScreen(
          imageUrls: post.imageUrls,
          initialIndex: index,
          post: post,
          currentUser: isOwnProfile ? _profileUser : (AuthService.currentMemoryUser ?? _authService.currentUser),
          postId: post.id,
          uploaderName: post.authorFullName,
          createdAt: post.createdAt,
          privacyLabel: post.privacyLabel,
          caption: post.text,
          likeCount: post.likeCount,
          commentCount: post.commentCount,
        ),
      ),
    );
    if (updated != null && mounted) {
      _replacePost(updated);
    }
  }

  void _openAuthor(Post post) {
    final authorUsername = post.authorUsername.trim();
    if (authorUsername.isEmpty) return;

    if (_isCurrentUser(authorUsername)) {
      widget.onOpenCurrentUserProfile?.call();
      return;
    }

    final onOpenUserProfile = widget.onOpenUserProfile;
    if (onOpenUserProfile != null) {
      onOpenUserProfile(authorUsername);
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: authorUsername),
      ),
    );
  }

  void _openNotifications() {
    final onOpenNotifications = widget.onOpenNotifications;
    if (onOpenNotifications != null) {
      onOpenNotifications();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
  }

  bool _isCurrentUser(String username) {
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.isEmpty) return false;
    final currentUsername = AuthService.currentMemoryUser?.username?.trim().toLowerCase() ??
        _authService.currentUser?.username?.trim().toLowerCase() ??
        (isOwnProfile ? _profileUser.username?.trim().toLowerCase() : null);
    return currentUsername != null &&
        currentUsername.isNotEmpty &&
        cleanUsername == currentUsername;
  }

  void _showSharePlaceholder(Post post) async {
    final currentUser = await AuthService().getSavedUser();
    if (!mounted) return;
    SharePostSheet.show(
      context,
      post: post,
      currentUser: currentUser,
    );
  }

  Future<void> _toggleBookmark(Post post) async {
    try {
      final updatedPost = await _feedService.toggleBookmark(post);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(updatedPost.bookmarkedByMe
              ? 'Added to Bookmarks'
              : 'Removed from Bookmarks'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to bookmark: $e')),
      );
    }
  }

  Future<void> _handleCopyProfileLink() async {
    final username = _profileUser.username?.trim() ?? '';
    final path = username.isEmpty ? 'profile' : 'profile/$username';
    await Clipboard.setData(ClipboardData(text: 'https://katsklub.co.uk/$path'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profile link copied.')),
    );
  }

  void _handleViewCoverPhoto() {
    final cover = _profileUser.coverUrl?.trim();
    if (cover == null || cover.isEmpty) return;

    if (isVideoCoverUrl(cover)) {
      Navigator.of(context).push(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              LiveCoverViewerScreen(
            videoUrl: cover,
            uploaderName: _profileUser.displayName,
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
        ),
      );
      return;
    }

    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            ImageViewerScreen(
          imageUrls: [ApiConfig.assetUrl(cover)],
          initialIndex: 0,
          currentUser: isOwnProfile ? _profileUser : null,
          uploaderName: _profileUser.displayName,
          privacyLabel: 'Public',
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  void _handleChangeCoverPhoto() {
    final cover = _profileUser.coverUrl?.trim() ?? '';
    final hasCover = cover.isNotEmpty;
    final canReposition = hasCover && !isAnimatedOrVideoCoverUrl(cover);
    final allowLiveWallpaper = canUseLiveWallpaperCover(_profileUser);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) {
        return CoverPhotoOptionsSheet(
          hasCover: hasCover,
          canUploadLiveWallpaper: allowLiveWallpaper,
          onViewCover: () {
            Navigator.of(sheetContext).pop();
            _handleViewCoverPhoto();
          },
          onRepositionCover: canReposition
              ? () {
                  Navigator.of(sheetContext).pop();
                  _repositionCurrentCoverPhoto();
                }
              : null,
          onTakePhoto: () {
            Navigator.of(sheetContext).pop();
            _pickCoverImage(ImageSource.camera);
          },
          onPickGallery: () {
            Navigator.of(sheetContext).pop();
            _pickCoverImage(ImageSource.gallery);
          },
          onPickLiveWallpaper: allowLiveWallpaper
              ? () {
                  Navigator.of(sheetContext).pop();
                  _pickCoverLiveWallpaper();
                }
              : null,
          onRemoveCover: () {
            Navigator.of(sheetContext).pop();
            _removeCoverPhoto();
          },
        );
      },
    );
  }

  Future<void> _repositionCurrentCoverPhoto() async {
    final cover = _profileUser.coverUrl?.trim();
    if (cover == null || cover.isEmpty) return;

    if (isAnimatedOrVideoCoverUrl(cover)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Repositioning is only available for static cover photos.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isUpdatingCover = true);
    try {
      final file = await DefaultCacheManager()
          .getSingleFile(ApiConfig.assetUrl(cover));
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _isUpdatingCover = false);

      final cropResult =
          await Navigator.of(context).push<CoverPhotoCropResult>(
        MaterialPageRoute(
          builder: (_) => CoverPhotoEditorScreen(
            imageBytes: bytes,
            userAvatarUrl: _profileUser.avatarUrl,
            userInitials: _profileUser.fullName?.isNotEmpty == true
                ? _profileUser.fullName![0]
                : (_profileUser.username?.isNotEmpty == true
                    ? _profileUser.username![0]
                    : 'K'),
          ),
        ),
      );

      if (cropResult == null || !mounted) return;

      await _uploadCoverDataUrl(cropResult.dataUrl);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingCover = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load cover photo for editing: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pickCoverImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source);
      if (picked == null || !mounted) return;

      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      if (isAnimatedImageBytes(bytes)) {
        if (!canUseAnimatedCover(_profileUser)) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Only authors and admins can set animated cover photos (GIF / WebP).'),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        if (bytes.lengthInBytes > maxAnimatedCoverSizeBytes) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Animated cover photo exceeds the 3.5MB limit. Please choose a smaller file.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        final mime = getAnimatedMimeType(bytes);
        await _uploadCoverDataUrl('data:$mime;base64,${base64Encode(bytes)}');
        return;
      }

      // Open interactive reposition & crop editor screen
      final cropResult =
          await Navigator.of(context).push<CoverPhotoCropResult>(
        MaterialPageRoute(
          builder: (_) => CoverPhotoEditorScreen(
            imageBytes: bytes,
            userAvatarUrl: _profileUser.avatarUrl,
            userInitials: _profileUser.fullName?.isNotEmpty == true
                ? _profileUser.fullName![0]
                : (_profileUser.username?.isNotEmpty == true
                    ? _profileUser.username![0]
                    : 'K'),
          ),
        ),
      );

      if (cropResult == null || !mounted) return;

      await _uploadCoverDataUrl(cropResult.dataUrl);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingCover = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error choosing cover photo: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pickCoverLiveWallpaper() async {
    if (!canUseLiveWallpaperCover(_profileUser)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Only authors and admins can upload live wallpaper cover photos.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final picker = ImagePicker();
      final picked = await picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(seconds: 20),
      );
      if (picked == null || !mounted) return;

      final sizeBytes = await picked.length();
      if (!mounted) return;
      if (sizeBytes > maxLiveWallpaperSizeBytes) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Live wallpaper exceeds the 25MB limit. Please choose a shorter or smaller video.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      setState(() => _isUpdatingCover = true);
      final result = await _authService.uploadLiveCoverVideo(picked.path);
      if (!mounted) return;

      if (result.ok && result.user != null) {
        setState(() {
          _profileUser = result.user!;
          _isUpdatingCover = false;
        });
        widget.onUserUpdated?.call(result.user!);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Live wallpaper cover updated!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() => _isUpdatingCover = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.error ?? 'Failed to upload live wallpaper.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingCover = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error choosing live wallpaper: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _uploadCoverDataUrl(String dataUrl) async {
    setState(() => _isUpdatingCover = true);
    final result =
        await _authService.updateCoverPhoto(coverImageDataUrl: dataUrl);
    if (!mounted) return;

    if (result.ok && result.user != null) {
      setState(() {
        _profileUser = result.user!;
        _isUpdatingCover = false;
      });
      widget.onUserUpdated?.call(result.user!);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cover photo updated successfully!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      setState(() => _isUpdatingCover = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.error ?? 'Failed to update cover photo.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _removeCoverPhoto() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Cover Photo'),
        content: const Text(
          'Are you sure you want to remove your cover photo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isUpdatingCover = true);
    try {
      final result = await _authService.updateCoverPhoto(remove: true);
      if (!mounted) return;
      if (result.ok && result.user != null) {
        setState(() {
          _profileUser = result.user!;
          _isUpdatingCover = false;
        });
        widget.onUserUpdated?.call(result.user!);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cover photo removed.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        setState(() => _isUpdatingCover = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.error ?? 'Failed to remove cover photo.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUpdatingCover = false);
    }
  }

  void _showMenu(BuildContext context) {
    final onLogout = widget.onLogout ?? () async {
      await AuthService().logout();
      if (context.mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);
      }
    };

    showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.52),
      isScrollControlled: true,
      builder: (sheetContext) => ProfileMenuSheet(
        user: _profileUser,
      ),
    ).then((action) {
      if (action == null || !context.mounted) return;

      switch (action) {
        case 'copy_link':
          _handleCopyProfileLink();
          break;
        case 'about':
          showProfileAboutSheet(
            context,
            user: _profileUser,
            showPrivateFields: true,
          );
          break;
        case 'edit_profile':
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => EditProfileScreen(
                user: _profileUser,
              ),
            ),
          ).then((updatedUser) {
            if (updatedUser is User && mounted) {
              setState(() {
                _profileUser = updatedUser;
              });
              widget.onUserUpdated?.call(updatedUser);
            }
          });
          break;
        case 'settings':
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => SettingsScreen(
                user: _profileUser,
                onLogout: onLogout,
              ),
            ),
          ).then((updatedUser) {
            if (updatedUser is User && mounted) {
              setState(() {
                _profileUser = updatedUser;
              });
              widget.onUserUpdated?.call(updatedUser);
            }
          });
          break;
        case 'manage_featured_photos':
          _manageFeaturedPhotos();
          break;
        case 'admin_dashboard':
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const AdminDashboardScreen(
                sessionCookie: null,
                authToken: null,
              ),
            ),
          );
          break;
      }
    });
  }

  void _manageFeaturedPhotos() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return ManageFeaturedPhotosSheet(
          user: _profileUser,
          onUpdated: (updatedUser) {
            if (!mounted) return;
            setState(() {
              _profileUser = updatedUser;
            });
            widget.onUserUpdated?.call(updatedUser);
          },
        );
      },
    );
  }

  Future<void> _toggleFollow() async {
    final username = _profileUser.username?.trim() ?? '';
    if (username.isEmpty || _isUpdatingFollow || isOwnProfile) {
      return;
    }

    setState(() {
      _isUpdatingFollow = true;
    });

    try {
      final shouldUndo = _profileUser.isFollowing || _profileUser.isRequested;
      final updatedUser = shouldUndo
          ? await _feedService.unfollowUser(username)
          : await _feedService.followUser(username);
      if (!mounted) return;
      if (updatedUser != null) {
        setState(() {
          _profileUser = updatedUser;
          _isUpdatingFollow = false;
        });
        // Proposing needs both to follow each other
        _loadCouple();
        return;
      }

      setState(() {
        _isUpdatingFollow = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isUpdatingFollow = false;
      });
    }
  }

  Future<void> _openMessage() async {
    final username = _profileUser.username?.trim() ?? '';
    if (username.isEmpty || isOwnProfile || _isOpeningMessage) {
      return;
    }

    setState(() {
      _isOpeningMessage = true;
    });

    final thread = await _feedService.startMessageThread(username);
    if (!mounted) return;

    setState(() {
      _isOpeningMessage = false;
    });

    if (thread == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open messages.')),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MessagesScreen(initialThread: thread),
      ),
    );
  }

  void _openUserList(bool isFollowersList) async {
    final currentUser = await AuthService().getSavedUser();
    if (currentUser == null) {
      return;
    }

    final isOwnProfile = this.isOwnProfile;
    final isLocked =
        _profileUser.isPrivate && !isOwnProfile && !_profileUser.isFollowing;

    if (!mounted) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserRelationsScreen(
          username: _profileUser.username ?? '',
          isOwnProfile: isOwnProfile,
          showListFollowers: _profileUser.profileShowFollowers,
          showListFollowing: _profileUser.profileShowFollowing,
          isLocked: isLocked,
          currentUser: currentUser,
          initialTabIndex: isFollowersList ? 0 : 1,
          onOpenUserProfile: widget.onOpenUserProfile,
        ),
      ),
    );
  }
  void _openSuggestedReel(Post reel) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReelsViewerScreen(
          initialReel: reel,
          initialReelId: reel.id,
          initialPlaylist: _reelsSuggestions,
          loadMoreFromFeed: false,
        ),
      ),
    );
  }

  Widget _buildEmptyReelsWithSuggestions(String message) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SliverList(
      delegate: SliverChildListDelegate([
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Column(
            children: [
              Icon(
                Icons.video_collection_outlined,
                size: 48,
                color:
                    isDark ? const Color(0xFF3E4042) : const Color(0xFFD1D5DB),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'SF Pro Rounded',
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? const Color(0xFF9CA3AF)
                      : const Color(0xFF6B7280),
                ),
              ),
              if (_reelsSuggestions.isNotEmpty) ...[
                const SizedBox(height: 40),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, color: Color(0xFFFF7A59), size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Suggested Reels',
                        style: TextStyle(fontFamily: 'SF Pro Rounded',
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? const Color(0xFFE4E6EB)
                              : const Color(0xFF111827),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _reelsSuggestions.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.62,
                  ),
                  itemBuilder: (context, index) {
                    final reel = _reelsSuggestions[index];
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ReelCoverTile(
                        key: ValueKey<String>('profile-suggested-reel-tile-${reel.id}'),
                        reel: reel,
                        onTap: () => _openSuggestedReel(reel),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ]),
    );
  }
  Future<void> _toggleFollowSuggestedUser(User targetUser) async {
    final targetUsername = targetUser.username ?? '';
    if (targetUsername.isEmpty || _loadingSuggestedUsernames.contains(targetUsername)) {
      return;
    }

    setState(() {
      _loadingSuggestedUsernames.add(targetUsername);
    });

    try {
      final User? updated;
      if (targetUser.isFollowing) {
        updated = await _feedService.unfollowUser(targetUsername);
      } else {
        updated = await _feedService.followUser(targetUsername);
      }

      if (mounted && updated != null) {
        setState(() {
          final index = _followSuggestions.indexWhere((u) => u.username == targetUsername);
          if (index >= 0) {
            _followSuggestions[index] = _followSuggestions[index].copyWith(
              isFollowing: updated!.isFollowing,
              isRequested: updated.isRequested,
            );
          }
        });
      }
    } catch (_) {
      // Ignored
    } finally {
      if (mounted) {
        setState(() {
          _loadingSuggestedUsernames.remove(targetUsername);
        });
      }
    }
  }

  Widget _buildEmptyStateWithSuggestions(String emptyMessage) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.post_add_rounded,
              size: 48,
              color: isDark ? const Color(0xFF3E4042) : const Color(0xFFD1D5DB),
            ),
            const SizedBox(height: 12),
            Text(
              emptyMessage,
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
                color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
              ),
            ),
            if (_followSuggestions.isNotEmpty) ...[
              const SizedBox(height: 40),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Icon(Icons.person_add_alt_1_rounded, color: Color(0xFFFF7A45), size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Suggested for you',
                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF111827),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 195,
                child: ListView.builder(
                  key: const PageStorageKey<String>('profile-follow-suggestions-rail'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  physics: const BouncingScrollPhysics(),
                  itemCount: _followSuggestions.length,
                  itemBuilder: (context, index) {
                    final suggestedUser = _followSuggestions[index];
                    return RepaintBoundary(
                      child: _buildSuggestionCard(suggestedUser),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionCard(User user) {
    final borderType = AvatarBorderType.parse(user.profileBorder);
    final username = user.username ?? '';
    final isPending = _loadingSuggestedUsernames.contains(username);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      onTap: () {
        if (user.username != null) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => UserProfileScreen(username: user.username!),
            ),
          );
        }
      },
      child: Container(
        width: 140,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF242526) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB), width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AvatarWithBorder(
              avatarUrl: user.avatarUrl ?? '',
              initials: user.initials,
              borderType: borderType,
              size: 50,
            ),
            const SizedBox(height: 8),
            Text(
              user.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF1F2937),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              user.handle ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                fontSize: 10.sp,
                color: isDark ? const Color(0xFFB0B3B8) : const Color(0xFF9CA3AF),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 28,
              width: double.infinity,
              child: isPending
                  ? Center(
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: isDark ? const Color(0xFFFF7A45) : Colors.black,
                        ),
                      ),
                    )
                  : user.isFollowing
                      ? OutlinedButton(
                          onPressed: () => _toggleFollowSuggestedUser(user),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151),
                            side: BorderSide(color: isDark ? const Color(0xFF2F3031) : const Color(0xFFD1D5DB)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text(
                            'Following',
                            style: TextStyle(fontFamily: 'SF Pro Rounded',fontSize: 11.sp, fontWeight: FontWeight.w700),
                          ),
                        )
                      : user.isRequested
                          ? OutlinedButton(
                              onPressed: () => _toggleFollowSuggestedUser(user),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: isDark ? const Color(0xFFB0B3B8) : const Color(0xFF6B7280),
                                side: BorderSide(color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                padding: EdgeInsets.zero,
                              ),
                              child: Text(
                                'Requested',
                                style: TextStyle(fontFamily: 'SF Pro Rounded',fontSize: 11.sp, fontWeight: FontWeight.w700),
                              ),
                            )
                          : ElevatedButton(
                              onPressed: () => _toggleFollowSuggestedUser(user),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFF7A45),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                padding: EdgeInsets.zero,
                              ),
                              child: Text(
                                'Follow',
                                style: TextStyle(fontFamily: 'SF Pro Rounded',fontSize: 11.sp, fontWeight: FontWeight.w700),
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
