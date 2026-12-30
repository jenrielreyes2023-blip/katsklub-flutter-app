import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:syncfusion_flutter_chat/chat.dart';

import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../services/conversation_theme.dart';
import '../../services/dynamic_bubble_skin_store.dart';
import '../../services/emoji_effect_service.dart';
import '../../services/feed_service.dart';
import '../../utils/emoji_presentation.dart';
import '../../utils/motion_prefs.dart';
import '../../widgets/animated_emoji_bubble.dart';
import '../../widgets/cyberpunk_bubble.dart';
import '../../widgets/inventory/badge_reward_chat_card.dart';
import '../../widgets/user_avatar_with_frame.dart';
import '../../widgets/voice_room_invite_card.dart';
import '../post_detail_screen.dart';
import '../user_profile_screen.dart';
import '../webview_screen.dart';
import 'message_file_actions.dart';
import 'message_overlay_reactions.dart';
import 'message_photo_viewer.dart';
import 'voice_note_player.dart';

class SfDirectChatMessage extends ChatMessage {
  SfDirectChatMessage({
    required this.directMessage,
    required super.text,
    required super.time,
    required super.author,
    this.seenByOther = false,
    this.isLastOwn = false,
    this.prevMessage,
    this.nextMessage,
  });

  final DirectMessage directMessage;
  final bool seenByOther;
  final bool isLastOwn;
  final DirectMessage? prevMessage;
  final DirectMessage? nextMessage;
}

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    this.threadId,
    this.previous,
    this.next,
    this.isLastOwn = false,
    this.seenByOther = false,
    this.theme = ConversationTheme.classic,
  });

  final DirectMessage message;
  final int? threadId;
  final DirectMessage? previous;
  final DirectMessage? next;
  final bool isLastOwn;
  final bool seenByOther;
  final ConversationTheme theme;

  static const Duration _chainGap = Duration(minutes: 2);
  static const Duration _timeLabelGap = Duration(minutes: 10);
  static const double _avatarSlot = 30; // 22 avatar + 8 spacing
  static const double _bubbleRadius = 18;
  static const double _bubbleTightRadius = 6;

  static DateTime? _parseLocal(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  String _formatBubbleTime(DateTime t) {
    final h = t.hour;
    final m = t.minute.toString().padLeft(2, '0');
    final period = h >= 12 ? 'PM' : 'AM';
    final hour12 = ((h + 11) % 12) + 1;
    return '$hour12:$m $period';
  }

  String _formatTimeLabel(DateTime t) {
    final now = DateTime.now();
    final h = t.hour;
    final m = t.minute.toString().padLeft(2, '0');
    final period = h >= 12 ? 'PM' : 'AM';
    final hour12 = ((h + 11) % 12) + 1;
    final hm = '$hour12:$m $period';
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return hm;
    }
    final diffDays = now.difference(t).inDays;
    if (diffDays < 7) {
      const days = [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ];
      return '${days[t.weekday - 1]} $hm';
    }
    return '${t.month}/${t.day}/${t.year} $hm';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sentByMe = message.sentByMe;
    final createdAt = (message.body.isEmpty && message.attachment == null)
        ? null
        : _parseLocal(message.createdAt);
    final prevCreatedAt = _parseLocal(previous?.createdAt);
    final nextCreatedAt = _parseLocal(next?.createdAt);

    final continuesPrev = previous != null &&
        previous!.sender.id == message.sender.id &&
        (prevCreatedAt == null ||
            createdAt == null ||
            createdAt.difference(prevCreatedAt).abs() <= _chainGap);
    final continuesNext = next != null &&
        next!.sender.id == message.sender.id &&
        (createdAt == null ||
            nextCreatedAt == null ||
            nextCreatedAt.difference(createdAt).abs() <= _chainGap);
    final showTimeLabelAbove = previous == null
        ? createdAt != null
        : (prevCreatedAt != null &&
            createdAt != null &&
            createdAt.difference(prevCreatedAt).abs() >= _timeLabelGap);
    final showAvatar = !sentByMe && !continuesNext;
    final topGap = continuesPrev ? 2.0 : 8.0;

    final topRadius = continuesPrev ? _bubbleTightRadius : _bubbleRadius;
    final bottomRadius = continuesNext ? _bubbleTightRadius : _bubbleRadius;

    final borderRadius = BorderRadius.only(
      topLeft: Radius.circular(sentByMe ? _bubbleRadius : topRadius),
      topRight: Radius.circular(sentByMe ? topRadius : _bubbleRadius),
      bottomLeft: Radius.circular(sentByMe ? _bubbleRadius : bottomRadius),
      bottomRight: Radius.circular(sentByMe ? bottomRadius : _bubbleRadius),
    );

    final attachments = message.attachments;
    final body = message.body.trim();
    final pictureOnly = attachments.length == 1 &&
        (attachments.first.isImage || attachments.first.isVideo) &&
        body.isEmpty;

    // An explicit per-conversation skin choice wins over the globally
    // equipped Store skin for each participant in that thread, and is
    // synced so both sides see each other's chosen bubble skin.
    final effectiveThreadId =
        message.conversationId > 0 ? message.conversationId : (threadId ?? 0);
    final senderId = (message.sender.id ?? '').trim();
    final perThreadSkin = effectiveThreadId > 0
        ? (sentByMe
                ? ConversationThemeStore.perThreadSelection(effectiveThreadId)
                : ConversationThemeStore.userSkinForThread(
                    effectiveThreadId,
                    senderId,
                  ))
            .trim()
            .toLowerCase()
        : '';
    final String senderBubbleSkin;
    if (perThreadSkin.isNotEmpty) {
      senderBubbleSkin = perThreadSkin;
    } else if (sentByMe &&
        ConversationThemeStore.activeBubbleThemeId.isNotEmpty) {
      senderBubbleSkin =
          ConversationThemeStore.activeBubbleThemeId.trim().toLowerCase();
    } else {
      senderBubbleSkin = (message.sender.bubbleTheme ?? '').trim().toLowerCase();
    }

    final isSagittarius = senderBubbleSkin == 'sagittarius' ||
        (sentByMe && theme.id == 'sagittarius');
    final isBoba =
        senderBubbleSkin == 'boba' || (sentByMe && theme.id == 'boba');
    final isCyberpunk = senderBubbleSkin == 'cyberpunk' ||
        senderBubbleSkin == 'cyberpunk_bubble' ||
        (sentByMe && (theme.id == 'cyberpunk' || theme.id == 'cyberpunk_bubble'));
    final isCyberpunkCustom = isCyberpunk && !pictureOnly;
    final useCustomAsset = (isSagittarius || isBoba) && !pictureOnly;
    final customAssetTextColor = isCyberpunkCustom
        ? const Color(0xFFF0FDFA)
        : (isBoba ? const Color(0xFF5B3A29) : const Color(0xFF381E00));

    final dynamicSkin = (!isSagittarius && !isBoba && !isCyberpunk)
        ? DynamicBubbleSkinStore.byKey(senderBubbleSkin)
        : null;
    final useDynamicImage =
        dynamicSkin != null && dynamicSkin.isImageSkin && !pictureOnly;
    final useAnyImageBubble = useCustomAsset || useDynamicImage;
    final useDynamicStyle =
        dynamicSkin != null && !useCustomAsset && !isCyberpunkCustom;

    final resolvedSenderTheme = (!sentByMe &&
            !isSagittarius &&
            !isBoba &&
            !isCyberpunk &&
            dynamicSkin == null &&
            senderBubbleSkin.isNotEmpty &&
            senderBubbleSkin != 'classic')
        ? ConversationTheme.byId(senderBubbleSkin)
            .resolveForBrightness(Theme.of(context).brightness)
        : null;
    final ConversationTheme? senderColorSkinTheme =
        (resolvedSenderTheme != null && resolvedSenderTheme.id != 'classic')
            ? resolvedSenderTheme
            : null;
    final hasSenderColorSkin = !useAnyImageBubble &&
        !isCyberpunkCustom &&
        (senderColorSkinTheme != null || (useDynamicStyle && !useDynamicImage));

    final List<Color>? activeGradient = useDynamicStyle
        ? (dynamicSkin.gradientColors.length >= 2
            ? dynamicSkin.gradientColors
            : null)
        : (senderColorSkinTheme != null
            ? senderColorSkinTheme.ownBubbleGradient
            : (sentByMe ? theme.ownBubbleGradient : null));
    final useGradient = !useAnyImageBubble && activeGradient != null;

    final bubbleBgColor = useDynamicStyle
        ? dynamicSkin.bubbleColor
        : (senderColorSkinTheme != null
            ? senderColorSkinTheme.ownBubble
            : (sentByMe ? theme.ownBubble : theme.otherBubble));
    final bubbleTextColor = useDynamicStyle
        ? dynamicSkin.textColor
        : (senderColorSkinTheme != null
            ? senderColorSkinTheme.ownBubbleText
            : (sentByMe ? theme.ownBubbleText : theme.otherBubbleText));
    final effectiveBubbleTheme = useDynamicStyle
        ? ConversationTheme(
            id: dynamicSkin.key,
            label: dynamicSkin.name,
            background: theme.background,
            ownBubble: dynamicSkin.bubbleColor,
            ownBubbleText: dynamicSkin.textColor,
            otherBubble: theme.otherBubble,
            otherBubbleText: theme.otherBubbleText,
            accent: dynamicSkin.bubbleColor,
            ownBubbleGradient: activeGradient,
            isCustomAsset: dynamicSkin.isImageSkin,
          )
        : (senderColorSkinTheme ?? theme);
    final bubbleUsesColoredStyle = sentByMe || hasSenderColorSkin || useDynamicStyle;

    final bubbleDecoration = BoxDecoration(
      color: useAnyImageBubble
          ? null
          : (useGradient ? null : bubbleBgColor),
      gradient: (useAnyImageBubble || !useGradient)
          ? null
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: activeGradient,
            ),
      image: useCustomAsset
          ? DecorationImage(
              image: isBoba
                  ? const AssetImage('assets/chatbubble/boba_bubble.png')
                  : const AssetImage('assets/chatbubble/sagittarius_bubble.png'),
              centerSlice: const Rect.fromLTRB(35, 25, 225, 55),
              fit: BoxFit.fill,
              filterQuality: FilterQuality.low,
            )
          : (useDynamicImage
              ? DecorationImage(
                  image: DynamicBubbleSkinStore.providerFor(
                    dynamicSkin.bubbleImageUrl,
                  ),
                  centerSlice: dynamicSkin.centerSlice,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.low,
                )
              : null),
      border: null,
      borderRadius: useAnyImageBubble ? null : borderRadius,
    );

    final bubbleContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          sentByMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        if (message.replyTo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _QuotedReplyChip(
              reply: message.replyTo!,
              sentByMe: bubbleUsesColoredStyle,
              theme: effectiveBubbleTheme,
              textColor: isCyberpunkCustom || useCustomAsset
                  ? customAssetTextColor
                  : bubbleTextColor,
            ),
          ),
        if (attachments.isNotEmpty)
          _MessageAttachmentsView(
            attachments: attachments,
            sentByMe: bubbleUsesColoredStyle,
            theme: effectiveBubbleTheme,
          ),
        if (attachments.isNotEmpty && body.isNotEmpty)
          const SizedBox(height: 7),
        if (message.isRoomInvite) ...[
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (body.isNotEmpty) ...[
                Text(
                  body,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: isCyberpunkCustom
                        ? const Color(0xFFF0FDFA)
                        : (useCustomAsset ? customAssetTextColor : bubbleTextColor),
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w400,
                    letterSpacing: -0.15,
                    height: 1.33,
                  ),
                ),
                SizedBox(height: 7.h),
              ],
              VoiceRoomInviteCard(
                metadata: message.metadata!,
                sentByMe: sentByMe,
                bubbleUsesColoredStyle: bubbleUsesColoredStyle,
              ),
            ],
          ),
        ] else if (message.isBadgeReward) ...[
          BadgeRewardChatCard(metadata: message.metadata!),
        ] else if (body.isNotEmpty) ...[
          if (body.startsWith('📞'))
            _CallLogChip(
              body: body,
              sentByMe: bubbleUsesColoredStyle,
              theme: effectiveBubbleTheme,
            )
          else if (attachments.isEmpty &&
              EmojiEffectService.extractSingleEmoji(body) != null)
            AnimatedEmojiBubble(
              emoji: EmojiEffectService.extractSingleEmoji(body)!,
              visibilityKey: ValueKey('dm_anim_emoji_${message.id}_$body'),
            )
          else
            LinkifiedText(
              text: body,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: isCyberpunkCustom
                    ? const Color(0xFFF0FDFA)
                    : (useCustomAsset ? customAssetTextColor : bubbleTextColor),
                fontSize: 13.sp,
                fontWeight: FontWeight.w400,
                letterSpacing: -0.15,
                height: 1.33,
              ),
            ),
        ],
        if (createdAt != null) ...[
          const SizedBox(height: 3),
          Builder(
            builder: (context) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final checkColor = isCyberpunkCustom
                  ? const Color(0xFF00F0FF)
                  : (useCustomAsset
                      ? customAssetTextColor.withValues(alpha: seenByOther ? 0.9 : 0.55)
                      : (useDynamicStyle
                          ? (dynamicSkin.timestampColor ??
                              dynamicSkin.textColor.withValues(alpha: seenByOther ? 0.9 : 0.6))
                          : (seenByOther ? Colors.white : Colors.white70)));

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_formatBubbleTime(createdAt)}${message.isEdited ? " (edited)" : ""}',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 8.5.sp,
                      fontWeight: FontWeight.w400,
                      color: isCyberpunkCustom
                          ? const Color(0xFF00F0FF).withValues(alpha: 0.75)
                          : (useDynamicStyle
                              ? (dynamicSkin.timestampColor ??
                                  dynamicSkin.textColor.withValues(alpha: 0.7))
                              : (bubbleUsesColoredStyle
                                  ? (useCustomAsset
                                      ? customAssetTextColor.withValues(alpha: 0.65)
                                      : bubbleTextColor.withValues(alpha: 0.7))
                                  : (useCustomAsset
                                      ? customAssetTextColor.withValues(alpha: 0.65)
                                      : (isDark ? const Color(0xFF9CA3AF) : const Color(0xFF9CA3AF))))),
                    ),
                  ),
                  if (sentByMe) ...[
                    const SizedBox(width: 3),
                    Icon(
                      seenByOther ? Icons.done_all_rounded : Icons.done_rounded,
                      size: 11,
                      color: checkColor,
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ],
    );

    final bubble = isCyberpunkCustom
        ? CyberpunkBubble(
            sentByMe: sentByMe,
            borderRadius: borderRadius,
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.72,
            ),
            child: bubbleContent,
          )
        : Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.72,
            ),
            padding: pictureOnly
                ? const EdgeInsets.all(4)
                : (useAnyImageBubble
                    ? const EdgeInsets.symmetric(horizontal: 16, vertical: 11)
                    : const EdgeInsets.symmetric(horizontal: 13, vertical: 9)),
            decoration: bubbleDecoration,
            child: bubbleContent,
          );

    Widget decoratedBubble = bubble;
    if (useCustomAsset) {
      decoratedBubble = Stack(
        clipBehavior: Clip.none,
        children: [
          RepaintBoundary(child: bubble),
          if (sentByMe) ...[
            Positioned(
              top: -14,
              right: -12,
              child: RepaintBoundary(child: IgnorePointer(
                child: Image.asset(
                  isBoba
                      ? 'assets/chatbubble/boba_top_right.png'
                      : 'assets/chatbubble/sagittarius_top_right.webp',
                  width: 38,
                  height: 38,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              )),
            ),
            Positioned(
              bottom: -10,
              left: -10,
              child: RepaintBoundary(child: IgnorePointer(
                child: Image.asset(
                  isBoba
                      ? 'assets/chatbubble/boba_bottom_left.png'
                      : 'assets/chatbubble/sagittarius_bottom_left.webp',
                  width: 30,
                  height: 30,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              )),
            ),
          ] else ...[
            Positioned(
              top: -14,
              left: -12,
              child: RepaintBoundary(child: IgnorePointer(
                child: Image.asset(
                  isBoba
                      ? 'assets/chatbubble/boba_top_left.png'
                      : 'assets/chatbubble/sagittarius_top_left.webp',
                  width: 38,
                  height: 38,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              )),
            ),
            Positioned(
              bottom: -10,
              right: -10,
              child: RepaintBoundary(child: IgnorePointer(
                child: Image.asset(
                  isBoba
                      ? 'assets/chatbubble/boba_bottom_right.png'
                      : 'assets/chatbubble/sagittarius_bottom_right.webp',
                  width: 30,
                  height: 30,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              )),
            ),
          ],
        ],
      );
    } else if (dynamicSkin != null && dynamicSkin.hasOrnaments && !pictureOnly) {
      decoratedBubble = DynamicBubbleOrnamentStack(
        skin: dynamicSkin,
        sentByMe: sentByMe,
        child: bubble,
      );
    }

    Widget row;
    if (sentByMe) {
      row = Align(
        alignment: Alignment.centerRight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            decoratedBubble,
            MessageReactionBadges(
              message: message,
              sentByMe: true,
            ),
          ],
        ),
      );
    } else {
      row = Row(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: _avatarSlot,
            child: showAvatar
                ? _SmallUserAvatar(
                    avatarUrl: message.sender.avatarUrl,
                    initials: message.sender.initials,
                    avatarFrame: message.sender.avatarFrame,
                  )
                : const SizedBox.shrink(),
          ),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                decoratedBubble,
                MessageReactionBadges(
                  message: message,
                  sentByMe: false,
                ),
              ],
            ),
          ),
        ],
      );
    }

    final children = <Widget>[];
    if (showTimeLabelAbove) {
      final t = createdAt;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Center(
              child: Text(
                _formatTimeLabel(t),
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: isDark ? const Color(0xFF6B7280) : const Color(0xFF9CA3AF),
                  fontSize: 9.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        );
    }
    children.add(Padding(
      padding: EdgeInsets.only(top: topGap),
      child: row,
    ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _CallLogChip extends StatelessWidget {
  const _CallLogChip({
    required this.body,
    required this.sentByMe,
    required this.theme,
  });

  final String body;
  final bool sentByMe;
  final ConversationTheme theme;

  @override
  Widget build(BuildContext context) {
    final isMissed = body.toLowerCase().contains('missed');
    final icon = isMissed ? Icons.phone_missed_rounded : Icons.phone_in_talk_rounded;
    final color = isMissed ? const Color(0xFFEF4444) : const Color(0xFF10B981);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              body,
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                color: sentByMe ? theme.ownBubbleText : theme.otherBubbleText,
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LinkifiedText extends StatefulWidget {
  const LinkifiedText({
    required this.text,
    required this.style,
    super.key,
  });

  final String text;
  final TextStyle style;

  @override
  State<LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<LinkifiedText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];
  List<InlineSpan>? _cachedSpans;
  String? _lastText;
  TextStyle? _lastStyle;
  Brightness? _lastBrightness;

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  static final RegExp _urlPattern = RegExp(
    r'(https?:\/\/[^\s]+)',
    caseSensitive: false,
  );

  static bool _isPlainAsciiWithoutLinks(String s) {
    if (s.contains('http://') ||
        s.contains('https://') ||
        s.contains('HTTP://') ||
        s.contains('HTTPS://')) {
      return false;
    }
    for (int i = 0; i < s.length; i++) {
      if (s.codeUnitAt(i) >= 0x2000) return false;
    }
    return true;
  }

  List<InlineSpan> _buildSpans(Brightness brightness) {
    if (_cachedSpans != null &&
        _lastText == widget.text &&
        _lastStyle == widget.style &&
        _lastBrightness == brightness) {
      return _cachedSpans!;
    }

    _disposeRecognizers();
    _lastText = widget.text;
    _lastStyle = widget.style;
    _lastBrightness = brightness;

    final spans = <InlineSpan>[];
    var currentIndex = 0;
    final text = ensureEmojiPresentation(widget.text);

    // Follow the text, not the app theme: a skin keeps its colour in dark mode.
    final textColor = widget.style.color;
    final onPale = textColor == null
        ? brightness == Brightness.light
        : _isDarkInk(textColor);
    final linkColor = onPale ? const Color(0xFF2563EB) : const Color(0xFF60A5FA);

    for (final match in _urlPattern.allMatches(text)) {
      if (match.start > currentIndex) {
        spans.addAll(
          splitTextByEmoji(text.substring(currentIndex, match.start), widget.style),
        );
      }

      final url = match.group(0) ?? '';
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          if (url.isNotEmpty) {
            final uri = Uri.tryParse(url);
            if (uri != null) {
              final pathSegments = uri.pathSegments;
              if (pathSegments.length >= 2 && pathSegments[0] == 'profile') {
                final username = pathSegments[1];
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => UserProfileScreen(username: username),
                  ),
                );
                return;
              }
              if (pathSegments.length >= 2 && pathSegments[0] == 'post') {
                final postId = pathSegments[1];
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PostDetailScreen(postId: postId),
                  ),
                );
                return;
              }
            }
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => WebViewScreen(url: url, title: 'Web Link'),
              ),
            );
          }
        };
      _recognizers.add(recognizer);

      spans.addAll(
        splitTextByEmoji(
          url,
          widget.style.copyWith(
            color: linkColor,
            decoration: TextDecoration.underline,
          ),
        ).map((s) => s is TextSpan ? TextSpan(text: s.text, style: s.style, recognizer: recognizer) : s),
      );
      currentIndex = match.end;
    }

    if (currentIndex < text.length) {
      spans.addAll(
        splitTextByEmoji(text.substring(currentIndex), widget.style),
      );
    }

    if (spans.isEmpty) {
      spans.addAll(splitTextByEmoji(text, widget.style));
    }

    _cachedSpans = spans;
    return spans;
  }

  @override
  void didUpdateWidget(covariant LinkifiedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _cachedSpans = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Ultra-fast path for regular ASCII chat messages (no URLs, no emojis)
    if (_isPlainAsciiWithoutLinks(widget.text)) {
      return Text(widget.text, style: widget.style);
    }
    final brightness = Theme.of(context).brightness;
    return RichText(
      text: TextSpan(
        children: _buildSpans(brightness),
        style: widget.style,
      ),
    );
  }
}

