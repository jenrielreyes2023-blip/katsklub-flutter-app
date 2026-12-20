import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../models/post_comment.dart';
import '../screens/user_profile_screen.dart';
import '../theme/app_text_styles.dart';
import '../utils/emoji_presentation.dart';
import 'comment_content.dart';
import 'custom_icons.dart';
import 'mention_autocomplete.dart';
import 'special_name_text.dart';
import 'user_avatar_with_frame.dart';

/// Isolated comment composer bar that owns its own `MediaQuery.viewInsetsOf`
/// dependency so keyboard open/close animations never rebuild the parent
/// `PostDetailScreen` scroll view or media widgets.
class PostDetailComposerBar extends StatelessWidget {
  const PostDetailComposerBar({
    required this.controller,
    required this.focusNode,
    required this.isSending,
    required this.onSend,
    required this.onPickGif,
    required this.onClearReplyTarget,
    required this.onClearGif,
    this.replyTargetName,
    this.attachedGifUrl,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isSending;
  final VoidCallback onSend;
  final VoidCallback onPickGif;
  final VoidCallback onClearReplyTarget;
  final VoidCallback onClearGif;
  final String? replyTargetName;
  final String? attachedGifUrl;

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: SafeArea(
        top: false,
        bottom: keyboardInset <= 0,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              top: BorderSide(
                color: isDark
                    ? const Color(0xFF23252A)
                    : const Color(0xFFE5E7EB),
                width: 0.8,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (replyTargetName != null)
                  _ReplyingToBar(
                    name: replyTargetName!,
                    onClose: onClearReplyTarget,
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
                              memCacheHeight:
                                  (96.h * 2).round().clamp(100, 250),
                              fit: BoxFit.cover,
                              fadeInDuration: const Duration(milliseconds: 120),
                              placeholder: (_, __) => Container(
                                height: 96.h,
                                width: 140.w,
                                color:
                                    isDark ? Colors.white10 : Colors.black12,
                              ),
                              errorWidget: (_, __, ___) => Container(
                                height: 96.h,
                                width: 140.w,
                                color: Colors.red.withValues(alpha: 0.1),
                                child: const Icon(Icons.broken_image_rounded,
                                    size: 20),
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
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => onSend(),
                            inputFormatters: [EmojiPresentationFormatter()],
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            decoration: InputDecoration(
                              hintText: replyTargetName == null
                                  ? 'Add a comment...'
                                  : 'Reply to $replyTargetName...',
                              hintStyle: const TextStyle(
                                color: Color(0xFF9CA3AF),
                              ),
                              filled: true,
                              fillColor: isDark
                                  ? const Color(0xFF222429)
                                  : const Color(0xFFF3F4F6),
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
                                borderRadius: BorderRadius.circular(999),
                                borderSide: BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(999),
                                borderSide: const BorderSide(
                                  color: Color(0xFFD1D5DB),
                                ),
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
                    const SizedBox(width: 10),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: controller,
                      builder: (context, val, _) {
                        final canSend = !isSending &&
                            (val.text.trim().isNotEmpty ||
                                attachedGifUrl != null);
                        return SizedBox(
                          height: 42,
                          child: FilledButton(
                            onPressed: canSend ? onSend : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFFF7A45),
                              disabledBackgroundColor: isDark
                                  ? const Color(0xFF222429)
                                  : const Color(0xFFD1D5DB),
                              disabledForegroundColor: isDark
                                  ? const Color(0xFF6B7280)
                                  : const Color(0xFF9CA3AF),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            child: isSending
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Send',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PostDetailCommentThreadBlock extends StatelessWidget {
  const PostDetailCommentThreadBlock({
    required this.comment,
    required this.replies,
    required this.isRepliesExpanded,
    required this.isLoadingReplies,
    this.hasMoreReplies = false,
    this.isLoadingMoreReplies = false,
    required this.onLike,
    required this.onLikeReply,
    required this.onReply,
    required this.onReplyToReply,
    required this.onLongPressComment,
    this.onToggleReplies,
    this.onLoadMoreReplies,
    this.commentKey,
    this.replyKeyResolver,
    this.highlightedCommentId,
    super.key,
  });

  final PostComment comment;
  final List<PostComment> replies;
  final bool isRepliesExpanded;
  final bool isLoadingReplies;
  final bool hasMoreReplies;
  final bool isLoadingMoreReplies;
  final VoidCallback onLike;
  final ValueChanged<PostComment> onLikeReply;
  final VoidCallback onReply;
  final ValueChanged<PostComment> onReplyToReply;
  final ValueChanged<PostComment> onLongPressComment;
  final VoidCallback? onToggleReplies;
  final VoidCallback? onLoadMoreReplies;
  final GlobalKey? commentKey;
  final GlobalKey? Function(int id)? replyKeyResolver;
  final int? highlightedCommentId;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CommentHighlightFrame(
            key: commentKey,
            isHighlighted: highlightedCommentId == comment.id,
            child: _InlineCommentRow(
              comment: comment,
              onLike: onLike,
              onReply: onReply,
              onLongPress: () => onLongPressComment(comment),
            ),
          ),
          if (comment.replyCount > 0 || replies.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 42),
              child: GestureDetector(
                onTap: onToggleReplies,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 24,
                      height: 1.5,
                      color: const Color(0xFFD1D5DB),
                      margin: const EdgeInsets.only(right: 8),
                    ),
                    Text(
                      isLoadingReplies
                          ? 'Loading replies...'
                          : isRepliesExpanded
                              ? 'Hide replies'
                              : 'View ${comment.replyCount} ${comment.replyCount == 1 ? 'reply' : 'replies'}',
                      style: KatsText.viewReplies(context,
                              isLoading: isLoadingReplies)
                          .copyWith(fontSize: 10.sp),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (isRepliesExpanded && replies.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 42),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final reply in replies)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _CommentHighlightFrame(
                        key: replyKeyResolver?.call(reply.id),
                        isHighlighted: highlightedCommentId == reply.id,
                        child: _InlineCommentRow(
                          comment: reply,
                          onLike: () => onLikeReply(reply),
                          onReply: () => onReplyToReply(reply),
                          onLongPress: () => onLongPressComment(reply),
                        ),
                      ),
                    ),
                  if (hasMoreReplies || isLoadingMoreReplies)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GestureDetector(
                        onTap: isLoadingMoreReplies ? null : onLoadMoreReplies,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 24,
                              height: 1.5,
                              color: const Color(0xFFD1D5DB),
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
        ],
      ),
    );
  }
}

class _InlineCommentRow extends StatelessWidget {
  const _InlineCommentRow({
    required this.comment,
    required this.onLike,
    required this.onReply,
    required this.onLongPress,
  });

  static const String _authorPenSvg =
      '<svg width="800" height="800" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M3 21h4.75L19.81 8.94003c.43-.43.43-1.12.0-1.55l-3.2-3.2c-.43-.43-1.12-.43-1.55.0L3 16.25V21z" stroke="#2563EB" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/><path opacity=".4" d="M13.5 5.5l5 5" stroke="#2563EB" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  final PostComment comment;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback onLongPress;

  void _openMention(BuildContext context, String username) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: username),
      ),
    );
  }

  void _openAuthor(BuildContext context) {
    final username = comment.authorUsername.trim();
    if (username.isEmpty) return;
    Navigator.of(context).push(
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

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UserAvatarWithFrame(
          avatarUrl: comment.authorAvatarUrl,
          initials: comment.authorInitials,
          radius: 16,
          isAdmin: comment.authorIsAdmin,
          framePath: comment.authorAvatarFrame,
          preserveLayoutFootprint: true,
          onTap: () => _openAuthor(context),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onLongPress: onLongPress,
                child: _CommentMessageBlock(
                  comment: comment,
                  authorPenSvg: _authorPenSvg,
                  onMentionTap: (username) => _openMention(context, username),
                  onAuthorTap: () => _openAuthor(context),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  if (comment.timeAgo.isNotEmpty)
                    Text(
                      comment.timeAgo,
                      style: TextStyle(
                        color: const Color(0xFF6B7280),
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w500,
                        height: 1.33,
                      ),
                    ),
                  const SizedBox(width: 14),
                  GestureDetector(
                    onTap: onReply,
                    child: Text(
                      'Reply',
                      style: TextStyle(
                        color: const Color(0xFF6B7280),
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w500,
                        height: 1.33,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _CommentLikeButton(
          comment: comment,
          onLike: onLike,
        ),
      ],
    );
  }
}

class _CommentHighlightFrame extends StatelessWidget {
  const _CommentHighlightFrame({
    required this.isHighlighted,
    required this.child,
    super.key,
  });

  final bool isHighlighted;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: isHighlighted
            ? (Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF451A03)
                : const Color(0xFFFEF3C7))
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: child,
    );
  }
}

/// Stateful so its [TapGestureRecognizer] is reused across rebuilds and
/// properly disposed instead of leaking on every build.
class _CommentMessageBlock extends StatefulWidget {
  const _CommentMessageBlock({
    required this.comment,
    required this.authorPenSvg,
    required this.onMentionTap,
    required this.onAuthorTap,
  });

  final PostComment comment;
  final String authorPenSvg;
  final ValueChanged<String> onMentionTap;
  final VoidCallback onAuthorTap;

  @override
  State<_CommentMessageBlock> createState() => _CommentMessageBlockState();
}

class _CommentMessageBlockState extends State<_CommentMessageBlock> {
  TapGestureRecognizer? _replyTapRecognizer;

  void _syncReplyRecognizer() {
    final replyToUsername = (widget.comment.replyToUsername ?? '').trim();
    if (replyToUsername.isEmpty) {
      _replyTapRecognizer?.dispose();
      _replyTapRecognizer = null;
      return;
    }
    _replyTapRecognizer ??= TapGestureRecognizer();
    _replyTapRecognizer!.onTap = () => widget.onMentionTap(replyToUsername);
  }

  @override
  void initState() {
    super.initState();
    _syncReplyRecognizer();
  }

  @override
  void didUpdateWidget(covariant _CommentMessageBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.comment.replyToUsername != widget.comment.replyToUsername) {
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
    final comment = widget.comment;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final replyToName = (comment.replyToFullName ?? '').trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onAuthorTap,
                child: SpecialNameText(
                  username: comment.authorUsername,
                  displayName: comment.displayName,
                  style: KatsText.commentAuthor(context),
                  isAdmin: comment.authorIsAdmin,
                  isAuthor: comment.authorIsAuthor,
                ),
              ),
            ),
            if (comment.authorIsAuthor) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 3,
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
                      widget.authorPenSvg,
                      width: 11,
                      height: 11,
                      colorFilter: ColorFilter.mode(
                        isDark
                            ? const Color(0xFF93C5FD)
                            : const Color(0xFF2563EB),
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Author',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFF93C5FD)
                            : const Color(0xFF2563EB),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 5),
        CommentContent(
          text: comment.body,
          style: KatsText.commentBody(context),
          onHashtagTap: (_) {},
          onMentionTap: widget.onMentionTap,
          prefixSpans: [
            if (replyToName.isNotEmpty)
              TextSpan(
                text: '$replyToName ',
                style: TextStyle(
                  color: isDark
                      ? const Color(0xFF60A5FA)
                      : const Color(0xFF2563EB),
                  fontWeight: FontWeight.w500,
                ),
                recognizer: _replyTapRecognizer,
              ),
          ],
        ),
      ],
    );
  }
}

