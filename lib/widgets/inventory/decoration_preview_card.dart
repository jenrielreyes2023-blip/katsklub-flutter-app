import 'dart:collection';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../models/user.dart';
import '../couple/animated_ring_picture.dart';
import '../couple/ring_picture.dart';
import '../profile/profile_achievements.dart';
import '../tasks/task_page_parts.dart';
import '../user_avatar_with_frame.dart';

/// Bounded LRU cache of decoded single first-frame images so animated WebP
/// thumbnails stay completely static and lightweight inside scrolling grids.
final LinkedHashMap<String, ui.Image> _staticFrameCache = LinkedHashMap();
final Map<String, Future<ui.Image?>> _staticFrameInFlight = {};
const int _kMaxStaticCache = 48;

Future<ui.Image?> _loadFirstFrame(String url) {
  final cached = _staticFrameCache.remove(url);
  if (cached != null) {
    _staticFrameCache[url] = cached;
    return Future.value(cached);
  }
  final existing = _staticFrameInFlight[url];
  if (existing != null) return existing;

  final future = () async {
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(
        res.bodyBytes,
        targetWidth: 160,
      );
      try {
        final frame = await codec.getNextFrame();
        _staticFrameCache[url] = frame.image;
        while (_staticFrameCache.length > _kMaxStaticCache) {
          final oldest = _staticFrameCache.keys.first;
          _staticFrameCache.remove(oldest);
        }
        return frame.image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    } finally {
      _staticFrameInFlight.remove(url);
    }
  }();

  _staticFrameInFlight[url] = future;
  return future;
}

/// Renders ONLY the first static frame of an image/WebP URL (never loops).
class StaticFirstFrameImage extends StatefulWidget {
  const StaticFirstFrameImage({
    super.key,
    required this.url,
    required this.fallback,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
  });

  final String url;
  final Widget fallback;
  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  State<StaticFirstFrameImage> createState() => _StaticFirstFrameImageState();
}

class _StaticFirstFrameImageState extends State<StaticFirstFrameImage> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(StaticFirstFrameImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _image = null;
      _resolve();
    }
  }

  void _resolve() {
    final url = widget.url.trim();
    if (!url.startsWith('http') || url.toLowerCase().contains('.svga')) return;
    final cached = _staticFrameCache[url];
    if (cached != null) {
      _image = cached;
      return;
    }
    _loadFirstFrame(url).then((img) {
      if (!mounted || img == null) return;
      setState(() => _image = img);
    });
  }

  @override
  Widget build(BuildContext context) {
    final img = _image;
    if (img == null) return widget.fallback;
    return RawImage(
      image: img,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      filterQuality: FilterQuality.medium,
    );
  }
}

/// Static preview used inside 3-column Shop and My Inventory grid tiles.
/// Animated assets (SVGA frames, animated WebP badges/effects) stay frozen so
/// scrolling stays smooth; live animation plays only inside the centered preview
/// dialog when tapped.
class StaticGridDecorationPreview extends StatelessWidget {
  const StaticGridDecorationPreview({
    super.key,
    required this.kind,
    required this.itemKey,
    this.previewUrl = '',
    this.gradientColors = const [],
    this.me,
  });

  /// 'badge' | 'avatar_frame' | 'postcard_theme' | 'profile_effect' | 'bubble_skin' | 'ring'
  final String kind;
  final String itemKey;
  final String previewUrl;
  final List<Color> gradientColors;
  final User? me;

  @override
  Widget build(BuildContext context) {
    if (kind == 'ring') {
      final art = CoupleRingArt.of(itemKey);
      return Padding(
        padding: const EdgeInsets.all(6),
        child: Stack(
          alignment: Alignment.center,
          children: [
            CoupleRingPicture(ringKey: itemKey, animate: false),
            if (art.isAnimated)
              const Positioned(
                right: 0,
                top: 0,
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 13,
                  color: Color(0xFFD97706),
                ),
              ),
          ],
        ),
      );
    }

    if (kind == 'badge') {
      final url = previewUrl.startsWith('http')
          ? previewUrl
          : 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/badges/$itemKey.webp';
      return StaticFirstFrameImage(
        url: url,
        fit: BoxFit.contain,
        fallback: _iconBadge(Icons.workspace_premium_rounded, const Color(0xFF8B5CF6)),
      );
    }

