import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../screens/hashtag_screen.dart';
import '../screens/user_profile_screen.dart';
import '../theme/app_text_styles.dart';
import 'hashtag_text.dart';

class _CachedPostLayout {
  const _CachedPostLayout({
    required this.showSeeMore,
    required this.collapsedText,
  });

  final bool showSeeMore;
  final String collapsedText;
}

class ExpandablePostText extends StatefulWidget {
  const ExpandablePostText({
    required this.text,
    required this.expanded,
    required this.onToggle,
    this.onInteractiveTap,
    this.bodyStyle,
    super.key,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback? onInteractiveTap;
  /// Optional body style override (larger tiers for short plain posts).
  /// When set, overflow measurement uses this exact style so the
  /// See-more check is never bypassed by the bigger font.
  final TextStyle? bodyStyle;

  @override
  State<ExpandablePostText> createState() => _ExpandablePostTextState();
}

class _ExpandablePostTextState extends State<ExpandablePostText> {
  static const int _collapsedMaxLines = 5;
  static const int _minHiddenCharsForSeeMore = 200;
  static const int _minHiddenLinesForSeeMore = 2;
  static const int _maxCacheEntries = 250;

  /// Static LRU layout cache so scrolling back up/down never re-runs TextPainter.layout().
  static final Map<String, _CachedPostLayout> _layoutCache =
      <String, _CachedPostLayout>{};

  // Centralized via KatsText — kept for single-pass measurement (color irrelevant)
  static TextStyle get _measureStyle => TextStyle(
        inherit: false,
        fontFamily: 'SF Pro Rounded',
        fontSize: 13.sp,
        height: 1.33,
        letterSpacing: -0.2,
        fontWeight: FontWeight.w400,
        color: const Color(0xFF050505),
      );

  static _CachedPostLayout _measureOnce({
    required String text,
    required double maxWidth,
    required TextDirection textDirection,
    required TextStyle measureStyle,
    required bool allowFastPath,
  }) {
    final roundedWidth = maxWidth.round();
    final styleKey =
        '${measureStyle.fontSize}_${measureStyle.height}_${measureStyle.fontWeight}_${measureStyle.letterSpacing}';
    final cacheKey = '${text.length}_${text.hashCode}_${roundedWidth}_${textDirection.index}_$styleKey';
    final existing = _layoutCache[cacheKey];
    if (existing != null) {
      return existing;
    }

    // Fast path for short posts without many newlines. Only valid at the
    // default body size; a larger font can push short text past the line
    // limit, so large styles always go through the TextPainter below.
    if (allowFastPath && text.length <= 130) {
      int nl = 0;
      for (int i = 0; i < text.length; i++) {
        if (text.codeUnitAt(i) == 10 && ++nl >= _collapsedMaxLines) break;
      }
      if (nl < _collapsedMaxLines) {
        return const _CachedPostLayout(showSeeMore: false, collapsedText: '');
      }
    }

    // Single TextPainter pass (replaces 8-12x binary-search layout loop!)
    // Measures with the actual rendered style so a larger font still
    // triggers the See-more collapse correctly.
    final painter = TextPainter(
      text: TextSpan(text: text, style: measureStyle),
      textDirection: textDirection,
      maxLines: _collapsedMaxLines,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: maxWidth);

    _CachedPostLayout result;
    if (!painter.didExceedMaxLines) {
      result = _CachedPostLayout(showSeeMore: false, collapsedText: text);
    } else {
      // Find the exact character offset at the bottom-right of line 5 in O(1)
      final endPos = painter.getPositionForOffset(
        Offset(maxWidth, painter.height),
      );
      int cut = endPos.offset.clamp(0, text.length);

      // Snap back to the nearest whitespace / sentence boundary so words aren't chopped
      if (cut > 0 && cut < text.length) {
        final backLimit = (cut - 40).clamp(0, cut);
        for (int i = cut; i > backLimit; i--) {
          final cu = text.codeUnitAt(i - 1);
          if (cu == 32 || cu == 10 || cu == 9) {
            cut = i;
            break;
          }
        }
      }

      final collapsed = text.substring(0, cut).trimRight();
      final remainder = text.substring(collapsed.length).trimLeft();

      bool showSeeMore = false;
      if (remainder.length >= _minHiddenCharsForSeeMore) {
        final remPainter = TextPainter(
          text: TextSpan(text: remainder, style: measureStyle),
          textDirection: textDirection,
          maxLines: _minHiddenLinesForSeeMore,
          textScaler: TextScaler.noScaling,
        )..layout(maxWidth: maxWidth);
        showSeeMore = remPainter.didExceedMaxLines ||
            remPainter.computeLineMetrics().length >= _minHiddenLinesForSeeMore;
        remPainter.dispose();
      }

      result = _CachedPostLayout(
        showSeeMore: showSeeMore,
        collapsedText: showSeeMore ? collapsed : text,
      );
    }
    painter.dispose();

    if (_layoutCache.length >= _maxCacheEntries) {
      _layoutCache.remove(_layoutCache.keys.first);
    }
    _layoutCache[cacheKey] = result;
    return result;
  }

  void _openHashtag(BuildContext context, String tag) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HashtagScreen(tag: tag),
      ),
    );
  }

  void _openMention(BuildContext context, String username) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: username),
      ),
    );
  }

  // Short text without multiple newlines can never reach the 5-line collapse
  // limit, so it skips measurement entirely and needs no LayoutBuilder.
  static bool _isShortText(String text) {
    if (text.length > 90) return false;
    var newlines = 0;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 10 && ++newlines > 1) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final currentText = widget.text;
    final bodyStyle = widget.bodyStyle;
    final effectiveStyle = bodyStyle ?? KatsText.postBody(context);
    // The 90-char fast path assumes the default 13.sp body; with a larger
    // font the text can overflow 5 lines, so always measure instead.
    if (bodyStyle == null && _isShortText(currentText)) {
      return _buildContent(currentText, false, effectiveStyle);
    }
    // Known content width (16.w horizontal padding on each side) instead of
    // a LayoutBuilder, so plain one-line cards never pay an extra layout pass.
    final maxWidth = MediaQuery.sizeOf(context).width - 32.w;
    final measured = _measureOnce(
      text: currentText,
      maxWidth: maxWidth,
      textDirection: Directionality.of(context),
      measureStyle: bodyStyle ?? _measureStyle,
      allowFastPath: bodyStyle == null,
    );
    final displayText = widget.expanded
        ? currentText
        : (measured.collapsedText.isEmpty ? currentText : measured.collapsedText);
    return _buildContent(displayText, measured.showSeeMore, effectiveStyle);
  }

  Widget _buildContent(String displayText, bool showSeeMore, TextStyle style) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => widget.onInteractiveTap?.call(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          HashtagText(
            text: displayText,
            style: style,
            textScaler: TextScaler.noScaling,
            onHashtagTap: (tag) => _openHashtag(context, tag),
            onMentionTap: (username) => _openMention(context, username),
          ),
          if (showSeeMore) ...[
            const SizedBox(height: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => widget.onInteractiveTap?.call(),
              onTap: widget.onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  widget.expanded ? 'See less' : 'See more',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFFFF7A45),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