class _ReplyingToBar extends StatelessWidget {
  const _ReplyingToBar({
    required this.name,
    required this.onClose,
  });

  final String name;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Replying to $name',
              style: TextStyle(
                color: const Color(0xFF6B7280),
                fontSize: 12.sp,
                fontWeight: FontWeight.w400,
                height: 1.33,
              ),
            ),
          ),
          GestureDetector(
            onTap: onClose,
            child: Text(
              'Cancel',
              style: TextStyle(
                color: const Color(0xFF6B7280),
                fontSize: 12.sp,
                fontWeight: FontWeight.w500,
                height: 1.33,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentLikeButton extends StatelessWidget {
  const _CommentLikeButton({
    required this.comment,
    required this.onLike,
  });

  final PostComment comment;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final isLiked = comment.likedByMe;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 12),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onLike,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(4),
            child: Icon(
              isLiked ? Icons.favorite : Icons.favorite_border,
              size: 15,
              color: isLiked ? Colors.redAccent : const Color(0xFF8E8E93),
            ),
          ),
        ),
        if (comment.likeCount > 0) ...[
          const SizedBox(height: 2),
          Text(
            '${comment.likeCount}',
            style: TextStyle(
              color: const Color(0xFF8E8E93),
              fontSize: 10.sp,
              fontWeight: FontWeight.w400,
              height: 1.33,
            ),
          ),
        ],
      ],
    );
  }
}