    if (kind == 'avatar_frame') {
      final url = previewUrl.isNotEmpty ? previewUrl : itemKey;
      final isSvga = url.toLowerCase().contains('.svga');
      if (url.startsWith('http') && !isSvga) {
        return StaticFirstFrameImage(
          url: url,
          fit: BoxFit.contain,
          fallback: _framePlaceholder(),
        );
      }
      // Freeze SVGA frame on frame 0 inside grid
      return TickerMode(
        enabled: false,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: UserAvatarWithFrame(
            avatarUrl: me?.avatarUrl ?? '',
            initials: me?.initials ?? 'U',
            avatarFrame: url,
            radius: 24,
            preserveLayoutFootprint: false,
            animateWhileScrolling: false,
          ),
        ),
      );
    }

    if (kind == 'profile_effect') {
      if (previewUrl.startsWith('http')) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: StaticFirstFrameImage(
            url: previewUrl,
            fit: BoxFit.cover,
            width: 82,
            height: 82,
            fallback: _iconBadge(Icons.auto_awesome_rounded, const Color(0xFFF59E0B)),
          ),
        );
      }
      return _iconBadge(Icons.auto_awesome_rounded, const Color(0xFFF59E0B));
    }

    if (kind == 'postcard_theme') {
      if (gradientColors.length >= 2) {
        return Container(
          width: 74,
          height: 50,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors.take(3).toList(),
            ),
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: gradientColors.first.withValues(alpha: 0.25),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.mark_email_unread_rounded,
            size: 20,
            color: Colors.white,
          ),
        );
      }
      if (previewUrl.startsWith('http')) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: StaticFirstFrameImage(
            url: previewUrl,
            fit: BoxFit.cover,
            width: 76,
            height: 54,
            fallback: _iconBadge(Icons.mark_email_unread_rounded, const Color(0xFFEC4899)),
          ),
        );
      }
      return _iconBadge(Icons.mark_email_unread_rounded, const Color(0xFFEC4899));
    }

    if (kind == 'bubble_skin') {
      if (previewUrl.startsWith('http')) {
        return StaticFirstFrameImage(
          url: previewUrl,
          fit: BoxFit.contain,
          width: 74,
          height: 56,
          fallback: _bubblePill(),
        );
      }
      return _bubblePill();
    }

    return _iconBadge(Icons.style_rounded, const Color(0xFF8B5CF6));
  }

  Widget _bubblePill() {
    final colors = gradientColors.length >= 2
        ? gradientColors.take(2).toList()
        : const [Color(0xFF34D399), Color(0xFF059669)];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(14),
          topRight: Radius.circular(14),
          bottomLeft: Radius.circular(14),
          bottomRight: Radius.circular(4),
        ),
      ),
      child: const Text(
        'Hi!',
        style: TextStyle(
          fontFamily: 'SF Pro Rounded',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _framePlaceholder() => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF38BDF8), width: 3),
        ),
        alignment: Alignment.center,
        child: const Icon(Icons.person_rounded, size: 24, color: Color(0xFF38BDF8)),
      );

  Widget _iconBadge(IconData icon, Color color) => Icon(icon, size: 34, color: color);
}

/// Centered "Free Preview" dialog card shown when tapping any Shop or Inventory
/// decoration. Attaches the user's own circular avatar to the live animated
/// decoration preview.
Future<void> showDecorationPreviewDialog(
  BuildContext context, {
  required String kind,
  required String itemKey,
  required String title,
  required String subtitle,
  String description = '',
  String previewUrl = '',
  String liveUrl = '',
  List<Color> gradientColors = const [],
  User? me,
  int? price,
  String? actionLabel,
  bool actionFilled = true,
  Future<String?> Function()? onAction,
}) =>
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (_) => _DecorationPreviewDialog(
        kind: kind,
        itemKey: itemKey,
        title: title,
        subtitle: subtitle,
        description: description,
        previewUrl: previewUrl,
        liveUrl: liveUrl,
        gradientColors: gradientColors,
        me: me,
        price: price,
        actionLabel: actionLabel,
        actionFilled: actionFilled,
        onAction: onAction,
      ),
    );

class _DecorationPreviewDialog extends StatefulWidget {
  const _DecorationPreviewDialog({
    required this.kind,
    required this.itemKey,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.previewUrl,
    required this.liveUrl,
    required this.gradientColors,
    required this.me,
    required this.price,
    required this.actionLabel,
    required this.actionFilled,
    required this.onAction,
  });

  final String kind;
  final String itemKey;
  final String title;
  final String subtitle;
  final String description;
  final String previewUrl;
  final String liveUrl;
  final List<Color> gradientColors;
  final User? me;
  final int? price;
  final String? actionLabel;
  final bool actionFilled;
  final Future<String?> Function()? onAction;

  @override
  State<_DecorationPreviewDialog> createState() =>
      _DecorationPreviewDialogState();
}

