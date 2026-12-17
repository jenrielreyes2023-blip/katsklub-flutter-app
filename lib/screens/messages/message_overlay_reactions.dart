import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../services/auth_service.dart';
import '../../services/conversation_theme.dart';
import '../../services/feed_service.dart';
import '../../utils/emoji_presentation.dart';
import '../../widgets/animated_emoji_bubble.dart';
import '../../widgets/emoji_effect_overlay.dart';
import 'message_bubble.dart';

class ChatThreadScope extends InheritedWidget {
  const ChatThreadScope({
    super.key,
    required this.allowReactionsModal,
    required this.onShowReactionsModal,
    required this.consumePendingReactionEffect,
    required super.child,
  });

  final bool allowReactionsModal;
  final void Function(DirectMessage message, {String? initialEmoji})
      onShowReactionsModal;
  final bool Function(int messageId, String emoji) consumePendingReactionEffect;

  static ChatThreadScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ChatThreadScope>();
  }

  @override
  bool updateShouldNotify(ChatThreadScope oldWidget) =>
      oldWidget.allowReactionsModal != allowReactionsModal;
}

class MessengerOverlayContent extends StatefulWidget {
  const MessengerOverlayContent({
    required this.message,
    required this.bubbleOffset,
    required this.bubbleSize,
    required this.previous,
    required this.next,
    required this.isLastOwn,
    required this.seenByOther,
    required this.theme,
    required this.onDismiss,
    required this.onSelectReaction,
    required this.onReply,
    required this.onCopy,
    required this.onForward,
    required this.onTranslate,
    this.onEdit,
    required this.onUnsend,
  });

  final DirectMessage message;
  final Offset bubbleOffset;
  final Size bubbleSize;
  final DirectMessage? previous;
  final DirectMessage? next;
  final bool isLastOwn;
  final bool seenByOther;
  final ConversationTheme theme;
  final VoidCallback onDismiss;
  final ValueChanged<String> onSelectReaction;
  final VoidCallback onReply;
  final VoidCallback? onCopy;
  final VoidCallback onForward;
  final VoidCallback onTranslate;
  final VoidCallback? onEdit;
  final VoidCallback? onUnsend;

  @override
  State<MessengerOverlayContent> createState() => _MessengerOverlayContentState();
}

