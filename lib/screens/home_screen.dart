import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'dart:async';

import '../config/api_config.dart';
import '../models/post.dart';
import '../models/story.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/feed_service.dart';
import '../utils/motion_prefs.dart';
import '../utils/shimmer_clock.dart';
import '../widgets/comments_modal.dart';
import '../widgets/kats_top_bar.dart';
import '../widgets/loading_skeletons.dart';
import '../widgets/feed_momentum_scroll_physics.dart';
import '../widgets/media_post_snap_coordinator.dart';
import '../widgets/post_card.dart';
import '../widgets/remote_themed_icon.dart';
import '../widgets/share_post_sheet.dart';
import '../widgets/story_avatar.dart';
import '../widgets/user_avatar_with_frame.dart';
import 'create_story_screen.dart';
import 'image_viewer_screen.dart';
import 'notifications_screen.dart';
import 'post_detail_screen.dart';
import 'repost_post_screen.dart';
import 'story_viewer_screen.dart';
import 'user_profile_screen.dart';
import 'vertical_gallery_screen.dart';
import 'settings_screen.dart';
import 'bookmarks_screen.dart';
import 'game_room_screen.dart';
import 'wallet_screen.dart';
import 'youtube_search_screen.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';
import '../services/promotions_service.dart';
import '../models/voice_room.dart';
import 'voice_room/voice_room_pin_screen.dart';


class HomeScreen extends StatefulWidget {
  const HomeScreen({
    required this.user,
    required this.refreshToken,
    required this.onLogout,
    this.isTabActive = true,
    this.onOpenCurrentUserProfile,
    this.onOpenUserProfile,
    super.key,
  });

  final User user;
  final int refreshToken;
  final Future<void> Function() onLogout;
  final bool isTabActive;
  final VoidCallback? onOpenCurrentUserProfile;
  final ValueChanged<String>? onOpenUserProfile;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with AutomaticKeepAliveClientMixin {
  static const double _homeHeaderHeight = 42;
  double get _storiesRowHeight => 54.w + 4.h + 18.sp + 12.h + 6.h;
  static const Duration _homeHeaderAnimationDuration =
      Duration(milliseconds: 180);

  final FeedService _feedService = FeedService();
  late User _currentUser;

  List<Post> _posts = [];
  List<Post> _promotions = [];
  List<Post> _pendingNewPosts = [];
  List<List<Story>> _storyGroups = [];
  List<Story> _ownStories = [];
  int _unreadNotifications = 0;
  bool _isInitialLoading = true;
  bool _hasLoadedInitialContent = false;
  bool _hasLoadedNetworkFeed = false;
  bool _isRefreshing = false;
  int _nextOffset = 0;
  bool _hasMore = true;
  bool _isLoadingMore = false;
  final ScrollController _scrollController = ScrollController();
  late final MediaPostSnapCoordinator _mediaSnapCoordinator;
  StreamSubscription<String>? _postDeletedSubscription;
  StreamSubscription<String>? _postHiddenSubscription;
  StreamSubscription<Post>? _postCreatedSubscription;
  StreamSubscription<Post>? _postUpdatedSubscription;
  StreamSubscription<CommentCountChange>? _commentCountSubscription;
  StreamSubscription<ProfileStatsChange>? _profileStatsSubscription;
  StreamSubscription<void>? _postcardThemesResetSubscription;
  StreamSubscription<void>? _storyCreatedSubscription;
  StreamSubscription<String>? _storyViewedSubscription;

  bool _isHomeMenuOpen = false;
  final ValueNotifier<bool> _isHeaderVisibleNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _bannerOnScreenNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _ambientMotionNotifier = ValueNotifier<bool>(true);
  double _lastBannerHeight = 0;
  final ValueNotifier<bool> _isMediaClampingNotifier = ValueNotifier<bool>(false);
  final Set<String> _prefetchedPostImages = <String>{};
  int _feedLoadGeneration = 0;
  double _lastTotalHeaderHeight = _homeHeaderHeight;

  List<User> _suggestions = const [];
  final Set<String> _followingUsernames = <String>{};
  final Set<String> _followingInFlight = <String>{};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _currentUser = widget.user;
    final initialFrame = widget.user.avatarFrame?.trim();
    equippedAdminFrameNotifier.value =
        (initialFrame != null && initialFrame.isNotEmpty && initialFrame != 'none')
            ? initialFrame
            : 'none';
    _scrollController.addListener(_handleScroll);
    _mediaSnapCoordinator = MediaPostSnapCoordinator(
      controller: _scrollController,
      topInsetBuilder: () => _lastTotalHeaderHeight,
      hardClampEnabled: true,
      onClampStateChanged: _handleClampStateChanged,
    );
    _bindFeedEvents();
    // Restore cache first so posts appear instantly, then refresh from network.
    _restoreCachedHomePostsThenLoad();
    _loadSuggestions();
    _loadPromotions();
  }

  Future<void> _loadPromotions() async {
    try {
      final promos = await PromotionsService().getActivePromotionPosts();
      if (mounted) {
        setState(() {
          _promotions = promos;
        });
      }
    } catch (_) {
      // Non-critical: keep existing promotions on network error
    }
  }

  /// Shows cached posts immediately, then kicks off the network refresh in
  /// background so the user never stares at a skeleton loader on repeat visits.
  Future<void> _restoreCachedHomePostsThenLoad() async {
    await _restoreCachedHomePosts();
    if (!mounted) return;
    _loadHomeFeed();
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.user != oldWidget.user) {
      _currentUser = widget.user;
      final newFrame = widget.user.avatarFrame?.trim();
      equippedAdminFrameNotifier.value =
          (newFrame != null && newFrame.isNotEmpty && newFrame != 'none')
              ? newFrame
              : 'none';
    }
    final userChanged = oldWidget.user.id != widget.user.id;
    final tokenChanged = oldWidget.refreshToken != widget.refreshToken;