class _DecorationPreviewDialogState extends State<_DecorationPreviewDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _run() async {
    if (_busy || widget.onAction == null) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.onAction!();
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  Widget _circularMe({double radius = 34}) {
    final url = (widget.me?.avatarUrl ?? '').trim();
    final initials = widget.me?.initials ?? 'U';
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFFE5E7EB),
        backgroundImage:
            url.startsWith('http') ? CachedNetworkImageProvider(url) : null,
        child: url.startsWith('http')
            ? null
            : Text(
                initials,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: radius * 0.72,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1F2937),
                ),
              ),
      ),
    );
  }

  Widget _buildLiveStage(bool isDark) {
    final avatarUrl = widget.me?.avatarUrl ?? '';
    final initials = widget.me?.initials ?? 'U';
    final displayName = widget.me?.displayName ?? 'You';

    if (widget.kind == 'avatar_frame') {
      final frameUrl =
          widget.liveUrl.isNotEmpty ? widget.liveUrl : widget.itemKey;
      return TickerMode(
        enabled: true,
        child: Center(
          child: UserAvatarWithFrame(
            avatarUrl: avatarUrl,
            initials: initials,
            avatarFrame: frameUrl,
            radius: 46,
            animateWhileScrolling: true,
          ),
        ),
      );
    }

    if (widget.kind == 'profile_effect') {
      final effectUrl =
          widget.liveUrl.isNotEmpty ? widget.liveUrl : widget.previewUrl;
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: double.infinity,
          height: 176,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF161A36), Color(0xFF231B4B)],
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _circularMe(radius: 34),
                  const SizedBox(height: 8),
                  Text(
                    displayName,
                    style: const TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              if (effectUrl.startsWith('http'))
                Positioned.fill(
                  child: IgnorePointer(
                    child: CachedNetworkImage(
                      imageUrl: effectUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (widget.kind == 'badge') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _circularMe(radius: 32),
          const SizedBox(height: 8),
          Text(
            displayName,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 8),
          EarnedBadge(badgeKey: widget.itemKey, height: 34),
        ],
      );
    }

    if (widget.kind == 'postcard_theme') {
      final colors = widget.gradientColors.length >= 2
          ? widget.gradientColors.take(3).toList()
          : const [Color(0xFF6366F1), Color(0xFFEC4899)];
      return Container(
        width: double.infinity,
        height: 112,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            _circularMe(radius: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.88),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (widget.kind == 'bubble_skin') {
      final colors = widget.gradientColors.length >= 2
          ? widget.gradientColors.take(2).toList()
          : const [Color(0xFF34D399), Color(0xFF059669)];
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _circularMe(radius: 22),
          const SizedBox(width: 10),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                  bottomLeft: Radius.circular(4),
                ),
              ),
              child: const Text(
                'Hello! Looking great today!',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      );
    }

    // Ring preview with circular avatar attached
    final ringArt = CoupleRingArt.of(widget.itemKey);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CoupleRingPicture(
          ringKey: widget.itemKey,
          height: 92,
          width: 92 * ringArt.ringAspect,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _circularMe(radius: 16),
            const SizedBox(width: 6),
            Text(
              displayName,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : const Color(0xFF374151),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = TaskColors.of(context);
    final cardBg = isDark ? const Color(0xFF171B26) : Colors.white;
    final stageBg = isDark ? const Color(0xFF111520) : const Color(0xFFF4F6FB);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 330),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Free Preview',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0284C7),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: Icon(Icons.close_rounded, color: colors.muted, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 158),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: stageBg,
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: _buildLiveStage(isDark),
            ),
            const SizedBox(height: 14),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: taskText(16.5, colors.text, FontWeight.w700),
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.subtitle,
                  style: taskText(12.5, colors.muted, FontWeight.w500),
                ),
                if (widget.price != null && widget.price! > 0) ...[
                  const SizedBox(width: 8),
                  const KatsCoinIcon(size: 13),
                  const SizedBox(width: 3),
                  Text(
                    formatCount(widget.price!),
                    style: taskText(12.5, colors.text, FontWeight.w700),
                  ),
                ],
              ],
            ),
            if (widget.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                widget.description,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: taskText(12.5, colors.muted, FontWeight.w400),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: taskText(12, const Color(0xFFDC2626), FontWeight.w600),
              ),
            ],
            if (widget.actionLabel != null && widget.onAction != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: TaskButton(
                  label: widget.actionLabel!,
                  filled: widget.actionFilled,
                  busy: _busy,
                  onPressed: _busy ? null : _run,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
