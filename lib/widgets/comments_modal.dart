import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:share_plus/share_plus.dart';

import '../models/post.dart';
import '../theme/app_text_styles.dart';
import '../models/post_comment.dart';
import '../screens/hashtag_screen.dart';
import '../screens/user_profile_screen.dart';
import '../services/feed_service.dart';
import '../services/normal_video_overlay_controller.dart';
import '../utils/emoji_presentation.dart';
import 'loading_skeletons.dart';
import 'mention_autocomplete.dart';
import 'smooth_bottom_sheet.dart';
import 'special_name_text.dart';
import 'user_avatar_with_frame.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'comment_content.dart';
import 'custom_icons.dart';
import 'gif_picker_modal.dart';

enum CommentSortMode {
  relevance,
  newest,
}

class CommentsPageRoute<T> extends PageRouteBuilder<T> {
  CommentsPageRoute({
    required Widget builder,
    super.opaque = true,
    super.settings,
  }) : super(
          pageBuilder: (context, animation, secondaryAnimation) => builder,
          barrierDismissible: false,
          barrierColor: Colors.transparent,
          transitionDuration: const Duration(milliseconds: 240),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return child;
          },
        );
}

Future<int?> showCommentsModal({
  required BuildContext context,
  required Post post,
  double? sheetHeight,
  bool? isHalfSheet,
  int? slideId,
  int? initialSlideCommentCount,
}) {
  final effectiveHalfSheet = isHalfSheet ?? (sheetHeight != null);
  HapticFeedback.lightImpact();
  return Navigator.of(context).push<int>(
    CommentsPageRoute(
      opaque: !effectiveHalfSheet,
      builder: _CommentsSheet(
        post: post,
        sheetHeight: sheetHeight,
        isHalfSheet: effectiveHalfSheet,
        slideId: slideId,
        initialSlideCommentCount: initialSlideCommentCount,
      ),
    ),
  );
}

const String _authorPenSvg =
    '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M3 21h4.75L19.81 8.94003c.43-.43.43-1.12.0-1.55l-3.2-3.2c-.43-.43-1.12-.43-1.55.0L3 16.25V21z" stroke="#2563EB" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M13.5 5.5l5 5" stroke="#2563EB" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';

class _ReplyTarget {
  const _ReplyTarget({
    required this.parentCommentId,
    required this.displayName,
    this.replyToUserId,
  });

  final int parentCommentId;
  final String displayName;
  final String? replyToUserId;
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({
    required this.post,
    this.sheetHeight,
    this.isHalfSheet = false,
    this.slideId,
    this.initialSlideCommentCount,
  });

  final Post post;
  final double? sheetHeight;
  final bool isHalfSheet;
  final int? slideId;
  final int? initialSlideCommentCount;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  static final Map<String, List<PostComment>> _commentsCache = {};
  static final Map<String, int> _commentsTotalCountCache = {};
  static final Map<String, bool> _commentsHasMoreCache = {};
  static final Map<String, int?> _commentsNextBeforeIdCache = {};

  String get _sortParam =>
      _sortMode == CommentSortMode.newest ? 'newest' : 'relevance';

  String get _cacheKey {
    final cleanPostId = widget.post.id.trim();
    if (cleanPostId.isEmpty) return '';
    final slidePart = widget.slideId != null ? '_slide_${widget.slideId}' : '';
    return '$cleanPostId${slidePart}_${_sortMode.name}';
  }

  void _saveFirstPageToCache({
    required List<PostComment> comments,
    required int totalCount,
    required bool hasMore,
    required int? nextBeforeId,
  }) {
    final key = _cacheKey;
    if (key.isNotEmpty) {
      _commentsCache[key] = List<PostComment>.from(comments);
      _commentsTotalCountCache[key] = totalCount;
      _commentsHasMoreCache[key] = hasMore;
      _commentsNextBeforeIdCache[key] = nextBeforeId;
    }
  }

  void _syncCacheInPlace({PostComment? prepended, PostComment? updated}) {
    final key = _cacheKey;
    if (key.isEmpty) return;
    _commentsTotalCountCache[key] = _totalCount;
    final existing = _commentsCache[key];
    if (existing == null) return;
    final next = List<PostComment>.from(existing);
    if (prepended != null) {
      next.removeWhere((c) => c.id == prepended.id);
      next.insert(0, prepended);
    }
    if (updated != null) {
      final idx = next.indexWhere((c) => c.id == updated.id);
      if (idx != -1) {
        next[idx] = updated;
      }
    }
    _commentsCache[key] = next;
  }

  final FeedService _feedService = FeedService();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  CommentSortMode _sortMode = CommentSortMode.relevance;
  List<PostComment> _comments = [];
  final Map<int, List<PostComment>> _repliesByComment = <int, List<PostComment>>{};
  final Map<int, bool> _repliesHasMore = <int, bool>{};
  final Map<int, int?> _repliesNextAfterId = <int, int?>{};
  final Set<int> _expandedReplyThreads = <int>{};
  final Set<int> _loadingReplyThreads = <int>{};
  final Set<int> _loadingMoreReplyThreads = <int>{};
  int _totalCount = 0;
  int? _nextBeforeId;
  _ReplyTarget? _activeReplyTarget;
  String? _attachedGifUrl;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  bool _isSending = false;
  bool _hasMore = false;
  String? _error;
  int _loadGeneration = 0;

  bool _transitionCompleted = false;
  bool _loadTriggered = false;
  Animation<double>? _routeAnimation;
  CurvedAnimation? _slideCurve;
  Animation<Offset>? _slideAnimation;