class _MessageAttachmentsView extends StatelessWidget {
  const _MessageAttachmentsView({
    required this.attachments,
    required this.sentByMe,
    required this.theme,
  });

  final List<DirectMessageAttachment> attachments;
  final bool sentByMe;
  final ConversationTheme theme;

  @override
  Widget build(BuildContext context) {
    if (attachments.length == 1) {
      return _SingleMessageAttachmentView(
        attachment: attachments.first,
        imageAttachments: attachments.first.isImage
            ? <DirectMessageAttachment>[attachments.first]
            : const <DirectMessageAttachment>[],
        imageIndex: 0,
        sentByMe: sentByMe,
        theme: theme,
      );
    }

    final allImages = attachments.every((attachment) => attachment.isImage);
    if (allImages) {
      return _MessageImageGallery(attachments: attachments);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < attachments.length; i++) ...[
          _SingleMessageAttachmentView(
            attachment: attachments[i],
            imageAttachments: attachments.where((a) => a.isImage).toList(),
            imageIndex: attachments
                .where((a) => a.isImage)
                .toList()
                .indexOf(attachments[i]),
            sentByMe: sentByMe,
            theme: theme,
          ),
          if (i != attachments.length - 1) const SizedBox(height: 6),
        ],
      ],
    );
  }
}

