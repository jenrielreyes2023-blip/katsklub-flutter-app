import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../config/post_backgrounds.dart';
import '../models/post.dart';
import '../theme/app_text_styles.dart';
import '../models/post_comment.dart';
import '../models/user.dart';
import '../services/feed_service.dart';
import '../widgets/custom_icons.dart';
import '../widgets/gif_picker_modal.dart';
import '../widgets/expandable_post_text.dart';
import '../widgets/loading_skeletons.dart';
import '../config/postcard_nameplates_data.dart';
import '../widgets/normal_video_overlay_host.dart';
import '../widgets/post_detail_comments.dart';
import '../widgets/post_image_grid.dart';
import '../widgets/post_card.dart';
import '../widgets/special_name_text.dart';
import '../widgets/post_with_users_line.dart';
import '../widgets/repost_source_preview.dart';
import '../widgets/share_post_sheet.dart';
import '../widgets/sensitive_content_wrapper.dart';
import '../widgets/smooth_bottom_sheet.dart';
import '../widgets/user_avatar_with_frame.dart';
import 'image_viewer_screen.dart';
import 'repost_post_screen.dart';
import 'youtube_player_screen.dart';
import 'user_profile_screen.dart';
import 'vertical_gallery_screen.dart';

enum _CommentSortMode {
  relevance,
  newest,
}