    if (userChanged || tokenChanged) {
      if (userChanged) {
        _resetForUserSwitch();
      } else {
        _loadHomeFeed();
      }
    }
  }

  void _resetForUserSwitch() {
    final frame = widget.user.avatarFrame?.trim();
    equippedAdminFrameNotifier.value =
        (frame != null && frame.isNotEmpty && frame != 'none')
            ? frame
            : 'none';
    _prefetchedPostImages.clear();
    _mediaSnapCoordinator.clearKeys();
    _posts = [];
    _promotions = [];
    _pendingNewPosts = [];
    _storyGroups = [];
    _ownStories = [];
    _suggestions = [];
    _followingUsernames.clear();
    _isInitialLoading = true;
    _hasLoadedInitialContent = false;
    _hasLoadedNetworkFeed = false;
    _nextOffset = 0;
    _hasMore = true;
    _isLoadingMore = false;

    _loadHomeFeed();
    _loadSuggestions();
    _loadPromotions();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _mediaSnapCoordinator.dispose();
    _isHeaderVisibleNotifier.dispose();
    _bannerOnScreenNotifier.dispose();
    _ambientMotionNotifier.dispose();
    _isMediaClampingNotifier.dispose();
    _postDeletedSubscription?.cancel();
    _postHiddenSubscription?.cancel();
    _postCreatedSubscription?.cancel();
    _postUpdatedSubscription?.cancel();
    _commentCountSubscription?.cancel();
    _profileStatsSubscription?.cancel();
    _postcardThemesResetSubscription?.cancel();
    _storyCreatedSubscription?.cancel();
    _storyViewedSubscription?.cancel();
    FeedService.unreadNotificationsNotifier
        .removeListener(_handleUnreadNotificationsChanged);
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
    _storyCreatedSubscription = FeedService.storyCreatedStream
        .listen((_) => _loadHomeFeed());
    _storyViewedSubscription = FeedService.storyViewedStream
        .listen(_markStoryViewed);
    FeedService.unreadNotificationsNotifier
        .addListener(_handleUnreadNotificationsChanged);
  }

  void _handleUnreadNotificationsChanged() {
    if (!mounted) {
      return;
    }

    // KatsTopBar listens to FeedService.unreadNotificationsNotifier directly;
    // avoid rebuilding the entire HomeScreen on badge count updates.
    _unreadNotifications = FeedService.unreadNotificationsNotifier.value;
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
    });
    _isHeaderVisibleNotifier.value = true;
    _prefetchedPostImages.clear();
    HapticFeedback.mediumImpact();

    final stopwatch = Stopwatch()..start();
    try {
      await Future.wait<void>([
        _loadHomeFeed(),
        _loadSuggestions(),
        _loadPromotions(),
        _refreshCurrentUser(),
      ]);
      _pendingNewPosts = [];
      final elapsed = stopwatch.elapsedMilliseconds;
      if (elapsed < 500) {
        await Future.delayed(Duration(milliseconds: 500 - elapsed));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
        HapticFeedback.lightImpact();
      }
    }
  }

  Future<void> _refreshCurrentUser() async {
    try {
      final fresh = await AuthService().getCurrentUser();
      if (fresh != null && mounted) {
        setState(() {
          _currentUser = fresh;
        });
        final frame = fresh.avatarFrame?.trim();
        equippedAdminFrameNotifier.value =
            (frame != null && frame.isNotEmpty && frame != 'none')
                ? frame
                : 'none';
      }
    } catch (_) {}
  }

  Future<void> _loadSuggestions() async {
    try {
      final suggestions = await _feedService.loadFollowSuggestions();
      if (!mounted) return;
      setState(() {
        _suggestions = suggestions;
      });
    } catch (_) {
      // Silently ignore — suggestions are non-critical.
    }
  }

  Future<void> _toggleFollow(String username) async {
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.isEmpty || _followingInFlight.contains(cleanUsername)) {
      return;
    }

    final wasFollowing = _followingUsernames.contains(cleanUsername);
    setState(() {
      _followingInFlight.add(cleanUsername);
      if (wasFollowing) {
        _followingUsernames.remove(cleanUsername);
      } else {
        _followingUsernames.add(cleanUsername);
      }
    });

    try {
      if (wasFollowing) {
        await _feedService.unfollowUser(cleanUsername);
      } else {
        final updated = await _feedService.followUser(cleanUsername);
        if (mounted && updated != null && updated.isRequested) {
          setState(() => _followingUsernames.remove(cleanUsername));
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Follow request sent.')),
          );
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (wasFollowing) {
          _followingUsernames.add(cleanUsername);
        } else {
          _followingUsernames.remove(cleanUsername);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to update follow status.')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _followingInFlight.remove(cleanUsername);
        });
      }
    }
  }

  void _openSuggestionProfile(String username) {
    final cleanUsername = username.trim();
    if (cleanUsername.isEmpty) return;

    if (_isCurrentUser(cleanUsername)) {
      widget.onOpenCurrentUserProfile?.call();
      return;
    }

    final onOpenUserProfile = widget.onOpenUserProfile;
    if (onOpenUserProfile != null) {
      onOpenUserProfile(cleanUsername);
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: cleanUsername),
      ),
    );
  }

  Future<void> _restoreCachedHomePosts() async {
    final cachedPosts = await _feedService.loadCachedHomePosts();
    final cachedStories = await _feedService.loadCachedStories();

    if (!mounted) return;
    if (cachedPosts.isEmpty && cachedStories.isEmpty) {
      return;
    }

    setState(() {
      if (cachedPosts.isNotEmpty) {
        _posts = cachedPosts;
        _isInitialLoading = false;
        _hasLoadedInitialContent = true;
      }
      if (cachedStories.isNotEmpty) {
        _storyGroups = _buildStoryGroups(cachedStories);
        _ownStories = _getOwnStories(cachedStories);
        _hasLoadedNetworkFeed = true;
      }
    });
  }

  void _removePostById(String postId) {
    if (!mounted) {
      return;
    }

    setState(() {
      _posts = _posts.where((item) => item.id != postId).toList();
    });
  }

  void _handleCreatedPost(Post createdPost) {
    if (!mounted) {
      return;
    }

    final shouldInclude = createdPost.ownedByMe ||
        createdPost.isFollowingAuthor ||
        createdPost.authorIsAuthor ||
        createdPost.authorIsAdmin;
    if (!shouldInclude) {
      return;
    }

    final alreadyInFeed = _posts.any((item) => item.id == createdPost.id);
    final alreadyPending =
        _pendingNewPosts.any((item) => item.id == createdPost.id);
    if (alreadyInFeed || alreadyPending) return;

    final atTop =
        !_scrollController.hasClients || _scrollController.position.pixels < 80;
    if (atTop || createdPost.ownedByMe) {
      setState(() {
        _posts = [createdPost, ..._posts];
      });
      if (createdPost.ownedByMe &&
          _scrollController.hasClients &&
          _scrollController.position.pixels > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0.0,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
      return;
    }

    setState(() {
      _pendingNewPosts = [createdPost, ..._pendingNewPosts];
    });
  }

  void _showPendingNewPosts() {
    if (_pendingNewPosts.isEmpty) return;
    final pending = _pendingNewPosts;
    setState(() {
      final seen = _posts.map((post) => post.id).toSet();
      final merged = <Post>[
        ...pending.where((post) => seen.add(post.id)),
        ..._posts,
      ];
      _posts = merged;
      _pendingNewPosts = [];
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _applyCommentCountChange(CommentCountChange event) {
    if (!mounted) {
      return;
    }

    final index = _posts.indexWhere((item) => item.id == event.postId);
    if (index < 0 || _posts[index].commentCount == event.commentCount) return;
    final next = List<Post>.from(_posts);
    next[index] = next[index].copyWith(commentCount: event.commentCount);
    setState(() {
      _posts = next;
    });
  }

  void _applyProfileStatsChange(ProfileStatsChange event) {
    final nextTheme = event.user?.postcardTheme ?? '';
    final username = event.username.trim().toLowerCase();
    if (!mounted || username.isEmpty) {
      return;
    }

    if (event.user != null && _isCurrentUser(username)) {
      setState(() {
        _currentUser = event.user!;
      });
      final newFrame = event.user!.avatarFrame?.trim();
      equippedAdminFrameNotifier.value =
          (newFrame != null && newFrame.isNotEmpty && newFrame != 'none')
              ? newFrame
              : 'none';
    }

    List<Post>? nextPosts;
    for (var i = 0; i < _posts.length; i++) {
      final item = _posts[i];
      if (item.authorUsername.trim().toLowerCase() != username ||
          (item.authorPostcardTheme ?? '') == nextTheme) {
        continue;
      }
      nextPosts ??= List<Post>.from(_posts);
      nextPosts[i] = item.copyWith(authorPostcardTheme: nextTheme);
    }

    if (nextPosts == null) return;
    setState(() {
      _posts = nextPosts!;
    });
  }

  Future<void> _loadHomeFeed() async {
    if (!mounted) return;
    final generation = ++_feedLoadGeneration;
    final shouldShowSkeleton = !_hasLoadedInitialContent && _posts.isEmpty;
    setState(() {
      _isInitialLoading = shouldShowSkeleton;
      _isLoadingMore = false;
      _nextOffset = 0;
      _hasMore = true;
    });

    try {
      final data = await _feedService.loadHomeFeed();
      if (!mounted || generation != _feedLoadGeneration) return;

      final uniquePosts = <Post>[];
      final seenIds = <String>{};
      for (final p in data.posts) {
        if (seenIds.add(p.id)) {
          uniquePosts.add(p);
        }
      }

      setState(() {
        _posts = uniquePosts;
        _storyGroups = _buildStoryGroups(data.stories);
        _ownStories = _getOwnStories(data.stories);
        _unreadNotifications = data.unreadNotifications;
        _isInitialLoading = false;
        _hasLoadedInitialContent = true;
        _nextOffset = data.postsOffset + data.posts.length;
        _hasMore = data.postsHasMore;
        _hasLoadedNetworkFeed = true;
      });
    } catch (_) {
      if (!mounted || generation != _feedLoadGeneration) return;
      setState(() {
        _isInitialLoading = false;
      });
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (_isLoadingMore || _isInitialLoading || !_hasMore) return;
    if (position.extentAfter < 1200) {
      _loadMoreHomePosts();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final remoteTheme = context.watch<ThemeProvider>().remoteTheme;
    final headerBgColor = remoteTheme.headerBackground(isDark);
    final headerBgImageUrl = remoteTheme.headerBackgroundImage(isDark);
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final totalHeaderHeight = statusBarHeight + _homeHeaderHeight.h;
    final storiesRowHeight = 54.w + 4.h + 18.sp + 12.h + 6.h;
    final bannerHeight = totalHeaderHeight + storiesRowHeight;
    final surfaceColor = Theme.of(context).colorScheme.surface;
    _lastTotalHeaderHeight = totalHeaderHeight;
    _lastBannerHeight = bannerHeight;
    final posts = _homePosts(_posts);

    return ColoredBox(
      color: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFF7F8FA),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            edgeOffset: totalHeaderHeight,
            displacement: 24.h,
            color: Theme.of(context).colorScheme.primary,
            backgroundColor: isDark ? const Color(0xFF222224) : Colors.white,
            strokeWidth: 2.8,
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) =>
                  _handleHomeScrollNotification(notification, posts),
              child: CustomScrollView(
                controller: _scrollController,
                key: const PageStorageKey<String>('home-post-list'),
                cacheExtent: 250,
                physics: const FeedMomentumScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(
                    child: headerBgImageUrl != null
                        ? RepaintBoundary(
                            child: SizedBox(
                              height: bannerHeight,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ColoredBox(color: headerBgColor),
                                  CachedNetworkImage(
                                    imageUrl: headerBgImageUrl,
                                    fit: BoxFit.cover,
                                    alignment: Alignment.topCenter,
                                    placeholder: (_, __) => const SizedBox.shrink(),
                                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                                  // Smooth bottom fade into feed surface so there is no hard cut
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    height: storiesRowHeight * 0.55,
                                    child: IgnorePointer(
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              surfaceColor.withValues(alpha: 0.0),
                                              surfaceColor.withValues(alpha: 0.72),
                                              surfaceColor,
                                            ],
                                            stops: const [0.0, 0.72, 1.0],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: totalHeaderHeight,
                                    left: 0,
                                    right: 0,
                                    child: (!_hasLoadedNetworkFeed && _storyGroups.isEmpty)
                                        ? const StorySkeletonRow()
                                        : _buildStoriesRow(),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : SizedBox(height: totalHeaderHeight),
                  ),
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildHomeItem(context, index, posts),
                      childCount: _homeItemCount(posts),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Permanent status bar safe space shield: sits under the sliding header so
          // scrolling feed text never collides with status bar icons when header hides.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: statusBarHeight,
            child: Material(
              color: headerBgColor,
              elevation: 0,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: totalHeaderHeight,
            child: ValueListenableBuilder<bool>(
              valueListenable: _isHeaderVisibleNotifier,
              builder: (context, isHeaderVisible, child) {
                final showHeader = _isRefreshing || isHeaderVisible;
                return IgnorePointer(
                  ignoring: !showHeader,
                  child: AnimatedSlide(
                    offset: showHeader ? Offset.zero : const Offset(0, -1),
                    duration: _homeHeaderAnimationDuration,
                    curve: Curves.easeOutCubic,
                    child: child,
                  ),
                );
              },
              child: RepaintBoundary(
                child: SizedBox(
                  height: totalHeaderHeight,
                  child: headerBgImageUrl != null
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(color: headerBgColor),
                            ClipRect(
                              child: OverflowBox(
                                minHeight: bannerHeight,
                                maxHeight: bannerHeight,
                                alignment: Alignment.topCenter,
                                child: CachedNetworkImage(
                                  imageUrl: headerBgImageUrl,
                                  width: double.infinity,
                                  height: bannerHeight,
                                  fit: BoxFit.cover,
                                  alignment: Alignment.topCenter,
                                  placeholder: (_, __) => const SizedBox.shrink(),
                                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                                ),
                              ),
                            ),
                            Positioned(
                              top: statusBarHeight,
                              left: 0,
                              right: 0,
                              height: _homeHeaderHeight.h,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black.withValues(alpha: 0.12),
                                        Colors.black.withValues(alpha: 0.28),
                                        // Ends clear so no line shows above the stories
                                        Colors.black.withValues(alpha: 0.0),
                                      ],
                                      stops: const [0.0, 0.6, 1.0],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Material(
                              type: MaterialType.transparency,
                              child: Padding(
                                padding: EdgeInsets.only(top: statusBarHeight),
                                child: SizedBox(
                                  height: _homeHeaderHeight.h,
                                  child: KatsTopBar(
                                    unreadNotifications: _unreadNotifications,
                                    isMenuOpen: _isHomeMenuOpen,
                                    onHomeTap: _showHomeMenu,
                                    onNotificationsTap: _openNotifications,
                                    showAmbientEffect: false,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : Material(
                          color: headerBgColor,
                          child: Padding(
                            padding: EdgeInsets.only(top: statusBarHeight),
                            child: SizedBox(
                              height: _homeHeaderHeight.h,
                              child: KatsTopBar(
                                unreadNotifications: _unreadNotifications,
                                isMenuOpen: _isHomeMenuOpen,
                                onHomeTap: _showHomeMenu,
                                onNotificationsTap: _openNotifications,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
          if (headerBgImageUrl != null &&
              remoteTheme.ambientEffect != 'none' &&
              !shouldReduceMotion(context))
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: bannerHeight,
              child: IgnorePointer(
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: _scrollController,
                    builder: (context, child) {
                      final offset = _scrollController.hasClients
                          ? _scrollController.offset.clamp(0.0, bannerHeight)
                          : 0.0;
                      // Keep it mounted off screen so scrolling back to the
                      // stories does not rebuild and restart the effect.
                      return Offstage(
                        offstage: offset >= bannerHeight,
                        child: Transform.translate(
                          offset: Offset(0, -offset),
                          child: child,
                        ),
                      );
                    },
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _ambientMotionNotifier,
                      builder: (context, moving, child) =>
                          TickerMode(enabled: moving, child: child!),
                      child: HeaderAmbientEffectOverlay(
                        effect: remoteTheme.ambientEffect,
                        accentColor: remoteTheme.accentColor,
                        particleCount: 26,
                        forceLightParticles: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_pendingNewPosts.isNotEmpty)
            Positioned(
              top: totalHeaderHeight + 8.h,
              left: 0,
              right: 0,
              child: Center(
                child: _NewPostsBadge(
                  count: _pendingNewPosts.length,
                  onTap: _showPendingNewPosts,
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 24.h,
            child: Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: _isMediaClampingNotifier,
                builder: (context, isClamping, _) =>
                    MediaLoadingChip(visible: isClamping),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _handleHomeScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }

    final metrics = notification.metrics;
    final extentAfter = metrics.maxScrollExtent - metrics.pixels;
    if (!_isLoadingMore && !_isInitialLoading && _hasMore && extentAfter < 1200) {
      _loadMoreHomePosts();
    }

    if (_isRefreshing) {
      _setHeaderVisible(true);
      return false;
    }

    if (metrics.pixels <= 4) {
      _setHeaderVisible(true);
      return false;
    }

    final hasReachedFirstPost =
        metrics.pixels >= _storiesRowHeight;

    if (notification is ScrollUpdateNotification) {
      final scrollDelta = notification.scrollDelta ?? 0;
      if (scrollDelta > 3.0 && hasReachedFirstPost) {
        _setHeaderVisible(false);
      } else if (scrollDelta < -3.0) {
        _setHeaderVisible(true);
      }
    }

    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.reverse &&
          hasReachedFirstPost) {
        _setHeaderVisible(false);
      } else if (notification.direction == ScrollDirection.forward) {
        _setHeaderVisible(true);
      }
    }

    return false;
  }

  void _setHeaderVisible(bool visible) {
    if (_isHeaderVisibleNotifier.value == visible || !mounted) {
      return;
    }
    _isHeaderVisibleNotifier.value = visible;
  }

  void _handleClampStateChanged(bool isClamping) {
    if (!mounted || _isMediaClampingNotifier.value == isClamping) return;
    _isMediaClampingNotifier.value = isClamping;
  }

  static const int _kSuggestionsInlineAfter = 5;

  bool _hasInlineSuggestions(List<Post> posts) {
    return !_isInitialLoading &&
        _suggestions.isNotEmpty &&
        posts.length > _kSuggestionsInlineAfter;
  }

  bool _hasEmptyStateSuggestions(List<Post> posts) {
    return !_isInitialLoading && _suggestions.isNotEmpty && posts.isEmpty;
  }

  bool _shouldShowCaughtUpFooter(List<Post> posts) {
    return !_isInitialLoading && !_isLoadingMore && !_hasMore && posts.isNotEmpty;
  }

  int _homeItemCount(List<Post> posts) {
    const fixedHeaderCount = 2;
    final contentCount = _isInitialLoading || posts.isEmpty ? 1 : posts.length;
    final inlineSuggestions = _hasInlineSuggestions(posts) ? 1 : 0;
    final caughtUpFooter = _shouldShowCaughtUpFooter(posts) ? 1 : 0;
    return fixedHeaderCount +
        contentCount +
        inlineSuggestions +
        caughtUpFooter +
        (_isLoadingMore ? 3 : 0) +
        1;
  }

  void _prefetchUpcomingPostImages(
      BuildContext context, List<Post> posts, int currentIndex) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final end = (currentIndex + 3).clamp(0, posts.length - 1).toInt();
      for (var i = currentIndex + 1; i <= end; i++) {
        final post = posts[i];
        if (!_prefetchedPostImages.add(post.id)) continue;
        if (post.imageUrls.isNotEmpty) {
          final resolved = ApiConfig.assetUrl(post.imageUrls.first);
          if (resolved.isNotEmpty) {
            final provider = ResizeImage.resizeIfNeeded(
              600,
              null,
              CachedNetworkImageProvider(resolved, maxWidth: 600),
            );
            precacheImage(provider, context).catchError((_) {});
          }
        }
        if (post.videoPosterUrl.trim().isNotEmpty) {
          final resolved = ApiConfig.assetUrl(post.videoPosterUrl);
          if (resolved.isNotEmpty) {
            final provider = ResizeImage.resizeIfNeeded(
              800,
              null,
              CachedNetworkImageProvider(resolved, maxWidth: 800),
            );
            precacheImage(provider, context).catchError((_) {});
          }
        }
      }
    });
  }

  Widget _buildStoriesRow() {
    // The row stays mounted while the user is far down the feed, so mute its
    // animated avatars whenever it is off screen.
    return ValueListenableBuilder<bool>(
      valueListenable: _bannerOnScreenNotifier,
      builder: (context, onScreen, child) =>
          TickerMode(enabled: onScreen, child: child!),
      child: _StoriesRow(
        key: const PageStorageKey<String>('home_stories_row_stable'),
        user: _currentUser,
        ownStories: _ownStories,
        storyGroups: _storyGroups,
        onStoryTap: _openStoryViewer,
        onCreateStory: _openCreateStory,
      ),
    );
  }

  Widget _buildHomeItem(BuildContext context, int index, List<Post> posts) {
    if (index == 0) {
      if (context.read<ThemeProvider>().remoteTheme.headerBgImageUrl != null) {
        return const SizedBox.shrink();
      }
      final surfaceColor = Theme.of(context).colorScheme.surface;
      if (!_hasLoadedNetworkFeed && _storyGroups.isEmpty) {
        return RepaintBoundary(
          child: ColoredBox(
            color: surfaceColor,
            child: const StorySkeletonRow(),
          ),
        );
      }

      return RepaintBoundary(
        child: ColoredBox(
          color: surfaceColor,
          child: _buildStoriesRow(),
        ),
      );
    }

    if (index == 1) {
      if (_hasEmptyStateSuggestions(posts)) {
        return _buildSuggestionsRail();
      }
      return const SizedBox.shrink();
    }

    final hasInlineRail = _hasInlineSuggestions(posts);
    final inlineRailIndex = 2 + _kSuggestionsInlineAfter;

    if (index == _homeItemCount(posts) - 1) {
      return SizedBox(height: 18.h);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_shouldShowCaughtUpFooter(posts) &&
        index == _homeItemCount(posts) - 2 &&
        !_isLoadingMore) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 24.h),
        child: Column(
          children: [
            Container(
              width: 48.w,
              height: 48.w,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF14301B) : const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(24.r),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF2E7D32).withValues(alpha: 0.4)
                      : const Color(0xFFC8E6C9),
                  width: 1,
                ),
              ),
              child: Icon(
                Icons.check_circle_outline,
                size: 28.r,
                color: isDark ? const Color(0xFF66BB6A) : const Color(0xFF4CAF50),
              ),
            ),
            SizedBox(height: 12.h),
            Text(
              'You\'re all caught up!',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF1C1E21),
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'Add more friends to see more posts.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 13.sp,
                color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF65676B),
              ),
            ),
            SizedBox(height: 12.h),
            FilledButton(
              onPressed: _loadSuggestions,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF7A45),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999.r),
                ),
                padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
              ),
              child: Text(
                'Find friends',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_isLoadingMore && index >= _homeItemCount(posts) - 4) {
      return PostSkeletonCard(variant: index % 4);
    }

    if (hasInlineRail && index == inlineRailIndex) {
      return _buildSuggestionsRail();
    }

    var contentIndex = index - 2;
    if (hasInlineRail && index > inlineRailIndex) {
      contentIndex -= 1;
    }
    if (_isInitialLoading) {
      return Column(
        children: [
          PostSkeletonCard(variant: 0),
          PostSkeletonCard(variant: 1),
        ],
      );
    }

    if (posts.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 40.h),
        child: Column(
          children: [
            Container(
              width: 64.w,
              height: 64.w,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF332014) : const Color(0xFFFFF1E3),
                borderRadius: BorderRadius.circular(32.r),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFFFF7A45).withValues(alpha: 0.3)
                      : const Color(0xFFFFD8B2),
                  width: 1,
                ),
              ),
              child: const Icon(
                Icons.dynamic_feed_outlined,
                size: 30,
                color: Color(0xFFFF7A45),
              ),
            ),
            SizedBox(height: 14.h),
            Text(
              'Nothing here yet',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 17.sp,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: isDark ? Colors.white : const Color(0xFF1C1E21),
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              'Follow people from the Feed tab and their posts will land here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 13.5.sp,
                color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF65676B),
              ),
            ),
            SizedBox(height: 14.h),
            FilledButton.icon(
              onPressed: _refresh,
              icon: Icon(Icons.refresh, size: 18.r),
              label: Text(
                'Refresh',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF7A45),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999.r),
                ),
                padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 10.h),
              ),
            ),
          ],
        ),
      );
    }

    _prefetchUpcomingPostImages(context, posts, contentIndex);
    return _buildSnappablePostCard(posts[contentIndex]);
  }

  void _syncBannerMotion(ScrollNotification notification) {
    // UserScrollNotification(idle) arrives after ScrollEnd and must not undo it.
    if (notification is UserScrollNotification ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return;
    }
    final onScreen = notification.metrics.pixels < _lastBannerHeight;
    final moving = notification is ScrollEndNotification && onScreen;
    void apply() {
      if (!mounted) return;
      _bannerOnScreenNotifier.value = onScreen;
      _ambientMotionNotifier.value = moving;
    }

    // A scroll can end during layout, when listeners must not rebuild.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  bool _handleHomeScrollNotification(
    ScrollNotification notification,
    List<Post> posts,
  ) {
    if (notification is ScrollStartNotification) {
      SharedShimmerClock.pauseForScroll();
    } else if (notification is ScrollEndNotification) {
      SharedShimmerClock.resumeAfterScroll();
    }
    _syncBannerMotion(notification);
    _mediaSnapCoordinator.handleNotification(
      notification,
      posts: posts,
      enabled: posts.isNotEmpty,
      isMediaPost: hasSnappableMedia,
    );

    return _handleHomeScroll(notification);
  }

  Widget _buildSnappablePostCard(Post post) {
    return RepaintBoundary(
      child: KeyedSubtree(
        key: _mediaSnapCoordinator.keyForPost(post),
        child: _postCard(post),
      ),
    );
  }

  Future<void> _loadMoreHomePosts() async {
    if (_isLoadingMore || !_hasMore) return;
    final generation = _feedLoadGeneration;

    setState(() {
      _isLoadingMore = true;
    });

    try {
      var currentOffset = _nextOffset;
      var hasMore = _hasMore;
      final allNew = <Post>[];
      var attempts = 0;
      // Keep fetching until we get filtered content or server exhausted (avoid skeleton loop for friend-filtered feed)
      while (attempts < 5) {
        final page = await _feedService.loadHomePosts(
          offset: currentOffset,
          limit: 10,
        );
        if (!mounted || generation != _feedLoadGeneration) return;
        if (page.posts.isEmpty) {
          hasMore = false;
          break;
        }

        final existingIds = _posts.map((p) => p.id).toSet()..addAll(allNew.map((p) => p.id));
        final newUniquePosts = page.posts.where((p) => !existingIds.contains(p.id)).toList();
        // Apply friend filter like _homePosts does to check if this page actually yields visible posts
        final visible = newUniquePosts.where((post) => post.ownedByMe || post.isFollowingAuthor || post.authorIsAuthor || post.authorIsAdmin).toList();
        allNew.addAll(newUniquePosts);
        final advancedOffset = currentOffset + page.posts.length;
        currentOffset = (page.offset > currentOffset)
            ? (page.offset + page.posts.length)
            : advancedOffset;
        hasMore = page.hasMore && page.posts.length >= 10;
        if (visible.isNotEmpty || !hasMore) break;
        attempts++;
        if (!hasMore) break;
      }
      if (!mounted || generation != _feedLoadGeneration) return;
      setState(() {
        _posts = [..._posts, ...allNew];
        _nextOffset = currentOffset;
        _hasMore = hasMore;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _feedLoadGeneration) return;
      setState(() {
        _isLoadingMore = false;
      });
    }
  }

  void _markStoryViewed(String storyId) {
    if (!mounted || storyId.isEmpty) return;
    var changed = false;
    final updatedGroups = _storyGroups.map((group) {
      var groupChanged = false;
      final updated = group.map((story) {
        if (story.id == storyId && !story.hasViewed) {
          groupChanged = true;
          changed = true;
          return story.copyWith(hasViewed: true);
        }
        return story;
      }).toList();
      return groupChanged ? updated : group;
    }).toList();

    if (!changed) return;

    // Move fully-seen groups to the end while preserving relative recency
    final unseen = <List<Story>>[];
    final seen = <List<Story>>[];
    for (final g in updatedGroups) {
      if (g.every((s) => s.hasViewed)) {
        seen.add(g);
      } else {
        unseen.add(g);
      }
    }

    setState(() {
      _storyGroups = [...unseen, ...seen];
    });
  }

  List<List<Story>> _buildStoryGroups(List<Story> stories) {
    final groups = <String, List<Story>>{};

    for (final story in stories) {
      if (story.ownedByMe) {
        continue;
      }

      final key = story.authorUsername.trim().toLowerCase().isNotEmpty
          ? story.authorUsername.trim().toLowerCase()
          : story.authorFullName.trim().toLowerCase();
      if (key.isEmpty) {
        continue;
      }

      groups.putIfAbsent(key, () => []).add(story);
    }

    // Backend returns newest-first (DESC) so user group insertion order is already
    // newest-activity-first, but within each user's group we reverse to play
    // oldest -> newest chronologically.
    final unseen = <List<Story>>[];
    final seen = <List<Story>>[];
    for (final group in groups.values) {
      final chronological = group.reversed.toList();
      if (chronological.every((s) => s.hasViewed)) {
        seen.add(chronological);
      } else {
        unseen.add(chronological);
      }
    }

    return [...unseen, ...seen];
  }

  List<Story> _getOwnStories(List<Story> stories) {
    // Play own stories chronologically (oldest -> newest)
    return stories.where((s) => s.ownedByMe).toList().reversed.toList();
  }

  List<Post> _homePosts(List<Post> posts) {
    final filtered = posts
        .where(
          (post) =>
              post.ownedByMe ||
              post.isFollowingAuthor ||
              post.authorIsAuthor ||
              post.authorIsAdmin,
        )
        .toList();

    if (filtered.isEmpty || _promotions.isEmpty) {
      return filtered;
    }

    final result = <Post>[];
    int promoIndex = 0;

    for (int i = 0; i < filtered.length; i++) {
      result.add(filtered[i]);
      // Inject each unique promotion once every 15 posts to avoid duplicate GlobalKeys
      if ((i + 1) % 15 == 0 && promoIndex < _promotions.length) {
        result.add(_promotions[promoIndex]);
        promoIndex++;
      }
    }
    return result;
  }

  Widget _postCard(Post post) {
    return PostCard(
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
      isHomeFeed: true,
      autoplayVideos: widget.isTabActive,
      onOpenVoiceRoom: _openVoiceRoom,
    );
  }

  Future<void> _openVoiceRoom(VoiceRoom room) async {
    await VoiceRoomPinScreen.tryOpen(context, room, _currentUser);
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

    final index = _posts.indexWhere((item) => item.id == updatedPost.id);
    if (index < 0) return;
    final next = List<Post>.from(_posts);
    next[index] = updatedPost;
    setState(() {
      _posts = next;
    });
  }

  void _clearAllPostcardThemes() {
    if (!mounted) {
      return;
    }

    var changed = false;
    final nextPosts = List<Post>.from(_posts);
    for (var i = 0; i < nextPosts.length; i++) {
      final item = nextPosts[i];
      final hasOwnTheme = (item.authorPostcardTheme ?? '').isNotEmpty;
      final hasInnerTheme =
          (item.originalPost?.authorPostcardTheme ?? '').isNotEmpty;
      if (!hasOwnTheme && !hasInnerTheme) continue;
      changed = true;
      nextPosts[i] = item.copyWith(
        authorPostcardTheme: '',
        originalPost: hasInnerTheme
            ? item.originalPost!.copyWith(authorPostcardTheme: '')
            : item.originalPost,
      );
    }

    if (!changed) return;
    setState(() {
      _posts = nextPosts;
    });
  }

  Future<void> _openComments(Post post) async {
    final commentCount = await showCommentsModal(context: context, post: post);
    if (!mounted || commentCount == null) {
      return;
    }

    final index = _posts.indexWhere((item) => item.id == post.id);
    if (index < 0 || _posts[index].commentCount == commentCount) return;
    final next = List<Post>.from(_posts);
    next[index] = next[index].copyWith(commentCount: commentCount);
    setState(() {
      _posts = next;
    });
  }

  Future<void> _deletePost(Post post) async {
    try {
      await _feedService.deletePost(post.id);
      if (!mounted) return;
      setState(() {
        _posts = _posts.where((item) => item.id != post.id).toList();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Post successfully deleted.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to delete post.')),
      );
    }
  }

  Future<void> _hidePost(Post post) async {
    final previousPosts = List<Post>.from(_posts);

    setState(() {
      _posts = _posts.where((item) => item.id != post.id).toList();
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
        _posts = previousPosts;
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
          currentUser: _currentUser,
          onOpenCurrentUserProfile: widget.onOpenCurrentUserProfile,
          onOpenUserProfile: widget.onOpenUserProfile,
        ),
      ),
    );
  }

  Future<void> _openImages(Post post, int index) async {
    // Single image: go directly to lightbox
    if (post.imageUrls.length == 1) {
      final updated = await Navigator.of(context).push<Post>(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              ImageViewerScreen(
            imageUrls: post.imageUrls,
            initialIndex: index,
            post: post,
            currentUser: _currentUser,
            postId: post.id,
            uploaderName: post.authorFullName,
            createdAt: post.createdAt,
            privacyLabel: post.privacyLabel,
            caption: post.text,
            likeCount: post.likeCount,
            commentCount: post.commentCount,
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            // Fade transition for background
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

    // Multiple images: go to vertical gallery first
    final updated = await Navigator.of(context).push<Post>(
      MaterialPageRoute(
        builder: (_) => VerticalGalleryScreen(
          imageUrls: post.imageUrls,
          initialIndex: index,
          post: post,
          currentUser: _currentUser,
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

  bool _isCurrentUser(String username) {
    final currentUsername = _currentUser.username?.trim().toLowerCase() ?? '';
    return currentUsername.isNotEmpty &&
        username.trim().toLowerCase() == currentUsername;
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const NotificationsScreen()),
    );
  }

  Future<void> _showHomeMenu() async {
    if (_isHomeMenuOpen) {
      return;
    }

    setState(() {
      _isHomeMenuOpen = true;
    });
    _isHeaderVisibleNotifier.value = true;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      isScrollControlled: true,
      builder: (context) => _HomeMenuSheet(
        user: _currentUser,
        onLogout: widget.onLogout,
        onPlaceholder: _showMenuPlaceholder,
      ),
    );

    if (!mounted) return;
    setState(() {
      _isHomeMenuOpen = false;
    });
  }

  void _showMenuPlaceholder(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label is not available yet.')),
    );
  }

  void _showSharePlaceholder(Post post) {
    SharePostSheet.show(
      context,
      post: post,
      currentUser: _currentUser,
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

  void _openStoryViewer(int groupIndex, int storyIndex) {
    final groups = _buildViewerGroups();

    if (groups.isEmpty || groupIndex < 0 || groupIndex >= groups.length) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StoryViewerScreen(
          storyGroups: groups,
          initialGroupIndex: groupIndex,
          initialStoryIndex: storyIndex,
        ),
      ),
    );
  }

  List<List<Story>> _buildViewerGroups() {
    final groups = <List<Story>>[];

    // Pass shallow copies so StoryViewerScreen deletion never mutates HomeScreen state in-place
    if (_ownStories.isNotEmpty) {
      groups.add(List<Story>.from(_ownStories));
    }

    for (final group in _storyGroups) {
      groups.add(List<Story>.from(group));
    }

    return groups;
  }

  Future<void> _openCreateStory() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CreateStoryScreen(user: _currentUser),
      ),
    );
    // FeedService.storyCreatedStream already triggers _loadHomeFeed() once when a story is created.
  }

  Widget _buildSuggestionsRail() {
    final visible = _suggestions
        .where((user) => (user.username ?? '').trim().isNotEmpty)
        .toList(growable: false);
    if (visible.isEmpty) {
      return const SizedBox.shrink();
    }

    return _SuggestionsRail(
      key: const PageStorageKey<String>('home-suggestions-rail-root'),
      users: visible,
      followingUsernames: _followingUsernames,
      followingInFlight: _followingInFlight,
      onFollowTap: _toggleFollow,
      onOpenProfile: _openSuggestionProfile,
    );
  }
}