class _SingleMessageAttachmentView extends StatelessWidget {
  const _SingleMessageAttachmentView({
    required this.attachment,
    required this.imageAttachments,
    required this.imageIndex,
    required this.sentByMe,
    required this.theme,
  });

  final DirectMessageAttachment attachment;
  final List<DirectMessageAttachment> imageAttachments;
  final int imageIndex;
  final bool sentByMe;
  final ConversationTheme theme;

  @override
  Widget build(BuildContext context) {
    if (attachment.isImage) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth.clamp(120.0, 160.0).toDouble()
              : 160.0;
          return _MessageImageTile(
            attachment: attachment,
            width: width,
            height: width * 0.9,
            borderRadius: 14,
            onTap: () => _openMessagePhotoViewer(
              context,
              imageAttachments,
              imageIndex < 0 ? 0 : imageIndex,
            ),
          );
        },
      );
    }

    if (attachment.isAudio) {
      return VoiceNotePlayer(
        key: ValueKey(attachment.url.isNotEmpty ? attachment.url : attachment.name),
        attachment: attachment,
        sentByMe: sentByMe,
        theme: theme,
      );
    }

    if (attachment.isVideo) {
      return _MessageImageTile(
        attachment: attachment,
        width: 160,
        height: 200,
        borderRadius: 14,
        onTap: () => MessageVideoViewer.open(context, attachment),
      );
    }

    final title = attachment.name.isEmpty
        ? 'Attachment'
        : attachment.name;

    return _MessageAttachmentRow(
      icon: Icons.insert_drive_file_outlined,
      title: title,
      subtitle: _formatAttachmentSize(attachment.size),
      sentByMe: sentByMe,
      theme: theme,
      trailing: MessageFileDownloadIcon(
        attachment: attachment,
        color: sentByMe ? theme.ownBubbleText : theme.otherBubbleText,
      ),
      onTap: attachment.url.isEmpty
          ? null
          : () => saveMessageFile(context, attachment),
    );
  }
}