  @override
  void initState() {
    super.initState();
    final key = _cacheKey;
    final cached = _commentsCache[key];
    if (cached != null) {
      _comments = List<PostComment>.from(cached);
      _totalCount = _commentsTotalCountCache[key] ??
          (widget.initialSlideCommentCount ?? widget.post.commentCount);
      _hasMore = _commentsHasMoreCache[key] ?? false;
      _nextBeforeId = _commentsNextBeforeIdCache[key];
      _isLoading = false;
      _isRefreshing = true;
    } else {
      _totalCount = widget.initialSlideCommentCount ?? widget.post.commentCount;
      _isLoading = true;
    }
    _scrollController.addListener(_handleScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route.animation != null && _routeAnimation == null) {
      _routeAnimation = route.animation;
      _slideCurve = CurvedAnimation(
        parent: _routeAnimation!,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      _slideAnimation = Tween<Offset>(
        begin: const Offset(0.0, 1.0),
        end: Offset.zero,
      ).animate(_slideCurve!);
      if (_routeAnimation!.isCompleted) {
        _transitionCompleted = true;
        if (!_loadTriggered) {
          _loadTriggered = true;
          _loadInitialComments();
        }
      } else {
        _routeAnimation!.addStatusListener(_handleRouteAnimationStatus);
      }
    }
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
      if (mounted) {
        setState(() {
          _transitionCompleted = true;
        });
        if (!_loadTriggered) {
          _loadTriggered = true;
          _loadInitialComments();
        }
      }
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _slideCurve?.dispose();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients ||
        _isLoading ||
        _isRefreshing ||
        _isLoadingMore ||
        !_hasMore) {
      return;
    }

    if (_scrollController.position.extentAfter < 260) {
      _loadMoreComments();
    }
  }

  Future<void> _loadInitialComments() async {
    final generation = ++_loadGeneration;
    final key = _cacheKey;
    final cached = _commentsCache[key];

    _isRefreshing = true;
    if (cached == null) {
      setState(() {
        _isLoading = true;
        _isLoadingMore = false;
        _error = null;
      });
    }

    try {
      final page = await _feedService.loadComments(
        widget.post.id,
        slideId: widget.slideId,
        sort: _sortParam,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _comments = page.comments;
        _totalCount = page.totalCount;
        _hasMore = page.hasMore;
        _nextBeforeId = page.nextBeforeId;
        _isLoading = false;
        _isRefreshing = false;
        _isLoadingMore = false;
        _error = null;
      });
      _saveFirstPageToCache(
        comments: page.comments,
        totalCount: page.totalCount,
        hasMore: page.hasMore,
        nextBeforeId: page.nextBeforeId,
      );
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (cached == null) {
          _error = 'Unable to load comments.';
        }
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Future<void> _loadMoreComments() async {
    final beforeId = _nextBeforeId;
    if (beforeId == null || _isLoadingMore || _isRefreshing) {
      return;
    }

    final generation = _loadGeneration;
    setState(() {
      _isLoadingMore = true;
    });

    try {
      final page = await _feedService.loadComments(
        widget.post.id,
        beforeId: beforeId,
        slideId: widget.slideId,
        sort: _sortParam,
      );
      if (!mounted || generation != _loadGeneration) return;
      final existingIds = _comments.map((comment) => comment.id).toSet();
      setState(() {
        _comments = [
          ..._comments,
          ...page.comments
              .where((comment) => !existingIds.contains(comment.id)),
        ];
        _totalCount = page.totalCount;
        _hasMore = page.hasMore;
        _nextBeforeId = page.nextBeforeId;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoadingMore = false;
      });
    }
  }

  Future<void> _pickGif() async {
    final gif = await showGifPickerModal(context);
    if (gif != null && mounted) {
      setState(() {
        _attachedGifUrl = gif.url;
      });
      _focusNode.requestFocus();
    }
  }

  Future<void> _sendComment() async {
    final text = _textController.text.trim();
    final gif = _attachedGifUrl;
    final activeReplyTarget = _activeReplyTarget;
    if ((text.isEmpty && gif == null) || _isSending) {
      return;
    }

    final body = gif != null
        ? (text.isNotEmpty ? '$text\n$gif' : gif)
        : text;

    final previousText = _textController.text;
    final previousGif = _attachedGifUrl;
    final previousTotalCount = _totalCount;
    final optimisticCount = _totalCount + 1;

    setState(() {
      _isSending = true;
      _totalCount = optimisticCount;
      _attachedGifUrl = null;
    });
    _textController.clear();
    if (widget.slideId == null) {
      FeedService.notifyCommentCountChanged(
        postId: widget.post.id,
        commentCount: optimisticCount,
      );
    }

    try {
      final result = await _feedService.createComment(
        widget.post.id,
        body,
        parentCommentId: activeReplyTarget?.parentCommentId,
        replyToUserId: activeReplyTarget?.replyToUserId,
        slideId: widget.slideId,
      );
      if (!mounted) return;
      _focusNode.unfocus();
      PostComment? updatedParent;
      setState(() {
        if (activeReplyTarget != null) {
          final parentId = activeReplyTarget.parentCommentId;
          final hadLoadedReplies = _repliesByComment.containsKey(parentId);
          final existingReplies =
              _repliesByComment[parentId] ?? const <PostComment>[];
          final mergedReplies = [...existingReplies, result.comment]
              .fold<List<PostComment>>(<PostComment>[], (list, item) {
            if (list.any((existing) => existing.id == item.id)) {
              return list;
            }
            return [...list, item];
          });
          _repliesByComment[parentId] = mergedReplies;
          _expandedReplyThreads.add(parentId);
          _comments = _comments.map((comment) {
            if (comment.id == parentId) {
              if (!hadLoadedReplies && comment.replyCount > 0) {
                _repliesHasMore[parentId] = true;
                _repliesNextAfterId[parentId] = null;
              }
              final nextCount = comment.replyCount + 1 > mergedReplies.length
                  ? comment.replyCount + 1
                  : mergedReplies.length;
              updatedParent = _copyCommentWithReplyCount(comment, nextCount);
              return updatedParent!;
            }
            return comment;
          }).toList();
        } else {
          _comments = [result.comment, ..._comments];
        }
        _totalCount = result.commentCount;
        _activeReplyTarget = null;
        _isSending = false;
      });
      _syncCacheInPlace(
        prepended: activeReplyTarget == null ? result.comment : null,
        updated: updatedParent,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _totalCount = previousTotalCount;
        _attachedGifUrl = previousGif;
      });
      if (_textController.text.isEmpty) {
        _textController.text = previousText;
        _textController.selection = TextSelection.fromPosition(
          TextPosition(offset: _textController.text.length),
        );
      }
      FeedService.notifyCommentCountChanged(
        postId: widget.post.id,
        commentCount: previousTotalCount,
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comment was not sent.')),
      );
    }
  }