class _HomeMenuSheet extends StatelessWidget {
  const _HomeMenuSheet({
    required this.user,
    required this.onLogout,
    required this.onPlaceholder,
  });

  final User user;
  final Future<void> Function() onLogout;
  final ValueChanged<String> onPlaceholder;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBgColor = isDark ? const Color(0xFF101012) : const Color(0xFFF2F2F7);
    final cardBgColor = isDark ? const Color(0xFF1E1E20) : Colors.white;
    final dragHandleColor = isDark ? const Color(0xFF38383A) : const Color(0xFFD1D5DB);
    final dividerColor = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E7EB);
    final footerColor = isDark ? const Color(0xFF8E8E93) : const Color(0xFF6B7280);

    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: sheetBgColor,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
        ),
        padding: EdgeInsets.fromLTRB(12.w, 8.h, 12.w, 14.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36.w,
              height: 3.5.h,
              margin: EdgeInsets.only(bottom: 10.h),
              decoration: BoxDecoration(
                color: dragHandleColor,
                borderRadius: BorderRadius.circular(999.r),
              ),
            ),
            // Group 1: Navigation & Features Island
            ClipRRect(
              borderRadius: BorderRadius.circular(14.r),
              child: ColoredBox(
                color: cardBgColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _HomeMenuItem(
                      label: 'Bookmarks',
                      icon: Icons.bookmark_border_rounded,
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => BookmarksScreen(user: user),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, indent: 14.w, color: dividerColor),
                    _HomeMenuItem(
                      label: 'Wallet',
                      icon: Icons.account_balance_wallet_outlined,
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => WalletScreen(user: user),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, indent: 14.w, color: dividerColor),
                    _HomeMenuItem(
                      label: 'Mini-Games',
                      icon: Icons.videogame_asset_outlined,
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => GameRoomScreen(user: user),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, indent: 14.w, color: dividerColor),
                    _HomeMenuItem(
                      label: 'YouTube',
                      icon: Icons.play_circle_outline_rounded,
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          YouTubeSearchScreen.route(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 7.h),
            // Group 2: Account & Session Island
            ClipRRect(
              borderRadius: BorderRadius.circular(14.r),
              child: ColoredBox(
                color: cardBgColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _HomeMenuItem(
                      label: 'Settings',
                      icon: Icons.settings_outlined,
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => SettingsScreen(
                              user: user,
                              onLogout: onLogout,
                            ),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, thickness: 0.5, indent: 14.w, color: dividerColor),
                    _HomeMenuItem(
                      label: 'Logout',
                      icon: Icons.logout_outlined,
                      color: const Color(0xFFED4956),
                      onTap: () async {
                        Navigator.of(context).pop();
                        await onLogout();
                      },
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 12.h),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: footerColor,
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w400,
                ),
                children: const [
                  TextSpan(text: 'Katsklub © 2026 - '),
                  TextSpan(
                    text: 'Created by Riel Seyer',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      decoration: TextDecoration.underline,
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
}

class _HomeMenuItem extends StatelessWidget {
  const _HomeMenuItem({
    required this.label,
    required this.icon,
    required this.onTap,
    this.color,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedColor = color ?? (isDark ? Colors.white : const Color(0xFF111827));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: isDark ? const Color(0xFF2A2A2C) : const Color(0xFFE5E5EA),
        highlightColor: isDark ? const Color(0xFF242426) : const Color(0xFFF2F2F7),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.5.h),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: resolvedColor,
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              Icon(icon, color: resolvedColor, size: 18.5.r),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoriesRow extends StatefulWidget {
  const _StoriesRow({
    super.key,
    required this.user,
    required this.ownStories,
    required this.storyGroups,
    required this.onStoryTap,
    required this.onCreateStory,
  });

  final User user;
  final List<Story> ownStories;
  final List<List<Story>> storyGroups;
  final void Function(int groupIndex, int storyIndex) onStoryTap;
  final VoidCallback onCreateStory;

  @override
  State<_StoriesRow> createState() => _StoriesRowState();
}

class _StoriesRowState extends State<_StoriesRow>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final hasOwnStories = widget.ownStories.isNotEmpty;
    final topPadding = 12.h;
    final bottomPadding = 6.h;
    final rowHeight = 54.w + 4.h + 18.sp + topPadding + bottomPadding;

    return SizedBox(
      height: rowHeight,
      child: ListView.separated(
        clipBehavior: Clip.none,
        key: const PageStorageKey<String>('home_stories_horizontal_list'),
        cacheExtent: 350,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.only(
          left: 10.w,
          right: 10.w,
          top: topPadding,
          bottom: bottomPadding,
        ),
        scrollDirection: Axis.horizontal,
        itemCount: widget.storyGroups.length + 1,
        separatorBuilder: (_, __) => SizedBox(width: 6.w),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _OwnStoryAvatar(
              key: ValueKey<String>('home-story-own-${widget.user.id ?? 'me'}'),
              user: widget.user,
              hasStories: hasOwnStories,
              onOpenViewer:
                  hasOwnStories ? () => widget.onStoryTap(0, 0) : null,
              onCreateStory: widget.onCreateStory,
            );
          }

          final group = widget.storyGroups[index - 1];
          final firstStory = group.first;
          final isSeen = group.every((s) => s.hasViewed);
          final firstUnseenIdx = group.indexWhere((s) => !s.hasViewed);
          final startStoryIdx = firstUnseenIdx >= 0 ? firstUnseenIdx : 0;
          // Group index in viewer: if own stories exist, they're at index 0,
          // so other users start at index 1
          final viewerGroupIndex = hasOwnStories ? index : index - 1;
          return StoryAvatar(
            key: ValueKey<String>('home-story-${firstStory.id}'),
            label: firstStory.authorFullName,
            initials: firstStory.initials,
            avatarUrl: firstStory.authorAvatarUrl,
            avatarFrame: firstStory.authorAvatarFrame,
            isAdmin: firstStory.authorIsAdmin,
            isSeen: isSeen,
            onTap: () => widget.onStoryTap(viewerGroupIndex, startStoryIdx),
          );
        },
      ),
    );
  }
}

class _OwnStoryAvatar extends StatelessWidget {
  const _OwnStoryAvatar({
    super.key,
    required this.user,
    required this.hasStories,
    this.onOpenViewer,
    required this.onCreateStory,
  });

  final User user;
  final bool hasStories;
  final VoidCallback? onOpenViewer;
  final VoidCallback onCreateStory;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: equippedAdminFrameNotifier,
      builder: (context, liveFrame, _) {
        final cleanLive = liveFrame.trim();
        final String? effectiveFrame;
        if (cleanLive.isNotEmpty && cleanLive != 'none') {
          effectiveFrame = cleanLive;
        } else if (cleanLive == 'none') {
          effectiveFrame = null;
        } else {
          final uFrame = user.avatarFrame?.trim();
          effectiveFrame = (uFrame == null || uFrame.isEmpty || uFrame == 'none') ? null : uFrame;
        }

        return StoryAvatar(
          label: hasStories ? 'Your Story' : 'Add Story',
          initials: user.initials,
          avatarUrl: user.avatarUrl ?? '',
          avatarFrame: effectiveFrame ?? 'none',
          isAdmin: user.isAdmin,
          isOwnStory: true,
          hasActiveStory: hasStories,
          showPlus: true,
          onTap: onOpenViewer ?? onCreateStory,
          onPlusTap: onCreateStory,
        );
      },
    );
  }
}

class _NewPostsBadge extends StatelessWidget {
  const _NewPostsBadge({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = count == 1 ? '1 new post' : '$count new posts';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999.r),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
          decoration: BoxDecoration(
            color: const Color(0xFFEE8F3F),
            borderRadius: BorderRadius.circular(999.r),
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 10.r,
                offset: Offset(0, 3.h),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_upward_rounded,
                  size: 16.r, color: Colors.white),
              SizedBox(width: 6.w),
              Text(
                label,
                style: TextStyle(fontFamily: 'SF Pro Rounded',
                  color: Colors.white,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionsRail extends StatefulWidget {
  const _SuggestionsRail({
    super.key,
    required this.users,
    required this.followingUsernames,
    required this.followingInFlight,
    required this.onFollowTap,
    required this.onOpenProfile,
  });

  final List<User> users;
  final Set<String> followingUsernames;
  final Set<String> followingInFlight;
  final ValueChanged<String> onFollowTap;
  final ValueChanged<String> onOpenProfile;

  @override
  State<_SuggestionsRail> createState() => _SuggestionsRailState();
}

class _SuggestionsRailState extends State<_SuggestionsRail>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: EdgeInsets.symmetric(vertical: 8.h),
      color: isDark ? Theme.of(context).colorScheme.surface : Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 10.h),
            child: Text(
              'Suggested for you',
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
                color: isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF111827),
                letterSpacing: -0.2,
              ),
            ),
          ),
          SizedBox(
            height: 260.h,
            child: ListView.separated(
              key: const PageStorageKey<String>('home-suggestions-rail'),
              padding: EdgeInsets.symmetric(horizontal: 12.w),
              physics: const BouncingScrollPhysics(),
              scrollDirection: Axis.horizontal,
              itemCount: widget.users.length,
              separatorBuilder: (_, __) => SizedBox(width: 10.w),
              itemBuilder: (context, index) {
                final user = widget.users[index];
                final username = (user.username ?? '').trim();
                final normalized = username.toLowerCase();
                return RepaintBoundary(
                  child: _SuggestionCard(
                    user: user,
                    isFollowing: widget.followingUsernames.contains(normalized),
                    isLoading: widget.followingInFlight.contains(normalized),
                    onFollowTap: () => widget.onFollowTap(normalized),
                    onTap: () => widget.onOpenProfile(username),
                  ),
                );
              },
            ),
          ),
          SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.user,
    required this.isFollowing,
    required this.isLoading,
    required this.onFollowTap,
    required this.onTap,
  });

  final User user;
  final bool isFollowing;
  final bool isLoading;
  final VoidCallback onFollowTap;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mediaWidth = MediaQuery.sizeOf(context).width;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Aim for ~2 cards visible on first screen with a peek of the third.
    // Rail has 12px horizontal padding + 10px gap between cards.
    final cardWidth = ((mediaWidth - 12 * 2 - 10) / 2.2).clamp(160.0, 220.0);
    final displayName = user.displayName;
    final avatarUrl = (user.avatarUrl ?? '').trim();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: cardWidth,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF242526) : const Color(0xFFF7F8FA),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: avatarUrl.isEmpty
                  ? ColoredBox(
                      color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                      child: Center(
                        child: Text(
                          user.initials,
                          style: TextStyle(fontFamily: 'SF Pro Rounded',
                            fontWeight: FontWeight.w700,
                            color: isDark ? const Color(0xFFE4E6EB) : const Color(0xFF1C1E21),
                            fontSize: 44.sp,
                          ),
                        ),
                      ),
                    )
                  : CachedNetworkImage(
                      imageUrl: ApiConfig.assetUrl(avatarUrl),
                      memCacheWidth: 300,
                      maxWidthDiskCache: 300,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => ColoredBox(
                        color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                      ),
                      errorWidget: (context, url, error) => ColoredBox(
                        color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                        child: Center(
                          child: Text(
                            user.initials,
                            style: TextStyle(fontFamily: 'SF Pro Rounded',
                              fontWeight: FontWeight.w700,
                              color: isDark ? const Color(0xFFE4E6EB) : const Color(0xFF1C1E21),
                              fontSize: 44.sp,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(12.w, 10.h, 10.w, 12.h),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF111827),
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                  SizedBox(width: 8.w),
                  SizedBox(
                    height: 32.h,
                    child: FilledButton(
                      onPressed: isLoading ? null : onFollowTap,
                      style: FilledButton.styleFrom(
                        backgroundColor: isFollowing
                            ? (isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB))
                            : const Color(0xFFFF7A45),
                        foregroundColor: isFollowing
                            ? (isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151))
                            : Colors.white,
                        disabledBackgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                        padding:
                            EdgeInsets.symmetric(horizontal: 14.w),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999.r),
                        ),
                        textStyle: TextStyle(fontFamily: 'SF Pro Rounded',
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      child: isLoading
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: isFollowing
                                    ? (isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151))
                                    : Colors.white,
                              ),
                            )
                          : Text(isFollowing ? 'Following' : 'Follow'),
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
}