class _MessageImageGallery extends StatelessWidget {
  const _MessageImageGallery({required this.attachments});

  final List<DirectMessageAttachment> attachments;

  @override
  Widget build(BuildContext context) {
    final visible = attachments.take(4).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.clamp(140.0, 200.0).toDouble()
            : 200.0;
        final gap = 3.0;
        final tile = (width - gap) / 2;
        final threeUp = attachments.length == 3;
        final height = attachments.length == 2 ? tile : (tile * 2) + gap;
        return SizedBox(
          width: width,
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                for (var i = 0; i < visible.length; i++)
                  Positioned(
                    left: threeUp
                        ? (i == 0 ? 0 : tile + gap)
                        : (i % 2) * (tile + gap),
                    top: threeUp
                        ? (i == 0 ? 0 : (i - 1) * (tile + gap))
                        : (i ~/ 2) * (tile + gap),
                    width: tile,
                    height: threeUp && i == 0 ? height : tile,
                    child: _MessageImageTile(
                      attachment: visible[i],
                      width: tile,
                      height: threeUp && i == 0 ? height : tile,
                      borderRadius: 0,
                      onTap: () => _openMessagePhotoViewer(
                        context,
                        attachments,
                        i,
                      ),
                    ),
                  ),
                if (attachments.length > 4)
                  Positioned(
                    left: tile + gap,
                    top: tile + gap,
                    width: tile,
                    height: tile,
                    child: InkWell(
                      onTap: () =>
                          _openMessagePhotoViewer(context, attachments, 3),
                      child: ColoredBox(
                        color: const Color(0x88000000),
                        child: Center(
                          child: Text(
                            '+${attachments.length - 4}',
                            style: TextStyle(fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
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

/// A photo, or the picture of a video with a play button on it.
class _MessageImageTile extends StatelessWidget {
  const _MessageImageTile({
    required this.attachment,
    required this.width,
    required this.height,
    required this.borderRadius,
    required this.onTap,
  });

  final DirectMessageAttachment attachment;
  final double width;
  final double height;
  final double borderRadius;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheW = (width * dpr).toInt();
    final isVideo = attachment.isVideo;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Stack(
            alignment: Alignment.center,
            children: [
              CachedNetworkImage(
                imageUrl: isVideo
                    ? ApiConfig.videoThumbUrl(attachment.url)
                    : ApiConfig.assetUrl(attachment.url),
                width: width,
                height: height,
                // Video pictures are small already
                memCacheWidth: cacheW > 0 && !isVideo ? cacheW : null,
                fit: BoxFit.cover,
                placeholder: (context, url) => _ImageTileSkeleton(
                  width: width,
                  height: height,
                  borderRadius: borderRadius,
                ),
                errorWidget: (_, __, ___) => Container(
                  width: width,
                  height: height,
                  color: isVideo
                      ? const Color(0xFF27272A)
                      : const Color(0xFFF3F4F6),
                  child: isVideo
                      ? null
                      : const Icon(
                          Icons.broken_image_outlined,
                          color: Color(0xFF6B7280),
                        ),
                ),
              ),
              if (isVideo)
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    color: Color(0x8C000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 32,
                    semanticLabel: 'Play video',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImageTileSkeleton extends StatefulWidget {
  const _ImageTileSkeleton({
    required this.width,
    required this.height,
    required this.borderRadius,
  });

  final double width;
  final double height;
  final double borderRadius;

  @override
  State<_ImageTileSkeleton> createState() => _ImageTileSkeletonState();
}

class _ImageTileSkeletonState extends State<_ImageTileSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextReduce = shouldReduceMotion(context);
    _reduceMotion = nextReduce;
    if (_reduceMotion) {
      if (_animController.isAnimating) {
        _animController.stop();
      }
    } else if (!_animController.isAnimating) {
      _animController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? const Color(0xFF2A2B3D) : const Color(0xFFE2E8F0);
    final highlightColor = isDark ? const Color(0xFF383A52) : const Color(0xFFF1F5F9);
    final placeholderIcon = Center(
      child: Icon(
        Icons.image_outlined,
        color: isDark ? const Color(0xFF4B4D68) : const Color(0xFFCBD5E1),
        size: 28,
      ),
    );

    if (_reduceMotion) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
        child: placeholderIcon,
      );
    }

    return AnimatedBuilder(
      animation: _animController,
      child: placeholderIcon,
      builder: (context, child) {
        final color = Color.lerp(baseColor, highlightColor, _animController.value);
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
          child: child,
        );
      },
    );
  }
}

void _openMessagePhotoViewer(
  BuildContext context,
  List<DirectMessageAttachment> attachments,
  int initialIndex,
) {
  if (attachments.isEmpty) return;
  final startIndex = initialIndex.clamp(0, attachments.length - 1).toInt();
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.black,
      pageBuilder: (_, __, ___) => MessagePhotoViewer(
        attachments: attachments,
        initialIndex: startIndex,
      ),
      transitionsBuilder: (_, animation, __, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    ),
  );
}

class _MessageAttachmentRow extends StatelessWidget {
  const _MessageAttachmentRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.sentByMe,
    required this.theme,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool sentByMe;
  final ConversationTheme theme;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = sentByMe ? theme.ownBubbleText : theme.otherBubbleText;
    final background =
        sentByMe ? const Color(0x22FFFFFF) : const Color(0xFFF3F4F6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: textColor, size: 24),
            SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'SF Pro Rounded',
                      color: textColor,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                        color: textColor,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

String _formatAttachmentSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(kb >= 100 ? 0 : 1)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(mb >= 10 ? 1 : 2)} MB';
}

class _SmallUserAvatar extends StatelessWidget {
  const _SmallUserAvatar({
    required this.avatarUrl,
    required this.initials,
    this.avatarFrame,
  });

  final String? avatarUrl;
  final String initials;
  final String? avatarFrame;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: UserAvatarWithFrame(
        avatarUrl: avatarUrl ?? '',
        initials: initials,
        radius: 11,
        isAdmin: false,
        avatarFrame: avatarFrame,
      ),
    );
  }
}

class TypingRow extends StatefulWidget {
  const TypingRow({required this.otherUser});

  final User otherUser;

  @override
  State<TypingRow> createState() => _TypingRowState();
}

class _TypingRowState extends State<TypingRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(
          width: 30,
          child: _SmallUserAvatar(
            avatarUrl: widget.otherUser.avatarUrl,
            initials: widget.otherUser.initials,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF242526)
                : Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (i) {
                  final t = ((_ctrl.value + (i * 0.15)) % 1.0);
                  final opacity = (0.35 + 0.65 * (1 - (t - 0.5).abs() * 2))
                      .clamp(0.35, 1.0);
                  return Padding(
                    padding: EdgeInsets.only(right: i < 2 ? 4 : 0),
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: const Color(0xFF9CA3AF).withValues(
                          alpha: opacity.toDouble(),
                        ),
                        shape: BoxShape.circle,
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ],
    );
  }
}

bool _isDarkInk(Color color) => color.computeLuminance() < 0.3;

class _QuotedReplyChip extends StatelessWidget {
  const _QuotedReplyChip({
    required this.reply,
    required this.sentByMe,
    required this.theme,
    required this.textColor,
  });

  final MessageReplyRef reply;
  final bool sentByMe;
  final ConversationTheme theme;

  /// Colour of the message text in the same bubble. Dark on pale skins.
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    final onOwn = sentByMe;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Pale bubbles carry dark text, so white would vanish on them.
    final onPale = onOwn && _isDarkInk(textColor);
    final ink = onPale ? textColor : Colors.white;

    final bg = onOwn
        ? (onPale
            ? ink.withValues(alpha: 0.09)
            : Colors.black.withValues(alpha: 0.16))
        : (isDark
            ? Colors.white.withValues(alpha: 0.09)
            : Colors.black.withValues(alpha: 0.05));

    final accentBar = onOwn
        ? ink.withValues(alpha: 0.90)
        : theme.accent;

    final nameColor = onOwn
        ? ink.withValues(alpha: 0.95)
        : theme.accent;

    final previewColor = onOwn
        ? ink.withValues(alpha: 0.82)
        : (isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563));

    final senderLabel = reply.sentByMe
        ? 'You'
        : (reply.senderDisplayName.isNotEmpty
            ? reply.senderDisplayName
            : 'User');

    final previewText =
        reply.body.trim().isEmpty ? '🎙️ Voice message' : reply.body.trim();

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(color: accentBar, width: 3),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.reply_rounded,
                size: 13,
                color: nameColor,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  senderLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: nameColor,
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            previewText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: previewColor,
              fontSize: 12.sp,
              fontWeight: FontWeight.w500,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}


class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    super.key,
    required this.child,
    required this.onSwipeReply,
  });