  void _startReply(PostComment comment) {
    setState(() {
      _activeReplyTarget = _ReplyTarget(
        parentCommentId: comment.id,
        replyToUserId: comment.authorId,
        displayName: comment.displayName,
      );
    });

    _focusNode.requestFocus();
  }

  void _startReplyToReply(PostComment parentComment, PostComment replyComment) {
    setState(() {
      _activeReplyTarget = _ReplyTarget(
        parentCommentId: parentComment.id,
        replyToUserId: replyComment.authorId,
        displayName: replyComment.displayName,
      );
      _expandedReplyThreads.add(parentComment.id);
    });

    _focusNode.requestFocus();
  }

  void _openHashtag(String tag) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HashtagScreen(tag: tag),
      ),
    );
  }

  void _openMention(String username) {
    if (normalVideoOverlayController.isOpen) {
      normalVideoOverlayController.close();
    }
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: username),
      ),
    );
  }

  void _clearReplyTarget() {
    if (_activeReplyTarget == null) {
      return;
    }

    setState(() {
      _activeReplyTarget = null;
    });
  }

  List<PostComment> _mergeRepliesChronologically(
    List<PostComment> existing,
    List<PostComment> incoming,
  ) {
    final byId = <int, PostComment>{};
    for (final item in existing) {
      byId[item.id] = item;
    }
    for (final item in incoming) {
      byId[item.id] = item;
    }
    final merged = byId.values.toList()
      ..sort((a, b) {
        final dateA = a.createdAt ?? DateTime(1970);
        final dateB = b.createdAt ?? DateTime(1970);
        final cmp = dateA.compareTo(dateB);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    return merged;
  }

  Future<void> _toggleReplies(PostComment comment) async {
    final commentId = comment.id;
    if (_expandedReplyThreads.contains(commentId)) {
      setState(() {
        _expandedReplyThreads.remove(commentId);
      });
      return;
    }

    if (_repliesByComment.containsKey(commentId)) {
      setState(() {
        _expandedReplyThreads.add(commentId);
      });
      return;
    }

    if (_loadingReplyThreads.contains(commentId)) {
      return;
    }

    setState(() {
      _loadingReplyThreads.add(commentId);
    });

    try {
      final page = await _feedService.loadCommentRepliesPage(
        commentId,
        limit: 5,
      );
      if (!mounted) {
        return;
      }

      PostComment? updatedComment;
      setState(() {
        _repliesByComment[commentId] = page.replies;
        _repliesHasMore[commentId] = page.hasMore;
        _repliesNextAfterId[commentId] = page.nextAfterId;
        _expandedReplyThreads.add(commentId);
        _loadingReplyThreads.remove(commentId);
        _comments = _comments.map((item) {
          if (item.id == commentId) {
            updatedComment = _copyCommentWithReplyCount(item, page.totalCount);
            return updatedComment!;
          }
          return item;
        }).toList();
      });
      _syncCacheInPlace(updated: updatedComment);
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loadingReplyThreads.remove(commentId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load replies.')),
      );
    }
  }

  Future<void> _loadMoreReplies(PostComment comment) async {
    final commentId = comment.id;
    if (_loadingMoreReplyThreads.contains(commentId) ||
        _loadingReplyThreads.contains(commentId) ||
        _repliesHasMore[commentId] != true) {
      return;
    }

    setState(() {
      _loadingMoreReplyThreads.add(commentId);
    });

    try {
      final page = await _feedService.loadCommentRepliesPage(
        commentId,
        limit: 5,
        afterId: _repliesNextAfterId[commentId],
      );
      if (!mounted) {
        return;
      }

      final existing = _repliesByComment[commentId] ?? const <PostComment>[];
      final merged = _mergeRepliesChronologically(existing, page.replies);
      PostComment? updatedComment;
      setState(() {
        _repliesByComment[commentId] = merged;
        _repliesHasMore[commentId] =
            page.hasMore && merged.length < page.totalCount;
        _repliesNextAfterId[commentId] = page.nextAfterId;
        _loadingMoreReplyThreads.remove(commentId);
        _comments = _comments.map((item) {
          if (item.id == commentId) {
            updatedComment = _copyCommentWithReplyCount(item, page.totalCount);
            return updatedComment!;
          }
          return item;
        }).toList();
      });
      _syncCacheInPlace(updated: updatedComment);
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loadingMoreReplyThreads.remove(commentId);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load more replies.')),
      );
    }
  }

  void _changeSortMode(CommentSortMode mode) {
    if (_sortMode == mode) {
      return;
    }

    setState(() {
      _sortMode = mode;
      _error = null;
      _isLoadingMore = false;
      final cached = _commentsCache[_cacheKey];
      if (cached != null) {
        _comments = List<PostComment>.from(cached);
        _totalCount = _commentsTotalCountCache[_cacheKey] ?? _totalCount;
        _hasMore = _commentsHasMoreCache[_cacheKey] ?? false;
        _nextBeforeId = _commentsNextBeforeIdCache[_cacheKey];
        _isLoading = false;
        _isRefreshing = true;
      } else {
        _comments = [];
        _hasMore = false;
        _nextBeforeId = null;
        _isLoading = true;
      }
    });

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }

    _loadInitialComments();
  }

  Future<void> _toggleLikeComment(PostComment comment) async {
    try {
      final updated = await _feedService.toggleCommentLike(comment);
      if (!mounted) return;
      setState(() {
        if (comment.parentCommentId == null) {
          final idx = _comments.indexWhere((c) => c.id == comment.id);
          if (idx != -1) {
            final next = List<PostComment>.from(_comments);
            next[idx] = updated;
            _comments = next;
          }
        } else {
          final parentId = comment.parentCommentId!;
          final replyList = _repliesByComment[parentId];
          if (replyList != null) {
            final idx = replyList.indexWhere((r) => r.id == comment.id);
            if (idx != -1) {
              final next = List<PostComment>.from(replyList);
              next[idx] = updated;
              _repliesByComment[parentId] = next;
            }
          }
        }
      });
      if (comment.parentCommentId == null) {
        _syncCacheInPlace(updated: updated);
      }
    } catch (_) {}
  }

  Widget _buildSortModeBar(BuildContext context, bool isDark) {
    if (_isLoading || _error != null || _comments.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: isDark ? Theme.of(context).colorScheme.surface : const Color(0xFFF7F8FA),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () => _showSortModeSelectionMenu(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _sortMode == CommentSortMode.relevance ? 'Most Relevant' : 'Newest First',
                  style: TextStyle(
                    color: isDark ? const Color(0xFFF2F4F7) : const Color(0xFF65676B),
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showSortModeSelectionMenu(BuildContext context) {
    final isRelevance = _sortMode == CommentSortMode.relevance;
    final isNewest = _sortMode == CommentSortMode.newest;

    KatsBottomSheet.showMenu<void>(
      context,
      title: 'Sort comments',
      iconOnRight: false,
      items: [
        KatsSheetItem(
          title: 'Most Relevant',
          subtitle:
              'Shows comments with more likes, replies, and author responses first.',
          icon: Icons.star_rounded,
          iconColor: isRelevance ? const Color(0xFFFF7A45) : null,
          trailing: isRelevance
              ? const Icon(
                  Icons.check_rounded,
                  color: Color(0xFFFF7A45),
                  size: 18,
                )
              : null,
          onTap: () {
            Navigator.pop(context);
            _changeSortMode(CommentSortMode.relevance);
          },
        ),
        KatsSheetItem(
          title: 'Newest First',
          subtitle:
              'Shows comments in chronological order, with the newest at the top.',
          icon: Icons.access_time_rounded,
          iconColor: isNewest ? const Color(0xFFFF7A45) : null,
          trailing: isNewest
              ? const Icon(
                  Icons.check_rounded,
                  color: Color(0xFFFF7A45),
                  size: 18,
                )
              : null,
          onTap: () {
            Navigator.pop(context);
            _changeSortMode(CommentSortMode.newest);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = isDark ? const Color(0xFF0F0F10) : const Color(0xFF707276);
    final sheetBg = isDark ? Theme.of(context).colorScheme.surface : Colors.white;
    final dividerColor = isDark ? const Color(0xFF23252A) : const Color(0xFFE5E7EB);

    final slideAnimation =
        _slideAnimation ?? const AlwaysStoppedAnimation<Offset>(Offset.zero);

    final systemUiStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: sheetBg,
      systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    );

    final Widget sheetContent = Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        boxShadow: widget.isHalfSheet
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ]
            : null,
      ),
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) > 300) {
                Navigator.of(context).pop(_totalCount);
              }
            },
            onVerticalDragUpdate: (details) {
              if ((details.primaryDelta ?? 0) > 10) {
                Navigator.of(context).pop(_totalCount);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 8),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF3E4042) : const Color(0xFFD1D5DB),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                _CommentsHeader(
                  totalCount: _totalCount,
                  onClose: () => Navigator.of(context).pop(_totalCount),
                ),
              ],
            ),
          ),
          Divider(height: 0.8, thickness: 0.8, color: dividerColor),
          _buildSortModeBar(context, isDark),
          Expanded(child: _buildBody()),
          Divider(height: 0.8, thickness: 0.8, color: dividerColor),
          _CommentComposer(
            controller: _textController,
            focusNode: _focusNode,
            isSending: _isSending,
            replyTarget: _activeReplyTarget,
            onClearReplyTarget: _clearReplyTarget,
            attachedGifUrl: _attachedGifUrl,
            onClearGif: () => setState(() => _attachedGifUrl = null),
            onPickGif: _pickGif,
            onSend: _sendComment,
          ),
        ],
      ),
    );

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          HapticFeedback.lightImpact();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemUiStyle,
        child: Scaffold(
          backgroundColor: widget.isHalfSheet ? Colors.transparent : scaffoldBg,
          resizeToAvoidBottomInset: false,
          body: _CommentsSheetKeyboardFrame(
            isHalfSheet: widget.isHalfSheet,
            sheetHeight: widget.sheetHeight,
            slideAnimation: slideAnimation,
            onDismissHalfSheet: () => Navigator.of(context).pop(_totalCount),
            child: sheetContent,
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
        child: PostCommentsSkeletonList(animate: _transitionCompleted),
      );
    }

    if (_error != null) {
      return Center(
        child: TextButton(
          onPressed: _loadInitialComments,
          child: const Text('Retry loading comments'),
        ),
      );
    }

    final comments = _comments;
    if (comments.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(
                'assets/images/nocomment.svg',
                width: 96,
                height: 96,
              ),
              const SizedBox(height: 14),
              Text(
                'No comments yet.',
                style: TextStyle(
                  color: const Color(0xFF9CA3AF),
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Be the first one to start the conversation!',
                style: TextStyle(
                  color: const Color(0xFF6B7280),
                  fontSize: 12.sp,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      controller: _scrollController,
      cacheExtent: 1200,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
      itemCount: comments.length + (_isLoadingMore ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (index >= comments.length) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: PostCommentSkeleton(compact: true),
          );
        }

        final comment = comments[index];
        final replies = _repliesByComment[comment.id] ?? const <PostComment>[];
        final isRepliesExpanded = _expandedReplyThreads.contains(comment.id);
        final isLoadingReplies = _loadingReplyThreads.contains(comment.id);
        final hasMoreReplies = _repliesHasMore[comment.id] == true &&
            replies.length < comment.replyCount;
        final isLoadingMoreReplies =
            _loadingMoreReplyThreads.contains(comment.id);

        return RepaintBoundary(
          child: _CommentTile(
            key: ValueKey('comment-${comment.id}'),
            comment: comment,
            replies: replies,
            isRepliesExpanded: isRepliesExpanded,
            isLoadingReplies: isLoadingReplies,
            hasMoreReplies: hasMoreReplies,
            isLoadingMoreReplies: isLoadingMoreReplies,
            onReply: _startReply,
            onToggleReplies:
                comment.replyCount > 0 ? _toggleReplies : null,
            onLoadMoreReplies: hasMoreReplies ? _loadMoreReplies : null,
            onReplyToReply: _startReplyToReply,
            onHashtagTap: _openHashtag,
            onMentionTap: _openMention,
            onLikeComment: _toggleLikeComment,
          ),
        );
      },
    );
  }
}