class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({
    required this.postId,
    this.initialPost,
    this.currentUser,
    this.onOpenCurrentUserProfile,
    this.onOpenUserProfile,
    this.targetCommentId,
    this.targetSlideId,
    super.key,
  });

  final String postId;
  final Post? initialPost;
  final User? currentUser;
  final VoidCallback? onOpenCurrentUserProfile;
  final ValueChanged<String>? onOpenUserProfile;
  final int? targetCommentId;
  final int? targetSlideId;

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final FeedService _feedService = FeedService();
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _commentFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  Post? _post;
  StreamSubscription<Post>? _postUpdatedSubscription;
  StreamSubscription<ProfileStatsChange>? _profileStatsSubscription;
  _CommentSortMode _sortMode = _CommentSortMode.relevance;
  List<PostComment> _comments = const [];
  int _commentsLoadGeneration = 0;

  String get _sortParam =>
      _sortMode == _CommentSortMode.newest ? 'newest' : 'relevance';
  final Map<int, List<PostComment>> _repliesByComment =
      <int, List<PostComment>>{};
  final Map<int, bool> _repliesHasMore = <int, bool>{};
  final Map<int, int?> _repliesNextAfterId = <int, int?>{};
  final Set<int> _expandedReplyThreads = <int>{};
  final Set<int> _loadingReplyThreads = <int>{};
  final Set<int> _loadingMoreReplyThreads = <int>{};
  _ReplyTarget? _activeReplyTarget;
  String? _attachedGifUrl;
  int _musicCarouselIndex = 0;
  int? _nextCommentsBeforeId;
  bool _hasMoreComments = false;
  bool _isLoadingPost = true;
  bool _isLoadingComments = true;
  bool _isLoadingMoreComments = false;
  bool _isLiking = false;
  bool _isVotingPoll = false;
  bool _isSendingComment = false;
  bool _isTextExpanded = false;
  bool _hasLocalLikeState = false;
  final Map<int, GlobalKey> _commentKeys = <int, GlobalKey>{};
  int? _highlightedCommentId;
  bool _targetDeliveryStarted = false;
  bool _targetSlideOpened = false;
  Timer? _highlightFadeTimer;

  @override
  void initState() {
    super.initState();
    _post = widget.initialPost;
    if (_post != null && _post!.isGhost) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pop();
        }
      });
      return;
    }
    _isLoadingPost = widget.initialPost == null;
    _scrollController.addListener(_handleCommentsScroll);
    _bindFeedEvents();
    _loadPost();
    _loadCommentsPreview();
  }

  @override
  void dispose() {
    _highlightFadeTimer?.cancel();
    _scrollController.removeListener(_handleCommentsScroll);
    _scrollController.dispose();
    _postUpdatedSubscription?.cancel();
    _profileStatsSubscription?.cancel();
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  void _bindFeedEvents() {
    _postUpdatedSubscription =
        FeedService.postUpdatedStream.listen(_applyUpdatedPost);
    _profileStatsSubscription =
        FeedService.profileStatsChangedStream.listen(_applyProfileStatsChange);
  }

  void _applyUpdatedPost(Post updatedPost) {
    if (!mounted || _post?.id != updatedPost.id) {
      return;
    }

    setState(() {
      _post = updatedPost.copyWith(commentCount: _post?.commentCount);
    });
  }

  void _applyProfileStatsChange(ProfileStatsChange event) {
    final post = _post;
    final nextTheme = event.user?.postcardTheme ?? '';
    final username = event.username.trim().toLowerCase();
    if (!mounted || post == null || username.isEmpty) {
      return;
    }
    if (post.authorUsername.trim().toLowerCase() != username ||
        (post.authorPostcardTheme ?? '') == nextTheme) {
      return;
    }

    setState(() {
      _post = post.copyWith(authorPostcardTheme: nextTheme);
    });
  }

  Future<void> _loadPost() async {
    final loadedPost = await _feedService.loadPost(widget.postId);
    if (!mounted) {
      return;
    }

    if (loadedPost != null && loadedPost.isGhost) {
      Navigator.of(context).pop();
      return;
    }

    final currentPost = _post;
    setState(() {
      if (loadedPost == null) {
        _post = currentPost;
      } else if (currentPost != null && _hasLocalLikeState) {
        _post = loadedPost.copyWith(
          likeCount: currentPost.likeCount,
          likedByMe: currentPost.likedByMe,
        );
      } else {
        _post = loadedPost;
      }
      _isLoadingPost = false;
      _isTextExpanded = false;

      if (_post != null && widget.targetSlideId != null && !_targetSlideOpened) {
        _targetSlideOpened = true;
        final slideIndex = _post!.slides.indexWhere((s) => s.id == widget.targetSlideId);
        if (slideIndex >= 0) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _openImages(slideIndex);
          });
        }
      }
    });
  }

  Future<void> _loadCommentsPreview() async {
    final generation = ++_commentsLoadGeneration;
    setState(() {
      _isLoadingComments = true;
      _isLoadingMoreComments = false;
    });

    try {
      final page = await _feedService.loadComments(
        widget.postId,
        limit: 15,
        sort: _sortParam,
      );
      if (!mounted || generation != _commentsLoadGeneration) {
        return;
      }

      setState(() {
        _comments = page.comments;
        _repliesByComment.clear();
        _repliesHasMore.clear();
        _repliesNextAfterId.clear();
        _expandedReplyThreads.clear();
        _loadingReplyThreads.clear();
        _loadingMoreReplyThreads.clear();
        _nextCommentsBeforeId = page.nextBeforeId;
        _hasMoreComments = page.hasMore;
        _isLoadingMoreComments = false;
        if (_post != null && page.totalCount != _post!.commentCount) {
          _post = _post!.copyWith(commentCount: page.totalCount);
        }
        _isLoadingComments = false;
      });

      _maybeDeliverToTargetComment();
    } catch (_) {
      if (!mounted || generation != _commentsLoadGeneration) {
        return;
      }

      setState(() {
        _isLoadingComments = false;
        _isLoadingMoreComments = false;
      });
    }
  }

  void _handleCommentsScroll() {
    if (!_scrollController.hasClients ||
        _isLoadingComments ||
        _isLoadingMoreComments ||
        !_hasMoreComments) {
      return;
    }

    if (_scrollController.position.extentAfter < 360) {
      _loadMoreComments();
    }
  }

  Future<void> _loadMoreComments() async {
    final beforeId = _nextCommentsBeforeId;
    if (beforeId == null || _isLoadingMoreComments || !_hasMoreComments) {
      return;
    }

    final generation = _commentsLoadGeneration;
    setState(() {
      _isLoadingMoreComments = true;
    });

    try {
      final page = await _feedService.loadComments(
        widget.postId,
        limit: 15,
        beforeId: beforeId,
        sort: _sortParam,
      );
      if (!mounted || generation != _commentsLoadGeneration) {
        return;
      }

      final existingIds = _comments.map((comment) => comment.id).toSet();
      setState(() {
        _comments = [
          ..._comments,
          ...page.comments
              .where((comment) => !existingIds.contains(comment.id)),
        ];
        _nextCommentsBeforeId = page.nextBeforeId;
        _hasMoreComments = page.hasMore;
        _isLoadingMoreComments = false;
        if (_post != null && page.totalCount != _post!.commentCount) {
          _post = _post!.copyWith(commentCount: page.totalCount);
        }
      });
    } catch (_) {
      if (!mounted || generation != _commentsLoadGeneration) {
        return;
      }

      setState(() {
        _isLoadingMoreComments = false;
      });
    }
  }

  void _maybeDeliverToTargetComment() {
    final targetId = widget.targetCommentId;
    if (targetId == null || targetId <= 0 || _targetDeliveryStarted) {
      return;
    }
    _targetDeliveryStarted = true;
    unawaited(_deliverToTargetComment(targetId));
  }

  Future<void> _deliverToTargetComment(int targetId) async {
    const maxPageFetches = 20;
    var fetched = 0;
    while (mounted &&
        !_comments.any((c) => c.id == targetId) &&
        _hasMoreComments &&
        fetched < maxPageFetches) {
      fetched += 1;
      await _loadMoreComments();
    }

    if (!mounted) {
      return;
    }

    var found = _comments.any((c) => c.id == targetId);
    if (!found) {
      found = await _findTargetInReplies(targetId);
    }
    if (!found || !mounted) {
      return;
    }

    await _scrollToCommentKey(targetId);
    if (!mounted) {
      return;
    }

    setState(() {
      _highlightedCommentId = targetId;
    });

    _highlightFadeTimer?.cancel();
    _highlightFadeTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) {
        return;
      }
      setState(() {
        _highlightedCommentId = null;
      });
    });
  }

  Future<bool> _findTargetInReplies(int targetId) async {
    for (final parent in List<PostComment>.from(_comments)) {
      if (!mounted) return false;
      if (parent.replyCount <= 0) continue;
      List<PostComment>? replies = _repliesByComment[parent.id];
      if (replies == null) {
        try {
          replies = await _feedService.loadCommentReplies(parent.id);
        } catch (_) {
          continue;
        }
        if (!mounted) return false;
      }
      if (replies.any((r) => r.id == targetId)) {
        setState(() {
          _repliesByComment[parent.id] = replies!;
          _expandedReplyThreads.add(parent.id);
        });
        return true;
      }
    }
    return false;
  }

  Future<void> _scrollToCommentKey(int commentId) async {
    for (var attempt = 0; attempt < 8; attempt++) {
      if (!mounted) {
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      final context = _commentKeys[commentId]?.currentContext;
      if (context != null) {
        await Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
          alignment: 0.25,
        );
        return;
      }
      if (!_scrollController.hasClients) {
        continue;
      }
      final pos = _scrollController.position;
      final next = (pos.pixels + pos.viewportDimension * 0.85)
          .clamp(0.0, pos.maxScrollExtent);
      if (next <= pos.pixels + 1) {
        return;
      }
      await _scrollController.animateTo(
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _toggleLike() async {
    final post = _post;
    if (post == null || _isLiking) {
      return;
    }

    setState(() {
      _isLiking = true;
      _hasLocalLikeState = true;
      _post = post.copyWith(
        likedByMe: !post.likedByMe,
        likeCount: (post.likeCount + (post.likedByMe ? -1 : 1))
            .clamp(0, 1 << 31)
            .toInt(),
      );
    });

    try {
      final updatedPost = await _feedService.toggleLike(post);
      if (!mounted) {
        return;
      }

      setState(() {
        _post = updatedPost;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _post = post;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLiking = false;
        });
      }
    }
  }

  void _focusCommentComposer() {
    if (!mounted) {
      return;
    }

    if (_activeReplyTarget != null) {
      setState(() {
        _activeReplyTarget = null;
      });
    }

    _commentFocusNode.requestFocus();
  }

  Future<void> _pickGif() async {
    final gif = await showGifPickerModal(context);
    if (gif != null && mounted) {
      setState(() {
        _attachedGifUrl = gif.url;
      });
      _commentFocusNode.requestFocus();
    }
  }

  Future<void> _sendInlineComment() async {
    final post = _post;
    final text = _commentController.text.trim();
    final gif = _attachedGifUrl;
    final activeReplyTarget = _activeReplyTarget;
    if (post == null || (text.isEmpty && gif == null) || _isSendingComment) {
      return;
    }

    final body = gif != null
        ? (text.isNotEmpty ? '$text\n$gif' : gif)
        : text;

    final previousText = _commentController.text;
    final previousGif = _attachedGifUrl;

    setState(() {
      _isSendingComment = true;
      _attachedGifUrl = null;
    });

    try {
      final result = await _feedService.createComment(
        post.id,
        body,
        parentCommentId: activeReplyTarget?.parentCommentId,
        replyToUserId: activeReplyTarget?.replyToUserId,
      );
      if (!mounted) {
        return;
      }

      _commentController.clear();
      _commentFocusNode.unfocus();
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
              return comment.copyWith(replyCount: nextCount);
            }
            return comment;
          }).toList();
        } else {
          _comments = [result.comment, ..._comments];
        }
        _post = post.copyWith(commentCount: result.commentCount);
        _activeReplyTarget = null;
        _isSendingComment = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isSendingComment = false;
        _attachedGifUrl = previousGif;
      });
      if (_commentController.text.isEmpty) {
        _commentController.text = previousText;
      }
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

    _commentFocusNode.requestFocus();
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

    _commentFocusNode.requestFocus();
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

    setState(() {
      _expandedReplyThreads.add(commentId);
    });

    if (_repliesByComment.containsKey(commentId) ||
        _loadingReplyThreads.contains(commentId)) {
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
      setState(() {
        _repliesByComment[commentId] = page.replies;
        _repliesHasMore[commentId] = page.hasMore;
        _repliesNextAfterId[commentId] = page.nextAfterId;
        _comments = _comments
            .map((item) => item.id == commentId
                ? item.copyWith(replyCount: page.totalCount)
                : item)
            .toList();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingReplyThreads.remove(commentId);
        });
      }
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
      setState(() {
        _repliesByComment[commentId] = merged;
        _repliesHasMore[commentId] =
            page.hasMore && merged.length < page.totalCount;
        _repliesNextAfterId[commentId] = page.nextAfterId;
        _comments = _comments
            .map((item) => item.id == commentId
                ? item.copyWith(replyCount: page.totalCount)
                : item)
            .toList();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingMoreReplyThreads.remove(commentId);
        });
      }
    }
  }

  Future<void> _openImages(int index) async {
    final post = _post;
    if (post == null) {
      return;
    }

    if (post.imageUrls.length == 1) {
      final updated = await Navigator.of(context).push<Post>(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              ImageViewerScreen(
            imageUrls: post.imageUrls,
            initialIndex: index,
            post: post,
            currentUser: widget.currentUser,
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
        _applyUpdatedPost(updated);
      }
      return;
    }

    final updated = await Navigator.of(context).push<Post>(
      MaterialPageRoute(
        builder: (_) => VerticalGalleryScreen(
          imageUrls: post.imageUrls,
          initialIndex: index,
          post: post,
          currentUser: widget.currentUser,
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
      _applyUpdatedPost(updated);
    }
  }

  void _openAuthor() {
    final post = _post;
    if (post == null) {
      return;
    }

    final authorUsername = post.authorUsername.trim();
    if (authorUsername.isEmpty) {
      return;
    }

    if (_isCurrentUser(authorUsername)) {
      widget.onOpenCurrentUserProfile?.call();
      Navigator.of(context).maybePop();
      return;
    }

    final onOpenUserProfile = widget.onOpenUserProfile;
    if (onOpenUserProfile != null) {
      onOpenUserProfile(authorUsername);
      Navigator.of(context).maybePop();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: authorUsername),
      ),
    );
  }

  void _openOriginalPost() {
    final originalPost = _post?.originalPost;
    if (originalPost == null) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PostDetailScreen(
          postId: originalPost.id,
          initialPost: originalPost,
          currentUser: widget.currentUser,
          onOpenCurrentUserProfile: widget.onOpenCurrentUserProfile,
          onOpenUserProfile: widget.onOpenUserProfile,
        ),
      ),
    );
  }

  bool _isCurrentUser(String username) {
    final currentUsername =
        widget.currentUser?.username?.trim().toLowerCase() ?? '';
    return currentUsername.isNotEmpty &&
        username.trim().toLowerCase() == currentUsername;
  }

  void _sharePost() {
    final post = _post;
    if (post == null) {
      return;
    }

    SharePostSheet.show(
      context,
      post: post,
      currentUser: widget.currentUser,
    );
  }

  Future<void> _repostPost() async {
    final post = _post;
    if (post == null) {
      return;
    }

    final repostedPost = await Navigator.of(context).push<Post>(
      MaterialPageRoute(
        builder: (_) => RepostPostScreen(
          originalPost: post,
          currentUser: widget.currentUser,
        ),
      ),
    );

    if (!mounted || repostedPost == null) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Post reposted.')),
    );
  }

  Future<void> _bookmarkPost() async {
    final post = _post;
    if (post == null) {
      return;
    }

    // Optimistically update UI
    setState(() {
      _post = post.copyWith(
        bookmarkedByMe: !post.bookmarkedByMe,
      );
    });

    try {
      final updatedPost = await _feedService.toggleBookmark(post);
      if (!mounted) {
        return;
      }

      setState(() {
        _post = updatedPost;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(updatedPost.bookmarkedByMe
              ? 'Added to Bookmarks'
              : 'Removed from Bookmarks'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) {
        return;
      }

      // Rollback on error
      setState(() {
        _post = post;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to bookmark: $e')),
      );
    }
  }

  Future<void> _votePoll(int optionIndex) async {
    final post = _post;
    if (post == null || _isVotingPoll) {
      return;
    }

    setState(() {
      _isVotingPoll = true;
    });

    try {
      final updatedPost = await _feedService.votePoll(post, optionIndex);
      if (!mounted) return;
      setState(() {
        _post = updatedPost;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to vote right now.')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isVotingPoll = false;
        });
      }
    }
  }

  void _copyLinkPreview() {
    final post = _post;
    final preview = post?.resolvedLinkPreview;
    if (preview == null) {
      return;
    }

    if (post != null && post.youtubeVideoId.trim().isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => YouTubePlayerScreen(
            videoId: post.youtubeVideoId.trim(),
            title: preview.title,
            forceWebPlayer: true,
          ),
        ),
      );
      return;
    }

    if (preview.url.trim().isEmpty) {
      return;
    }

    Clipboard.setData(ClipboardData(text: preview.url.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Link copied.')),
    );
  }

  void _changeSortMode(_CommentSortMode mode) {
    if (_sortMode == mode) {
      return;
    }
    setState(() {
      _sortMode = mode;
      _comments = const [];
      _nextCommentsBeforeId = null;
      _hasMoreComments = false;
    });
    _loadCommentsPreview();
  }

  GlobalKey? _keyForComment(int commentId) {
    final targetId = widget.targetCommentId;
    if (targetId == null || targetId != commentId) {
      return null;
    }
    return _commentKeys.putIfAbsent(commentId, () => GlobalKey());
  }

  Future<void> _toggleLikeComment(PostComment comment) async {
    try {
      final updated = await _feedService.toggleCommentLike(comment);
      setState(() {
        if (comment.parentCommentId == null) {
          final idx = _comments.indexWhere((c) => c.id == comment.id);
          if (idx != -1) {
            final list = List<PostComment>.from(_comments);
            list[idx] = updated;
            _comments = list;
          }
        } else {
          final parentId = comment.parentCommentId!;
          final replyList = _repliesByComment[parentId];
          if (replyList != null) {
            final idx = replyList.indexWhere((r) => r.id == comment.id);
            if (idx != -1) {
              final list = List<PostComment>.from(replyList);
              list[idx] = updated;
              _repliesByComment[parentId] = list;
            }
          }
        }
      });
    } catch (_) {}
  }

  Widget _buildSortModeBar(BuildContext context) {
    if (_isLoadingComments || _comments.isEmpty) {
      return const SizedBox.shrink();
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () => _showSortModeSelectionMenu(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _sortMode == _CommentSortMode.relevance
                      ? 'Most Relevant'
                      : 'Newest First',
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFF2F4F7)
                        : const Color(0xFF65676B),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: isDark
                      ? const Color(0xFFB0B3B8)
                      : const Color(0xFF65676B),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showSortModeSelectionMenu(BuildContext context) {
    final isRelevance = _sortMode == _CommentSortMode.relevance;
    final isNewest = _sortMode == _CommentSortMode.newest;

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
            _changeSortMode(_CommentSortMode.relevance);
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
            _changeSortMode(_CommentSortMode.newest);
          },
        ),
      ],
    );
  }

  void _showCommentActionsMenu(PostComment comment,
      {required VoidCallback onReply}) {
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
                  const SnackBar(content: Text('Comment copied to clipboard')),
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
                  const SnackBar(
                    content:
                        Text('No edit history available for this comment.'),
                  ),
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
                setState(() {
                  _comments =
                      _comments.where((c) => c.id != comment.id).toList();
                });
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
                _showReportCommentDialog(comment.id);
              },
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showReportCommentDialog(int commentId) async {
    final reasons = [
      'Spam or misleading',
      'Harassment or hate speech',
      'Inappropriate content',
      'Intellectual property violation',
      'Other'
    ];
    String? selectedReason;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Report Comment'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: reasons.map((reason) {
                    return RadioListTile<String>(
                      title: Text(reason, style: const TextStyle(fontSize: 14)),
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
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Report'),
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

    await _feedService.reportComment(commentId, selectedReason!);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text(
              'Thank you for reporting this comment. We will review it shortly.')),
    );
  }

  String _authorTitle() {
    final post = _post;
    if (post == null) {
      return 'Post';
    }

    final fullName = post.authorFullName.trim();
    if (fullName.isNotEmpty) {
      return fullName;
    }

    return post.authorUsername.trim();
  }

  @override
  Widget build(BuildContext context) {
    final post = _post;
    final sortedComments = _comments;
    final postcardTheme =
        (post?.authorPostcardTheme ?? '').trim().toLowerCase();
    final animatedPostcardUrl = PostcardThemeConfig.resolveUrl(postcardTheme);

    final colorScheme = Theme.of(context).colorScheme;

    return NormalVideoOverlayHost(
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: colorScheme.surface,
          elevation: 0,
          foregroundColor: colorScheme.onSurface,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          centerTitle: true,
          title: Text(
            _authorTitle(),
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          actions: const [
            SizedBox(width: 48),
          ],
        ),
        body: _isLoadingPost && post == null
            ? const PostDetailSkeleton()
            : post == null
                ? const Center(child: Text('Post unavailable.'))
                : CustomScrollView(
                    controller: _scrollController,
                    slivers: [
                      SliverToBoxAdapter(
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(height: 8.h),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  child: GestureDetector(
                                    onTap: _openAuthor,
                                    child: _PostMetaRow(post: post),
                                  ),
                                ),
                                if (post.displayTitle.isNotEmpty) ...[
                                  SizedBox(height: 6.h),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: Text(
                                      post.displayTitle,
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        color: colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                                if (post.isDiscussion &&
                                    post.discussionAbout.trim().isNotEmpty) ...[
                                  SizedBox(height: 4.h),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: Text(
                                      post.discussionAbout.trim(),
                                      style: TextStyle(
                                        fontSize: 14,
                                        height: 1.4,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                                if (post.cleanText.isNotEmpty &&
                                    !(post.isPoll &&
                                        post.cleanText ==
                                            post.pollQuestion.trim())) ...[
                                  SizedBox(height: 6.h),
                                  if (post.hasPostBackground)
                                    Padding(
                                      padding: EdgeInsets.fromLTRB(12, 4.h, 12, 2.h),
                                      child: PostBackgroundCard(
                                        preset: findPostBackgroundPreset(post.postBackground)!,
                                        text: post.cleanText,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    )
                                  else
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16),
                                      child: ExpandablePostText(
                                        text: post.cleanText,
                                        expanded: _isTextExpanded,
                                        onToggle: () {
                                          setState(() {
                                            _isTextExpanded = !_isTextExpanded;
                                          });
                                        },
                                      ),
                                    ),
                                ],
                                if (post.isPoll) ...[
                                  SizedBox(height: 8.h),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: PostPoll(
                                      post: post,
                                      isBusy: _isVotingPoll,
                                      onVote: _votePoll,
                                    ),
                                  ),
                                ],
                                if (post.originalPost != null) ...[
                                  SizedBox(height: 8.h),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16),
                                    child: RepostSourcePreview(
                                      post: post.originalPost!,
                                      onTap: _openOriginalPost,
                                    ),
                                  ),
                                ],
                                if (post.resolvedLinkPreview != null &&
                                    post.imageUrls.isEmpty) ...[
                                  SizedBox(height: 8.h),
                                  if (post.youtubeVideoId.trim().isNotEmpty)
                                    YouTubePreviewCard(
                                      preview: post.resolvedLinkPreview!,
                                      videoId: post.youtubeVideoId.trim(),
                                      author: post.authorFullName.trim().isNotEmpty
                                          ? post.authorFullName.trim()
                                          : post.authorUsername.trim(),
                                      onOpenWebFallback: ({streamUrl}) async =>
                                          _copyLinkPreview(),
                                    )
                                  else
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 16),
                                      child: LinkPreviewCard(
                                        preview: post.resolvedLinkPreview!,
                                        isYouTube: false,
                                        onTap: () async => _copyLinkPreview(),
                                      ),
                                    ),
                                ],
                                if (post.imageUrls.isNotEmpty || post.hasVideo) ...[
                                  SizedBox(height: 8.h),
                                  SensitiveContentWrapper(
                                    isSensitive: post.isSensitive,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        if (post.imageUrls.isNotEmpty) ...[
                                          (post.imageUrls.length > 1 &&
                                                  (post.hasMusicPreview || post.isAlbum))
                                              ? MusicPhotoCarousel(
                                                  post: post,
                                                  activeIndex: _musicCarouselIndex.clamp(0, post.imageUrls.length - 1).toInt(),
                                                  onPageChanged: (index) {
                                                    setState(() {
                                                      _musicCarouselIndex = index;
                                                    });
                                                  },
                                                  onImageTap: _openImages,
                                                )
                                              : PostImageGrid(
                                                  imageUrls: post.imageUrls,
                                                  initialAspectRatios: post.imageAspectRatios,
                                                  postId: post.id,
                                                  onImageTap: _openImages,
                                                ),
                                        ],
                                        if (post.hasVideo) ...[
                                          if (post.imageUrls.isNotEmpty)
                                            SizedBox(height: 8.h),
                                          VideoPreviewCard(
                                            post: post,
                                            autoplayEnabled: true,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                                if (post.isDiscussion &&
                                    post.discussionCoverUrl.trim().isNotEmpty &&
                                    post.discussionCoverSource
                                        .trim()
                                        .isNotEmpty) ...[
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 6, 16, 0),
                                    child: Text(
                                      '📷 ${post.discussionCoverSource.trim()}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontStyle: FontStyle.italic,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                                SizedBox(height: 4.h),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  child: ReactionRow(
                                    post: post,
                                    onLike: _toggleLike,
                                    onComment: _focusCommentComposer,
                                    onRepost: _repostPost,
                                    onShare: _sharePost,
                                    onBookmark: _bookmarkPost,
                                  ),
                                ),
                                SizedBox(height: 6.h),
                                Divider(
                                  height: 0.8,
                                  thickness: 0.8,
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? const Color(0xFF23252A)
                                      : const Color(0xFFE5E7EB),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  child: _buildSortModeBar(context),
                                ),
                                SizedBox(height: 4.h),
                              ],
                            ),
                            if (animatedPostcardUrl != null)
                              Positioned(
                                right: 0,
                                top: 0,
                                height: 36,
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: CachedNetworkImage(
                                      imageUrl: animatedPostcardUrl,
                                      fit: BoxFit.contain,
                                      alignment: Alignment.topRight,
                                      fadeInDuration: Duration.zero,
                                      fadeOutDuration: Duration.zero,
                                      placeholder: (_, __) => const SizedBox(),
                                      errorWidget: (_, __, ___) => const SizedBox(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_isLoadingComments)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
                            child: PostCommentsSkeletonList(),
                          ),
                        )
                      else if (_comments.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
                            child: Text(
                              'No comments yet.',
                              style: TextStyle(
                                color: Color(0xFF6B7280),
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                          sliver: SliverList.separated(
                            itemCount: sortedComments.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 16),
                            itemBuilder: (context, index) {
                              final comment = sortedComments[index];
                              final replies = _repliesByComment[comment.id] ??
                                  const <PostComment>[];
                              final isRepliesExpanded =
                                  _expandedReplyThreads.contains(comment.id);
                              final isLoadingReplies =
                                  _loadingReplyThreads.contains(comment.id);
                              final hasMoreReplies =
                                  _repliesHasMore[comment.id] == true &&
                                      replies.length < comment.replyCount;
                              final isLoadingMoreReplies =
                                  _loadingMoreReplyThreads.contains(comment.id);

                              return PostDetailCommentThreadBlock(
                                comment: comment,
                                replies: replies,
                                isRepliesExpanded: isRepliesExpanded,
                                isLoadingReplies: isLoadingReplies,
                                hasMoreReplies: hasMoreReplies,
                                isLoadingMoreReplies: isLoadingMoreReplies,
                                onLike: () => _toggleLikeComment(comment),
                                onLikeReply: _toggleLikeComment,
                                onReply: () => _startReply(comment),
                                onToggleReplies: comment.replyCount > 0 ||
                                        replies.isNotEmpty
                                    ? () => _toggleReplies(comment)
                                    : null,
                                onLoadMoreReplies: hasMoreReplies
                                    ? () => _loadMoreReplies(comment)
                                    : null,
                                onReplyToReply: (reply) =>
                                    _startReplyToReply(comment, reply),
                                onLongPressComment: (c) => _showCommentActionsMenu(
                                  c,
                                  onReply: () => _startReply(c),
                                ),
                                commentKey: _keyForComment(comment.id),
                                replyKeyResolver: _keyForComment,
                                highlightedCommentId: _highlightedCommentId,
                              );
                            },
                          ),
                        ),
                      if (_isLoadingMoreComments)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
                            child: PostCommentSkeleton(compact: true),
                          ),
                        ),
                    ],
                  ),
        bottomNavigationBar: post == null
            ? null
            : PostDetailComposerBar(
                controller: _commentController,
                focusNode: _commentFocusNode,
                isSending: _isSendingComment,
                onSend: _sendInlineComment,
                onPickGif: _pickGif,
                onClearReplyTarget: _clearReplyTarget,
                onClearGif: () => setState(() => _attachedGifUrl = null),
                replyTargetName: _activeReplyTarget?.displayName,
                attachedGifUrl: _attachedGifUrl,
              ),
      ),
    );
  }
}