  final Widget child;
  final VoidCallback onSwipeReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const double _triggerDx = 56;
  static const double _maxDx = 90;

  final ValueNotifier<double> _dxNotifier = ValueNotifier<double>(0);
  bool _triggered = false;
  AnimationController? _resetCtrl;
  Animation<double>? _resetAnim;

  /// Lazily creates AnimationController only on actual horizontal swipe
  /// so scrolling past dozens of text bubbles allocates zero Tickers.
  AnimationController _ensureController() {
    final existing = _resetCtrl;
    if (existing != null) return existing;
    final created = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(() {
        final anim = _resetAnim;
        if (anim != null) {
          _dxNotifier.value = anim.value;
        }
      });
    _resetCtrl = created;
    return created;
  }

  @override
  void dispose() {
    _resetCtrl?.dispose();
    _dxNotifier.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (details.delta.dx == 0) return;
    final next = (_dxNotifier.value + details.delta.dx).clamp(0.0, _maxDx);
    if (!_triggered && next >= _triggerDx) {
      _triggered = true;
      HapticFeedback.mediumImpact();
      widget.onSwipeReply();
    }
    if (next != _dxNotifier.value) {
      _dxNotifier.value = next;
    }
  }

  void _resetSwipe() {
    if (_dxNotifier.value <= 0.1) {
      _dxNotifier.value = 0;
      _triggered = false;
      return;
    }
    final ctrl = _ensureController();
    _resetAnim = Tween<double>(begin: _dxNotifier.value, end: 0).animate(
      CurvedAnimation(parent: ctrl, curve: Curves.easeOut),
    );
    ctrl.forward(from: 0);
    _triggered = false;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: (_) => _resetSwipe(),
      onHorizontalDragCancel: _resetSwipe,
      child: ValueListenableBuilder<double>(
        valueListenable: _dxNotifier,
        child: widget.child,
        builder: (context, dx, child) {
          if (dx <= 0.1) {
            return child!;
          }
          final progress = (dx / _triggerDx).clamp(0.0, 1.0);
          return Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: (dx / 2).clamp(0.0, 32.0),
                      ),
                      child: Icon(
                        Icons.reply_rounded,
                        size: 20,
                        color: const Color(0xFF6B7280).withValues(
                          alpha: progress,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(dx, 0),
                child: child,
              ),
            ],
          );
        },
      ),
    );
  }
}