class _MessengerOverlayContentState extends State<MessengerOverlayContent>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  late Animation<double> _slideAnimation;
  bool _showMoreReactions = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOut,
    );

    _scaleAnimation = Tween<double>(begin: 0.92, end: 1.04).animate(
      CurvedAnimation(
        parent: _animController,
        curve: Curves.easeOutBack,
      ),
    );

    _slideAnimation = Tween<double>(begin: 12.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _animController,
        curve: Curves.easeOutCubic,
      ),
    );

    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  bool _isDismissing = false;

  void _dismissWithAction(VoidCallback action) async {
    if (_isDismissing) return;
    _isDismissing = true;
    await _animController.reverse();
    if (!mounted) return;
    widget.onDismiss();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.of(context).size;
    final padding = MediaQuery.of(context).padding;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cardBg = isDark ? const Color(0xFF242526) : Colors.white;
    final onSurfaceColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF050505);

    final overlayBorder = Border.all(
      color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
      width: 1,
    );

    final overlayShadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.15),
        blurRadius: 20,
        spreadRadius: 0,
        offset: const Offset(0, 8),
      ),
    ];

    final spaceAbove = widget.bubbleOffset.dy - padding.top;
    final spaceBelow = screenSize.height - (widget.bubbleOffset.dy + widget.bubbleSize.height) - padding.bottom;

    // Reactions Pill Dimensions
    const reactionBarHeight = 48.0;
    final reactionBarWidth =
        (screenSize.width - 24.0).clamp(240.0, 292.0).toDouble();

    // Action Sheet Dimensions
    const actionSheetWidth = 185.0;
    int itemCount = 3; // Reply, Forward, Translate
    if (widget.onCopy != null) itemCount++;
    if (widget.onEdit != null) itemCount++;
    if (widget.onUnsend != null) itemCount++;
    final actionSheetHeight = (itemCount * 38.0) + 12.0;

    // Positioning Logic
    bool placeReactionsAbove = spaceAbove >= (reactionBarHeight + 10.0);
    if (!placeReactionsAbove && spaceBelow < (actionSheetHeight + reactionBarHeight + 16.0)) {
      placeReactionsAbove = true;
    }

    // Reaction Bar Y
    double reactionBarY;
    if (placeReactionsAbove) {
      reactionBarY = widget.bubbleOffset.dy - reactionBarHeight - 8.0;
    } else {
      reactionBarY = widget.bubbleOffset.dy + widget.bubbleSize.height + 8.0;
    }
    reactionBarY = reactionBarY.clamp(padding.top + 6.0, screenSize.height - padding.bottom - reactionBarHeight - 6.0);

    // Action Sheet Y
    double actionSheetY;
    if (placeReactionsAbove) {
      if (spaceBelow >= (actionSheetHeight + 10.0)) {
        actionSheetY = widget.bubbleOffset.dy + widget.bubbleSize.height + 8.0;
      } else {
        actionSheetY = reactionBarY - actionSheetHeight - 6.0;
      }
    } else {
      actionSheetY = reactionBarY + reactionBarHeight + 6.0;
    }
    actionSheetY = actionSheetY.clamp(padding.top + 6.0, screenSize.height - padding.bottom - actionSheetHeight - 6.0);

    // X Alignment based on sentByMe
    double reactionBarX;
    double actionSheetX;

    if (widget.message.sentByMe) {
      reactionBarX = (widget.bubbleOffset.dx + widget.bubbleSize.width - reactionBarWidth).clamp(12.0, screenSize.width - reactionBarWidth - 12.0);
      actionSheetX = (widget.bubbleOffset.dx + widget.bubbleSize.width - actionSheetWidth).clamp(12.0, screenSize.width - actionSheetWidth - 12.0);
    } else {
      reactionBarX = widget.bubbleOffset.dx.clamp(12.0, screenSize.width - reactionBarWidth - 12.0);
      actionSheetX = widget.bubbleOffset.dx.clamp(12.0, screenSize.width - actionSheetWidth - 12.0);
    }

    const quickEmojis = kQuickReactionEmojis;
    const dropdownHeight = 216.0;
    final spaceBelowBar =
        screenSize.height - padding.bottom - (reactionBarY + reactionBarHeight) - 10.0;
    final double dropdownY = spaceBelowBar >= dropdownHeight
        ? reactionBarY + reactionBarHeight + 8.0
        : (reactionBarY - dropdownHeight - 8.0)
            .clamp(padding.top + 6.0, screenSize.height - padding.bottom - dropdownHeight - 6.0);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _dismissWithAction(() {});
        }
      },
      child: Material(
        color: Colors.transparent,
        child: Stack(
          children: [
            // 1. Semi-transparent backdrop overlay with Fade
            FadeTransition(
              opacity: _fadeAnimation,
              child: GestureDetector(
                onTap: () => _dismissWithAction(() {}),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: screenSize.width,
                  height: screenSize.height,
                  color: isDark ? const Color(0x99000000) : const Color(0x66000000),
                ),
              ),
            ),

            // 2. Scaled Original Message Bubble at its exact screen position
            Positioned(
              left: widget.bubbleOffset.dx,
              top: widget.bubbleOffset.dy,
              width: widget.bubbleSize.width,
              height: widget.bubbleSize.height,
              child: AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  return Transform.scale(
                    scale: _scaleAnimation.value,
                    child: child,
                  );
                },
                child: IgnorePointer(
                  child: MessageBubble(
                    message: widget.message,
                    previous: widget.previous,
                    next: widget.next,
                    isLastOwn: widget.isLastOwn,
                    seenByOther: widget.seenByOther,
                    theme: widget.theme,
                  ),
                ),
              ),
            ),

            // 3. Floating Reaction Bar Pill
            Positioned(
              left: reactionBarX,
              top: reactionBarY,
              width: reactionBarWidth,
              height: reactionBarHeight,
              child: AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, _slideAnimation.value * (placeReactionsAbove ? -1 : 1)),
                    child: FadeTransition(
                      opacity: _fadeAnimation,
                      child: Transform.scale(
                        scale: _scaleAnimation.value,
                        child: child,
                      ),
                    ),
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                    border: overlayBorder,
                    boxShadow: overlayShadow,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      ...quickEmojis.map((emoji) {
                        final isSelected = widget.message.myReaction == emoji;
                        return _EmojiReactionButton(
                          emoji: emoji,
                          isSelected: isSelected,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _dismissWithAction(() {
                              widget.onSelectReaction(emoji);
                            });
                          },
                        );
                      }),
                      GestureDetector(
                        key: const Key('reaction_more_dropdown_btn'),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _showMoreReactions = !_showMoreReactions;
                          });
                        },
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.black.withValues(alpha: 0.06),
                            shape: BoxShape.circle,
                          ),
                          child: AnimatedRotation(
                            turns: _showMoreReactions ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 20,
                              color: onSurfaceColor,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 3b. Expandable Animated Emoji Reaction Dropdown
            if (_showMoreReactions)
              Positioned(
                left: reactionBarX,
                top: dropdownY,
                width: reactionBarWidth,
                height: dropdownHeight,
                child: Container(
                  key: const Key('reaction_more_dropdown_panel'),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: overlayBorder,
                    boxShadow: overlayShadow,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: GridView.builder(
                      padding: const EdgeInsets.all(8),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 6,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 4,
                      ),
                      itemCount: kExtendedReactionEmojis.length,
                      itemBuilder: (context, index) {
                        final emoji = kExtendedReactionEmojis[index];
                        final isSelected = widget.message.myReaction == emoji;
                        return _EmojiReactionButton(
                          emoji: emoji,
                          isSelected: isSelected,
                          size: 26,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _dismissWithAction(() {
                              widget.onSelectReaction(emoji);
                            });
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),

            // 4. Separate Floating Action Sheet Card
            if (!_showMoreReactions)
            Positioned(
              left: actionSheetX,
              top: actionSheetY,
              width: actionSheetWidth,
              child: AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(0, _slideAnimation.value * (placeReactionsAbove ? 1 : -1)),
                    child: FadeTransition(
                      opacity: _fadeAnimation,
                      child: Transform.scale(
                        scale: _scaleAnimation.value,
                        child: child,
                      ),
                    ),
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: overlayBorder,
                    boxShadow: overlayShadow,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _OverlayActionTile(
                          icon: Icons.reply_rounded,
                          title: 'Reply',
                          textColor: onSurfaceColor,
                          iconColor: onSurfaceColor,
                          onTap: () => _dismissWithAction(widget.onReply),
                        ),
                        if (widget.onCopy != null) ...[
                          _OverlayTileDivider(isDark: isDark),
                          _OverlayActionTile(
                            icon: Icons.copy_rounded,
                            title: 'Copy',
                            textColor: onSurfaceColor,
                            iconColor: onSurfaceColor,
                            onTap: () => _dismissWithAction(widget.onCopy!),
                          ),
                        ],
                        _OverlayTileDivider(isDark: isDark),
                        _OverlayActionTile(
                          icon: Icons.shortcut_rounded,
                          title: 'Forward',
                          textColor: onSurfaceColor,
                          iconColor: onSurfaceColor,
                          onTap: () => _dismissWithAction(widget.onForward),
                        ),
                        _OverlayTileDivider(isDark: isDark),
                        _OverlayActionTile(
                          icon: Icons.translate_rounded,
                          title: 'Translate',
                          textColor: onSurfaceColor,
                          iconColor: onSurfaceColor,
                          onTap: () => _dismissWithAction(widget.onTranslate),
                        ),
                        if (widget.onEdit != null) ...[
                          _OverlayTileDivider(isDark: isDark),
                          _OverlayActionTile(
                            icon: Icons.edit_outlined,
                            title: 'Edit',
                            textColor: onSurfaceColor,
                            iconColor: onSurfaceColor,
                            onTap: () => _dismissWithAction(widget.onEdit!),
                          ),
                        ],
                        if (widget.onUnsend != null) ...[
                          _OverlayTileDivider(isDark: isDark),
                          _OverlayActionTile(
                            icon: Icons.delete_outline_rounded,
                            title: 'Unsend',
                            textColor: Colors.redAccent,
                            iconColor: Colors.redAccent,
                            onTap: () => _dismissWithAction(widget.onUnsend!),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmojiReactionButton extends StatefulWidget {
  const _EmojiReactionButton({
    required this.emoji,
    required this.isSelected,
    required this.onTap,
    this.size = 28.0,
  });

  final String emoji;
  final bool isSelected;
  final VoidCallback onTap;
  final double size;

  @override
  State<_EmojiReactionButton> createState() => _EmojiReactionButtonState();
}

class _EmojiReactionButtonState extends State<_EmojiReactionButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isPressed ? 1.28 : (widget.isSelected ? 1.12 : 1.0),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? (Theme.of(context).brightness == Brightness.dark
                    ? Colors.white.withValues(alpha: 0.15)
                    : Colors.black.withValues(alpha: 0.08))
                : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Center(
              child: Text(
                ensureEmojiPresentation(widget.emoji),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: widget.size * 0.78,
                  height: 1.05,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverlayActionTile extends StatelessWidget {
  const _OverlayActionTile({
    required this.icon,
    required this.title,
    required this.textColor,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final Color textColor;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
        child: Row(
          children: [
            Icon(icon, size: 17, color: iconColor),
            SizedBox(width: 10),
            Text(
              title,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 13.sp,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverlayTileDivider extends StatelessWidget {
  const _OverlayTileDivider({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.6,
      color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
    );
  }
}

class MessageReactionBadges extends StatelessWidget {
  const MessageReactionBadges({
    required this.message,
    required this.sentByMe,
  });

  final DirectMessage message;
  final bool sentByMe;

  @override
  Widget build(BuildContext context) {
    final summary = message.reactionSummary;
    final myReaction = message.myReaction;

    if (summary.isEmpty && (myReaction == null || myReaction.isEmpty)) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final chipBg = isDark ? const Color(0xFF242526) : Colors.white;
    final textColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF050505);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.black.withValues(alpha: 0.08);

    List<ReactionSummary> items = List<ReactionSummary>.from(summary);
    if (items.isEmpty && myReaction != null && myReaction.isNotEmpty) {
      items.add(ReactionSummary(emoji: myReaction, count: 1));
    }

    // Sorting: 1. Highest count descending, 2. My reaction first, 3. Emoji string order
    items.sort((a, b) {
      final countCompare = b.count.compareTo(a.count);
      if (countCompare != 0) return countCompare;
      final aMine = a.emoji == myReaction;
      final bMine = b.emoji == myReaction;
      if (aMine && !bMine) return -1;
      if (!aMine && bMine) return 1;
      return a.emoji.compareTo(b.emoji);
    });

    const maxVisible = 3;
    final showOverflow = items.length > maxVisible;
    final visibleItems = showOverflow ? items.take(maxVisible).toList() : items;
    final overflowCount = items.length - maxVisible;

    return Transform.translate(
      offset: const Offset(0, -7),
      child: Padding(
        padding: EdgeInsets.only(
          left: sentByMe ? 0 : 8,
          right: sentByMe ? 8 : 0,
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: Wrap(
            spacing: -3,
            runSpacing: 3,
            clipBehavior: Clip.none,
            alignment: sentByMe ? WrapAlignment.end : WrapAlignment.start,
            children: [
              ...visibleItems.map((s) {
                final isMyReactionEmoji = myReaction == s.emoji;
                return _MessengerReactionChip(
                  key: ValueKey('chip_${message.id}_${s.emoji}'),
                  messageId: message.id,
                  emoji: s.emoji,
                  count: s.count,
                  isMyReaction: isMyReactionEmoji,
                  isDark: isDark,
                  chipBg: chipBg,
                  textColor: textColor,
                  borderColor: borderColor,
                  onTap: () {
                    final scope = ChatThreadScope.maybeOf(context);
                    if (scope != null && scope.allowReactionsModal) {
                      HapticFeedback.lightImpact();
                      scope.onShowReactionsModal(message, initialEmoji: s.emoji);
                    }
                  },
                );
              }),
              if (showOverflow)
                _MessengerReactionChip(
                  key: ValueKey('chip_${message.id}_plus_$overflowCount'),
                  messageId: message.id,
                  emoji: '+$overflowCount',
                  count: 0,
                  isMyReaction: false,
                  isDark: isDark,
                  chipBg: chipBg,
                  textColor: textColor,
                  borderColor: borderColor,
                  onTap: () {
                    final scope = ChatThreadScope.maybeOf(context);
                    if (scope != null && scope.allowReactionsModal) {
                      HapticFeedback.lightImpact();
                      scope.onShowReactionsModal(message, initialEmoji: 'All');
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessengerReactionChip extends StatefulWidget {
  const _MessengerReactionChip({
    super.key,
    required this.messageId,
    required this.emoji,
    required this.count,
    required this.isMyReaction,
    required this.isDark,
    required this.chipBg,
    required this.textColor,
    required this.borderColor,
    required this.onTap,
  });

  final int messageId;
  final String emoji;
  final int count;
  final bool isMyReaction;
  final bool isDark;
  final Color chipBg;
  final Color textColor;
  final Color borderColor;
  final VoidCallback onTap;

  @override
  State<_MessengerReactionChip> createState() => _MessengerReactionChipState();
}

class _MessengerReactionChipState extends State<_MessengerReactionChip> {
  bool _isPressed = false;
  int _playTrigger = 0;

  @override
  void initState() {
    super.initState();
    _maybePlayReactionEffect();
  }

  @override
  void didUpdateWidget(covariant _MessengerReactionChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybePlayReactionEffect();
  }

  void _playPillEffect() {
    if (!mounted || widget.emoji.startsWith('+')) return;
    setState(() => _playTrigger++);
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final pillCenter = box.localToGlobal(
      Offset(box.size.width / 2, box.size.height / 2),
    );
    unawaited(
      EmojiEffectOverlay.play(
        context,
        widget.emoji,
        anchor: pillCenter,
        maxSize: 96.0,
      ),
    );
  }

  void _maybePlayReactionEffect() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = ChatThreadScope.maybeOf(context);
      if (scope == null) return;
      if (!scope.consumePendingReactionEffect(
        widget.messageId,
        widget.emoji,
      )) {
        return;
      }
      _playPillEffect();
    });
  }

  @override
  Widget build(BuildContext context) {
    final chipBgColor = widget.isMyReaction
        ? (widget.isDark ? const Color(0xFF3A3B3C) : const Color(0xFFE4E6EB))
        : widget.chipBg;
    final chipBorderColor = widget.isMyReaction
        ? (widget.isDark ? Colors.white.withValues(alpha: 0.3) : Colors.black.withValues(alpha: 0.2))
        : widget.borderColor;

    final targetScale = _isPressed
        ? 0.97
        : (widget.isMyReaction ? 1.05 : 1.0);

    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: () {
        _playPillEffect();
        widget.onTap();
      },
      child: AnimatedScale(
        scale: targetScale,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: Container(
          height: 22,
          padding: EdgeInsets.symmetric(
            horizontal: widget.count > 1 ? 6.0 : 5.0,
            vertical: 1,
          ),
          decoration: BoxDecoration(
            color: chipBgColor,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: chipBorderColor,
              width: widget.isMyReaction ? 1.0 : 0.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: widget.isDark ? 0.25 : 0.1),
                blurRadius: 3,
                spreadRadius: 0,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (widget.emoji.startsWith('+'))
                Text(
                  widget.emoji,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: widget.textColor,
                    height: 1.1,
                  ),
                )
              else
                AnimatedEmojiLottieGlyph(
                  emoji: widget.emoji,
                  visibilityKey: ValueKey(
                    'dm_reaction_pill_${widget.messageId}_${widget.emoji}',
                  ),
                  size: 18,
                  autoPlayOnMount: false,
                  playTrigger: _playTrigger,
                ),
              if (widget.count > 1) ...[
                const SizedBox(width: 2.5),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                  child: Text(
                    '${widget.count}',
                    key: ValueKey('${widget.emoji}_${widget.count}'),
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w600,
                      color: widget.textColor,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ReactionsListModalContent extends StatefulWidget {
  const ReactionsListModalContent({
    super.key,
    required this.message,
    required this.initialEmoji,
    required this.feedService,
    this.members = const <User>[],
  });

  final DirectMessage message;
  final String? initialEmoji;
  final FeedService feedService;
  final List<User> members;

  @override
  State<ReactionsListModalContent> createState() =>
      _ReactionsListModalContentState();
}

class _ReactionsListModalContentState extends State<ReactionsListModalContent> {
  late String _selectedTab;
  late final Future<Map<String, dynamic>> _reactionsFuture;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialEmoji ?? 'All';
    _reactionsFuture = widget.feedService.getMessageReactions(widget.message.id);
  }

  User? _findMemberById(String userId) {
    if (userId.isEmpty) return null;
    final me = AuthService.currentMemoryUser;
    if (me != null && me.id == userId) return me;
    for (final m in widget.members) {
      if (m.id == userId) return m;
    }
    if (widget.message.sender.id == userId) return widget.message.sender;
    return null;
  }

  ({String userId, String emoji, String displayName, String username, String avatarUrl})
      _resolveReactionItem(dynamic item) {
    String userId = '';
    String emoji = '';
    String fullName = '';
    String username = '';
    String avatarUrl = '';

    if (item is MessageReaction) {
      userId = item.userId.trim();
      emoji = item.emoji;
      fullName = (item.fullName ?? '').trim();
      username = (item.username ?? '').trim();
      avatarUrl = (item.avatarUrl ?? '').trim();
    } else if (item is Map) {
      userId = (item['userId'] ?? item['user_id'] ?? '').toString().trim();
      emoji = (item['emoji'] ?? '').toString();
      fullName = (item['fullName'] ?? item['full_name'] ?? '').toString().trim();
      username = (item['username'] ?? '').toString().trim();
      avatarUrl = (item['avatarUrl'] ?? item['avatar_url'] ?? '').toString().trim();
    }

    if (fullName.isEmpty || username.isEmpty || avatarUrl.isEmpty) {
      final matched = _findMemberById(userId);
      if (matched != null) {
        if (fullName.isEmpty) fullName = matched.displayName.trim();
        if (username.isEmpty) username = (matched.username ?? '').trim();
        if (avatarUrl.isEmpty) avatarUrl = (matched.avatarUrl ?? '').trim();
      }
    }

    final displayName = fullName.isNotEmpty
        ? fullName
        : (username.isNotEmpty ? '@$username' : 'Member');

    return (
      userId: userId,
      emoji: emoji,
      displayName: displayName,
      username: username,
      avatarUrl: avatarUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF050505);
    final subTextColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final myId = AuthService.currentUserIdSync;

    final summary = widget.message.reactionSummary;
    final tabs = ['All', ...summary.map((s) => s.emoji)];

    return FutureBuilder<Map<String, dynamic>>(
      future: _reactionsFuture,
      builder: (context, snapshot) {
        final fetchedList = snapshot.hasData &&
                snapshot.data!['reactions'] is List &&
                (snapshot.data!['reactions'] as List).isNotEmpty
            ? (snapshot.data!['reactions'] as List)
            : null;
        final rawList = fetchedList ?? widget.message.reactions;

        final filteredList = _selectedTab == 'All'
            ? rawList
            : rawList.where((item) {
                final emoji = item is MessageReaction
                    ? item.emoji
                    : (item['emoji']?.toString() ?? '');
                return emoji == _selectedTab;
              }).toList();

        return SafeArea(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.55,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 10),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.grey[400],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text(
                    'Reactions',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 16.sp,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: tabs.map((tab) {
                        final isSelected = tab == _selectedTab;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(tab),
                            selected: isSelected,
                            selectedColor: isDark
                                ? const Color(0xFF3A3B3C)
                                : const Color(0xFFE4E6EB),
                            backgroundColor: isDark
                                ? const Color(0xFF18191A)
                                : const Color(0xFFF0F2F5),
                            labelStyle: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: isSelected
                                  ? textColor
                                  : textColor.withValues(alpha: 0.7),
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                            onSelected: (val) {
                              if (val) setState(() => _selectedTab = tab);
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                const Divider(height: 1),
                if (snapshot.connectionState == ConnectionState.waiting &&
                    filteredList.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator.adaptive(),
                  )
                else if (filteredList.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No reactions yet',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: textColor.withValues(alpha: 0.6),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: filteredList.length,
                      itemBuilder: (context, index) {
                        final r = _resolveReactionItem(filteredList[index]);
                        final resolvedAvatar = ApiConfig.assetUrl(r.avatarUrl);
                        final isMe = myId.isNotEmpty && r.userId == myId;
                        final initials = r.displayName.isNotEmpty
                            ? r.displayName[0].toUpperCase()
                            : '?';

                        return ListTile(
                          leading: CircleAvatar(
                            radius: 19,
                            backgroundColor: isDark
                                ? const Color(0xFF2D2E30)
                                : const Color(0xFFE5E7EB),
                            backgroundImage: resolvedAvatar.isNotEmpty
                                ? CachedNetworkImageProvider(
                                    resolvedAvatar,
                                    maxWidth: 100,
                                    maxHeight: 100,
                                  )
                                : null,
                            child: resolvedAvatar.isEmpty
                                ? Text(
                                    initials,
                                    style: TextStyle(
                                      fontFamily: 'SF Pro Rounded',
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w800,
                                      color: isDark
                                          ? Colors.white70
                                          : const Color(0xFF4B5563),
                                    ),
                                  )
                                : null,
                          ),
                          title: Text(
                            r.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w700,
                              color: textColor,
                            ),
                          ),
                          subtitle: (isMe || r.username.isNotEmpty)
                              ? Text(
                                  isMe
                                      ? (r.username.isNotEmpty
                                          ? '@${r.username} • You'
                                          : 'You')
                                      : '@${r.username}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    fontSize: 11.5.sp,
                                    color: subTextColor,
                                  ),
                                )
                              : null,
                          trailing: Text(
                            r.emoji,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontSize: 22.sp,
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
      },
    );
  }
}