class _PostMetaRow extends StatelessWidget {
  const _PostMetaRow({required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        UserAvatarWithFrame(
          avatarUrl: post.authorAvatarUrl,
          initials: post.authorInitials,
          radius: 18,
          isAdmin: post.authorIsAdmin,
          framePath: post.authorAvatarFrame,
          preserveLayoutFootprint: true,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: SpecialNameText(
                      username: post.authorUsername,
                      displayName: post.authorFullName,
                      style: KatsText.postAuthor(context),
                    ),
                  ),
                  if (post.authorIsVerified) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.verified,
                      size: 16,
                      color: Color(0xFF1D9BF0),
                    ),
                  ],
                ],
              ),
              if (post.withUsers.isNotEmpty) ...[
                const SizedBox(height: 3),
                PostWithUsersLine(
                  users: post.withUsers,
                  style: KatsText.withUsers(context),
                  linkStyle: KatsText.withUsersLink(context),
                  onUserTap: (username) => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => UserProfileScreen(username: username),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 3),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      _formatTimestamp(post.createdAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KatsText.timestamp(context),
                    ),
                  ),
                  if (post.privacyLabel.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '·',
                        style: KatsText.timestamp(context),
                      ),
                    ),
                    Icon(
                      _getPrivacyIcon(post.visibility),
                      color: const Color(0xFF6B7280),
                      size: 13,
                    ),
                  ],
                  if (post.originalPost != null) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '·',
                        style: TextStyle(
                          color: Color(0xFF6B7280),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    CustomIcons.repost(size: 12, color: Color(0xFF6B7280)),
                    const SizedBox(width: 4),
                    Flexible(
                    child: SpecialNameText(
                      username: post.originalPost!.authorUsername,
                      displayName: post.originalPost!.authorFullName,
                      style: const TextStyle(
                        color: Color(0xFF6B7280),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    ),
                    if (post.originalPost!.authorIsVerified) ...[
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.verified,
                        color: Color(0xFF1D9BF0),
                        size: 13,
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatTimestamp(DateTime? createdAt) {
    if (createdAt == null) {
      return 'Now';
    }

    final diff = DateTime.now().difference(createdAt.toLocal());
    if (diff.inMinutes < 1) {
      return 'Now';
    }
    if (diff.inHours < 1) {
      return '${diff.inMinutes}m';
    }
    if (diff.inDays < 1) {
      return '${diff.inHours}h';
    }
    if (diff.inDays < 7) {
      return '${diff.inDays}d';
    }

    const monthNames = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final month = monthNames[createdAt.month - 1];
    return '$month ${createdAt.day}, ${createdAt.year}';
  }
}


class _ReplyTarget {
  const _ReplyTarget({
    required this.parentCommentId,
    required this.replyToUserId,
    required this.displayName,
  });

  final int parentCommentId;
  final String? replyToUserId;
  final String displayName;
}

IconData _getPrivacyIcon(String visibility) {
  switch (visibility) {
    case 'friends':
      return Icons.people_alt_rounded;
    case 'only_me':
      return Icons.lock_rounded;
    default:
      return Icons.public_rounded;
  }
}