/// Isolates `MediaQuery.viewInsetsOf` so keyboard animations glide smoothly
/// without rebuilding the comments `ListView` or comment tiles on every frame.
class _CommentsSheetKeyboardFrame extends StatelessWidget {
  const _CommentsSheetKeyboardFrame({
    required this.isHalfSheet,
    required this.sheetHeight,
    required this.slideAnimation,
    required this.onDismissHalfSheet,
    required this.child,
  });

  final bool isHalfSheet;
  final double? sheetHeight;
  final Animation<Offset> slideAnimation;
  final VoidCallback onDismissHalfSheet;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    if (!isHalfSheet) {
      return SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboardInset),
          child: SlideTransition(
            position: slideAnimation,
            child: child,
          ),
        ),
      );
    }

    final targetSheetHeight = sheetHeight ?? (screenHeight * 0.62);
    final topSpaceHeight =
        (screenHeight - targetSheetHeight - keyboardInset).clamp(0.0, screenHeight);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Column(
        children: [
          if (topSpaceHeight > 0)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDismissHalfSheet,
              child: SizedBox(
                height: topSpaceHeight,
                width: double.infinity,
              ),
            ),
          Expanded(
            child: SlideTransition(
              position: slideAnimation,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentsHeader extends StatelessWidget {
  const _CommentsHeader({
    required this.totalCount,
    required this.onClose,
  });

  final int totalCount;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final label = totalCount <= 0
        ? 'Comments'
        : (totalCount == 1 ? '1 comment' : '$totalCount comments');

    return SizedBox(
      height: 42,
      child: Row(
        children: [
          const SizedBox(width: 44),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: IconButton(
              icon: const Icon(Icons.close_rounded, size: 20),
              color: Theme.of(context).colorScheme.onSurface,
              onPressed: onClose,
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.replies,
    required this.isRepliesExpanded,
    required this.isLoadingReplies,
    this.hasMoreReplies = false,
    this.isLoadingMoreReplies = false,
    required this.onReply,
    required this.onReplyToReply,
    required this.onHashtagTap,
    required this.onMentionTap,
    required this.onLikeComment,
    this.onToggleReplies,
    this.onLoadMoreReplies,
    super.key,
  });

  final PostComment comment;
  final List<PostComment> replies;
  final bool isRepliesExpanded;
  final bool isLoadingReplies;
  final bool hasMoreReplies;
  final bool isLoadingMoreReplies;
  final ValueChanged<PostComment> onReply;
  final void Function(PostComment parent, PostComment reply) onReplyToReply;
  final ValueChanged<String> onHashtagTap;
  final ValueChanged<String> onMentionTap;
  final ValueChanged<PostComment> onLikeComment;
  final ValueChanged<PostComment>? onToggleReplies;
  final ValueChanged<PostComment>? onLoadMoreReplies;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryTextColor = isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B);
    final primaryTextColor = isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF1C1E21);
    final dotColor = isDark ? const Color(0xFF65676B) : const Color(0xFFB0B3B8);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openAuthor(context, comment),
              child: _CommentAvatar(comment: comment),
            ),
            SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onLongPress: () => _showCommentActionsMenu(
                      context,
                      comment,
                      onReply: () => onReply(comment),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF222429) : const Color(0xFFF0F2F5),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _openAuthor(context, comment),
                                    child: SpecialNameText(
                                      username: comment.authorUsername,
                                      displayName: comment.displayName,
                                      style: KatsText.commentAuthor(context).copyWith(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      isAdmin: comment.authorIsAdmin,
                                      isAuthor: comment.authorIsAuthor,
                                    ),
                                  ),
                                ),
                                if (comment.authorIsVerified ||
                                    comment.authorIsAdmin) ...[
                                  SizedBox(width: 4),
                                  const Icon(
                                    Icons.verified,
                                    size: 14,
                                    color: Color(0xFF1D9BF0),
                                  ),
                                ],
                                if (comment.authorIsAuthor) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF1E3A8A)
                                          : const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SvgPicture.string(
                                          _authorPenSvg,
                                          width: 10,
                                          height: 10,
                                          colorFilter: ColorFilter.mode(
                                            isDark
                                                ? const Color(0xFF93C5FD)
                                                : const Color(0xFF2563EB),
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          'Author',
                                          style: TextStyle(
                                            color: isDark
                                                ? const Color(0xFF93C5FD)
                                                : const Color(0xFF2563EB),
                                            fontSize: 10.sp,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (comment.timeAgo.isNotEmpty) ...[
                                  SizedBox(width: 6),
                                  Text(
                                    '·',
                                    style: TextStyle(
                                      color: secondaryTextColor,
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    comment.timeAgo,
                                    style: TextStyle(
                                      color: secondaryTextColor,
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            SizedBox(height: 3),
                            CommentContent(
                              text: comment.body,
                              style: KatsText.commentBody(context),
                              onHashtagTap: onHashtagTap,
                              onMentionTap: onMentionTap,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InkWell(
                          onTap: () => onReply(comment),
                          child: Text(
                            'Reply',
                            style: KatsText.countLabel(context, secondaryTextColor)
                                .copyWith(fontSize: 10.sp),
                          ),
                        ),
                        if (comment.replyCount > 0 && onToggleReplies != null) ...[
                          Text(
                            '·',
                            style: KatsText.countLabel(context, dotColor)
                                .copyWith(fontSize: 10.sp),
                          ),
                          InkWell(
                            onTap: () => onToggleReplies!(comment),
                            child: Text(
                              isRepliesExpanded
                                  ? 'Hide replies'
                                  : comment.replyCount == 1
                                      ? 'View 1 reply'
                                      : 'View ${comment.replyCount} replies',
                              style: KatsText.viewReplies(context)
                                  .copyWith(fontSize: 10.sp),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 8),
            _CommentLikeButton(
              comment: comment,
              onLike: () => onLikeComment(comment),
            ),
          ],
        ),
        if (isLoadingReplies)
          const Padding(
            padding: EdgeInsets.fromLTRB(46, 10, 0, 0),
            child: SkeletonPulse(
              child: Column(
                children: [
                  PostCommentSkeleton(compact: true, variant: 0, animate: false),
                  SizedBox(height: 10),
                  PostCommentSkeleton(compact: true, variant: 1, animate: false),
                ],
              ),
            ),
          ),
        if (isRepliesExpanded && replies.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(46, 10, 0, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...replies.map(
                  (reply) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ReplyTile(
                      reply: reply,
                      onReply: () => onReplyToReply(comment, reply),
                      onHashtagTap: onHashtagTap,
                      onMentionTap: onMentionTap,
                      onLikeReply: onLikeComment,
                    ),
                  ),
                ),
                if (hasMoreReplies || isLoadingMoreReplies)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: isLoadingMoreReplies || onLoadMoreReplies == null
                          ? null
                          : () => onLoadMoreReplies!(comment),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 20,
                            height: 1.5,
                            color: dotColor,
                            margin: const EdgeInsets.only(right: 8),
                          ),
                          Text(
                            isLoadingMoreReplies
                                ? 'Loading more replies...'
                                : () {
                                    final remaining =
                                        comment.replyCount - replies.length;
                                    if (remaining <= 1) {
                                      return 'View 1 more reply';
                                    }
                                    return 'View $remaining more replies';
                                  }(),
                            style: KatsText.viewReplies(
                              context,
                              isLoading: isLoadingMoreReplies,
                            ).copyWith(fontSize: 10.sp),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ReplyTile extends StatefulWidget {
  const _ReplyTile({
    required this.reply,
    required this.onReply,
    required this.onHashtagTap,
    required this.onMentionTap,
    required this.onLikeReply,
  });

  final PostComment reply;
  final VoidCallback onReply;
  final ValueChanged<String> onHashtagTap;
  final ValueChanged<String> onMentionTap;
  final ValueChanged<PostComment> onLikeReply;

  @override
  State<_ReplyTile> createState() => _ReplyTileState();
}

class _ReplyTileState extends State<_ReplyTile> {
  TapGestureRecognizer? _replyTapRecognizer;

  void _syncReplyRecognizer() {
    final username = (widget.reply.replyToUsername ?? '').trim();
    if (username.isEmpty) {
      _replyTapRecognizer?.dispose();
      _replyTapRecognizer = null;
      return;
    }
    _replyTapRecognizer ??= TapGestureRecognizer();
    _replyTapRecognizer!.onTap = () => widget.onMentionTap(username);
  }

  @override
  void initState() {
    super.initState();
    _syncReplyRecognizer();
  }

  @override
  void didUpdateWidget(covariant _ReplyTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reply.replyToUsername != widget.reply.replyToUsername) {
      _syncReplyRecognizer();
    }
  }

  @override
  void dispose() {
    _replyTapRecognizer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reply = widget.reply;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryTextColor = isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openAuthor(context, reply),
          child: _CommentAvatar(comment: reply, size: 30),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onLongPress: () => _showCommentActionsMenu(
                  context,
                  reply,
                  onReply: widget.onReply,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF222429) : const Color(0xFFF0F2F5),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _openAuthor(context, reply),
                                child: SpecialNameText(
                                  username: reply.authorUsername,
                                  displayName: reply.displayName,
                                  style: KatsText.commentAuthor(context).copyWith(
                                    fontWeight: FontWeight.w500,
                                  ),
                                  isAdmin: reply.authorIsAdmin,
                                  isAuthor: reply.authorIsAuthor,
                                ),
                              ),
                            ),
                            if (reply.authorIsVerified ||
                                reply.authorIsAdmin) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified,
                                size: 14,
                                color: Color(0xFF1D9BF0),
                              ),
                            ],
                            if (reply.authorIsAuthor) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E3A8A)
                                      : const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SvgPicture.string(
                                      _authorPenSvg,
                                      width: 10,
                                      height: 10,
                                      colorFilter: ColorFilter.mode(
                                        isDark
                                            ? const Color(0xFF93C5FD)
                                            : const Color(0xFF2563EB),
                                        BlendMode.srcIn,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      'Author',
                                      style: TextStyle(
                                        color: isDark
                                            ? const Color(0xFF93C5FD)
                                            : const Color(0xFF2563EB),
                                        fontSize: 10.sp,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (reply.timeAgo.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Text(
                                '·',
                                style: TextStyle(
                                  color: secondaryTextColor,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                reply.timeAgo,
                                style: TextStyle(
                                  color: secondaryTextColor,
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        CommentContent(
                          text: reply.body,
                          style: KatsText.replyBody(context),
                          onHashtagTap: widget.onHashtagTap,
                          onMentionTap: widget.onMentionTap,
                          prefixSpans: [
                            if ((reply.replyToFullName ?? '').trim().isNotEmpty)
                              TextSpan(
                                text: '${reply.replyToFullName!.trim()} ',
                                style: TextStyle(
                                  color: isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
                                  fontWeight: FontWeight.w500,
                                ),
                                recognizer: _replyTapRecognizer,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    InkWell(
                      onTap: widget.onReply,
                      child: Text(
                        'Reply',
                        style: TextStyle(
                          color: secondaryTextColor,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _CommentLikeButton(
          comment: reply,
          onLike: () => widget.onLikeReply(reply),
        ),
      ],
    );
  }
}

void _openAuthor(BuildContext context, PostComment comment) {
  final username = comment.authorUsername.trim();
  if (username.isEmpty) return;
  if (normalVideoOverlayController.isOpen) {
    normalVideoOverlayController.close();
  }
  final navigator = Navigator.of(context);
  navigator.pop();
  navigator.push(
    MaterialPageRoute(
      builder: (_) => UserProfileScreen(
        username: username,
        seedFullName: comment.authorFullName,
        seedAvatarUrl: comment.authorAvatarUrl,
        seedIsVerified: comment.authorIsVerified,
        seedIsAdmin: comment.authorIsAdmin,
      ),
    ),
  );
}

class _CommentAvatar extends StatelessWidget {
  const _CommentAvatar({
    required this.comment,
    this.size = 38,
  });

  final PostComment comment;
  final double size;

  @override
  Widget build(BuildContext context) {
    return UserAvatarWithFrame(
      avatarUrl: comment.authorAvatarUrl,
      initials: comment.authorInitials,
      radius: size / 2,
      isAdmin: comment.authorIsAdmin,
      framePath: comment.authorAvatarFrame,
    );
  }
}

class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({
    required this.initials,
    this.size = 38,
  });

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
        shape: BoxShape.circle,
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151),
          fontSize: 12.sp,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _CommentComposer extends StatelessWidget {
  const _CommentComposer({
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.replyTarget,
    required this.onClearReplyTarget,
    this.attachedGifUrl,
    this.onClearGif,
    this.onPickGif,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSending;
  final _ReplyTarget? replyTarget;
  final VoidCallback onClearReplyTarget;
  final String? attachedGifUrl;
  final VoidCallback? onClearGif;
  final VoidCallback? onPickGif;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryTextColor = isDark ? const Color(0xFFB0B3B8) : const Color(0xFF65676B);
    final primaryTextColor = isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF1C1E21);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (replyTarget != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Replying to ${replyTarget!.displayName}',
                        style: TextStyle(
                          color: secondaryTextColor,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: onClearReplyTarget,
                      style: TextButton.styleFrom(
                        foregroundColor: secondaryTextColor,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 0),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (attachedGifUrl != null)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                alignment: Alignment.centerLeft,
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: RepaintBoundary(
                        child: CachedNetworkImage(
                          imageUrl: attachedGifUrl!,
                          height: 96.h,
                          width: 140.w,
                          memCacheHeight: (96.h * 2).round().clamp(100, 250),
                          fit: BoxFit.cover,
                          fadeInDuration: const Duration(milliseconds: 120),
                          placeholder: (_, __) => Container(
                            height: 96.h,
                            width: 140.w,
                            color: isDark ? Colors.white10 : Colors.black12,
                          ),
                          errorWidget: (_, __, ___) => Container(
                            height: 96.h,
                            width: 140.w,
                            color: Colors.red.withValues(alpha: 0.1),
                            child: const Icon(Icons.broken_image_rounded, size: 20),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: GestureDetector(
                        onTap: onClearGif,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                            size: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: controller,
                        focusNode: focusNode,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.newline,
                        inputFormatters: [EmojiPresentationFormatter()],
                        style: TextStyle(
                            color: isDark
                                ? const Color(0xFFE4E6EB)
                                : const Color(0xFF050505),
                            fontSize: 13.5.sp,
                            height: 1.33,
                            letterSpacing: -0.2,
                            fontWeight: FontWeight.w400),
                        decoration: InputDecoration(
                          hintText: replyTarget == null
                              ? 'Write a comment...'
                              : 'Reply to ${replyTarget!.displayName}...',
                          hintMaxLines: 1,
                          hintStyle: TextStyle(
                              color: const Color(0xFF9CA3AF),
                              fontSize: 13.5.sp,
                              height: 1.33),
                          isDense: true,
                          filled: true,
                          fillColor: isDark ? const Color(0xFF1E1F20) : const Color(0xFFF3F4F6),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          suffixIcon: IconButton(
                            icon: CustomIcons.gif(
                              size: 20,
                              color: isDark
                                  ? const Color(0xFF9CA3AF)
                                  : const Color(0xFF6B7280),
                            ),
                            splashRadius: 18,
                            tooltip: 'GIF',
                            onPressed: isSending ? null : onPickGif,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      MentionAutocomplete(
                        controller: controller,
                        focusNode: focusNode,
                        enabled: !isSending,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, val, _) {
                    final canSend = !isSending &&
                        (val.text.trim().isNotEmpty || attachedGifUrl != null);
                    return SizedBox(
                      width: 42,
                      height: 42,
                      child: IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFFF7A45),
                          disabledBackgroundColor: isDark
                              ? const Color(0xFF2D2E30)
                              : const Color(0xFFD1D5DB),
                        ),
                        icon: isSending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 19),
                        color: Colors.white,
                        onPressed: canSend ? onSend : null,
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

PostComment _copyCommentWithReplyCount(PostComment comment, int replyCount) {
  return comment.copyWith(replyCount: replyCount);
}

Future<void> _showReportCommentDialog(BuildContext context, PostComment comment) async {
  final commentId = comment.id;
  if (commentId == 0) return;

  final reasons = [
    'Spam',
    'Harassment or bullying',
    'Hate speech',
    'Nudity or sexual content',
    'Violence or dangerous content',
    'Something else',
  ];

  String? selectedReason = reasons.first;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text('Report Comment'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: reasons.map((reason) {
                  return RadioListTile<String>(
                    title: Text(reason, style: TextStyle(fontSize: 12.sp)),
                    value: reason,
                    groupValue: selectedReason,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (value) {
                      setState(() {
                        selectedReason = value;
                      });
                    },
                  );
                }).toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text('Report'),
              ),
            ],
          );
        },
      );
    },
  );

  if (confirmed != true || selectedReason == null) {
    return;
  }

  final ok = await FeedService().reportComment(commentId, selectedReason!);
  if (!context.mounted) {
    return;
  }

  if (!ok) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not submit report. Please try again.')),
    );
    return;
  }

  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Thank you for reporting this comment. We will review it shortly.')),
  );
}



class _CommentLikeButton extends StatefulWidget {
  const _CommentLikeButton({
    required this.comment,
    required this.onLike,
    super.key,
  });

  final PostComment comment;
  final VoidCallback onLike;

  @override
  State<_CommentLikeButton> createState() => _CommentLikeButtonState();
}

class _CommentLikeButtonState extends State<_CommentLikeButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 170),
    );
    _scale = Tween<double>(begin: 1.0, end: 1.22).animate(
      CurvedAnimation(parent: _controller, curve: Curves.elasticOut),
    );
  }

  @override
  void didUpdateWidget(covariant _CommentLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final likedNow = widget.comment.likeCount != oldWidget.comment.likeCount &&
        widget.comment.likeCount > oldWidget.comment.likeCount;
    final heartLikedNow = widget.comment.likedByMe != oldWidget.comment.likedByMe &&
        widget.comment.likedByMe;
    if (likedNow || heartLikedNow) {
      HapticFeedback.lightImpact();
      _controller.forward().then((_) => _controller.reverse());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLiked = widget.comment.likedByMe;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(height: 12.h),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onLike,
          child: ScaleTransition(
            scale: _scale,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.all(4.r),
              child: Icon(
                isLiked ? Icons.favorite : Icons.favorite_border,
                size: 15.r,
                color: isLiked ? Colors.redAccent : const Color(0xFF8E8E93),
              ),
            ),
          ),
        ),
        if (widget.comment.likeCount > 0) ...[
          SizedBox(height: 2.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onLike,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, animation) {
                return ScaleTransition(
                  scale: animation,
                  child: FadeTransition(opacity: animation, child: child),
                );
              },
              child: Text(
                '${widget.comment.likeCount}',
                key: ValueKey<int>(widget.comment.likeCount),
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : const Color(0xFF111827),
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

void _showCommentActionsMenu(BuildContext context, PostComment comment, {required VoidCallback onReply}) {
  KatsBottomSheet.showGroupedMenu<void>(
    context,
    iconOnRight: false,
    groups: [
      KatsSheetGroup(
        items: [
          KatsSheetItem(
            title: 'Reply',
            icon: Icons.reply_rounded,
            onTap: () {
              Navigator.pop(context);
              onReply();
            },
          ),
          KatsSheetItem(
            title: 'Copy text',
            icon: Icons.copy_rounded,
            onTap: () {
              Navigator.pop(context);
              Clipboard.setData(ClipboardData(text: comment.body));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Comment copied to clipboard'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
          ),
          KatsSheetItem(
            title: 'Share comment',
            icon: Icons.share_rounded,
            onTap: () {
              Navigator.pop(context);
              Share.share(comment.body);
            },
          ),
          KatsSheetItem(
            title: 'View edit history',
            icon: Icons.history_rounded,
            onTap: () {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('No edit history available.')),
              );
            },
          ),
        ],
      ),
      KatsSheetGroup(
        items: [
          KatsSheetItem(
            title: 'Hide comment',
            icon: Icons.visibility_off_rounded,
            onTap: () {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Comment hidden.')),
              );
            },
          ),
          KatsSheetItem(
            title: 'Report comment',
            icon: Icons.report_problem_rounded,
            isDestructive: true,
            onTap: () {
              Navigator.pop(context);
              _showReportCommentDialog(context, comment);
            },
          ),
        ],
      ),
    ],
  );
}
