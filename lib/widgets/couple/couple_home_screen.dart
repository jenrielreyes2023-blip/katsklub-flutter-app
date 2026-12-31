import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/couple.dart';
import '../../models/gift_wall.dart';
import '../../screens/user_profile_screen.dart';
import '../../services/couple_service.dart';
import '../gifts/gift_parts.dart';
import '../smooth_bottom_sheet.dart';
import '../tasks/task_page_parts.dart';
import 'animated_ring_picture.dart';
import 'couple_introduction_screen.dart';
import 'couple_more_screen.dart';
import 'couple_ring.dart';
import 'ring_detail_dialog.dart';
import 'ring_picture.dart';

const double _kTopBarHeight = 58.0;
const double _kSheetLipHeight = 22.0;
const double _kTabsHeight = 42.0;

/// Full-screen "My Home" page for a couple.
/// Scrolling smoothly moves both avatars and their ring into the center of the
/// pinned top bar, above the starry Ring Box / Relationship Card / Recent Gifts
/// sheet.
class CoupleHomeScreen extends StatefulWidget {
  const CoupleHomeScreen({
    super.key,
    required this.username,
    required this.seed,
    this.service,
  });

  final String username;
  final CoupleState seed;
  final CoupleService? service;

  @override
  State<CoupleHomeScreen> createState() => _CoupleHomeScreenState();
}

class _CoupleHomeScreenState extends State<CoupleHomeScreen> {
  late final CoupleService _service = widget.service ?? CoupleService();
  late CoupleState _state = widget.seed;
  int _tab = 0;
  bool _busyBreakup = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final latest = await _service.load(widget.username);
      if (!mounted) return;
      if (latest == null || latest.couple == null) {
        Navigator.of(context).pop();
        return;
      }
      setState(() => _state = latest);
    } on CoupleException {
      // Keep showing the cached state
    }
  }

  Future<void> _openMore() async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => CoupleMoreScreen(
          username: widget.username,
          state: _state,
          service: _service,
        ),
      ),
    );
    if (!mounted) return;
    if (result == true) {
      Navigator.of(context).pop();
      return;
    }
    await _refresh();
  }

  Future<void> _openChangeRing() async {
    final changed = await showUseNewRingsSheet(
      context,
      state: _state,
      service: _service,
    );
    if (changed == true && mounted) {
      await _refresh();
    }
  }

  Future<void> _openSendBlessing() async {
    final sent = await SmoothBottomSheetRoute.show<bool>(
      context,
      builder: (_) => _SendBlessingSheet(
        username: widget.username,
        gifts: _state.blessingGifts,
        service: _service,
      ),
    );
    if (sent == true && mounted) {
      await _refresh();
    }
  }

  void _openAbout() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const CoupleIntroductionScreen()),
    );
  }

  Future<void> _handleBreakup(BreakupAction action) async {
    if (_busyBreakup) return;
    setState(() => _busyBreakup = true);
    try {
      await _service.breakup(action);
      await _refresh();
    } on CoupleException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBreakup = false);
    }
  }

  void _openPerson(GiftPerson person) {
    if (person.username.isEmpty) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(
          username: person.username,
          seedFullName: person.fullName,
          seedAvatarUrl: person.avatarUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final couple = _state.couple;
    if (couple == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF191442),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final media = MediaQuery.of(context);
    final topPad = media.padding.top;
    final screenH = media.size.height;
    final minExtent = topPad + _kTopBarHeight + _kSheetLipHeight;
    final maxExtent = math.max(minExtent + 200.0, screenH * 0.45);
    // Keep enough body height so scrolling always reaches the centered-header state
    final minBodyHeight =
        math.max(460.0, screenH - minExtent - _kTabsHeight + 16.0);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF151138),
        body: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _CoupleHeroDelegate(
                state: _state,
                couple: couple,
                topPad: topPad,
                minExtent: minExtent,
                maxExtent: maxExtent,
                onBack: () => Navigator.of(context).pop(),
                onMore: couple.isMember ? _openMore : null,
                onTapPerson: _openPerson,
                onTapBlessing: _openSendBlessing,
                onTapLovePts: _openAbout,
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _PinnedTabsDelegate(
                selected: _tab,
                onSelect: (i) => setState(() => _tab = i),
              ),
            ),
            SliverToBoxAdapter(
              child: Container(
                constraints: BoxConstraints(minHeight: minBodyHeight),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xFF211B52),
                      Color(0xFF1D1748),
                      Color(0xFF2B2268),
                      Color(0xFF181440),
                    ],
                    stops: [0.0, 0.35, 0.72, 1.0],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (couple.isMember && couple.breakup != null)
                      _BreakupNoticeBanner(
                        breakup: couple.breakup!,
                        busy: _busyBreakup,
                        onCancel: () => _handleBreakup(BreakupAction.cancel),
                        onAgree: () => _handleBreakup(BreakupAction.agree),
                      ),
                    const SizedBox(height: 16),
                    if (_tab == 0)
                      _RingBoxTab(
                        couple: couple,
                        onChange: couple.isMember ? _openChangeRing : null,
                        onTapRing: (ring) => showRingDetailDialog(
                          context,
                          ringKey: ring.key,
                          name: ring.name,
                          story: ring.story,
                          effect: ring.effect,
                          charmPts: ring.charmPts,
                          protectionPts: ring.protectionPts,
                          coupleState: _state,
                          actionLabel: couple.isMember && !ring.equipped
                              ? 'Equip Ring'
                              : null,
                          onAction: couple.isMember && !ring.equipped
                              ? () async {
                                  try {
                                    await _service.updateSettings(
                                      equippedRing: ring.key,
                                    );
                                    await _refresh();
                                    return null;
                                  } on CoupleException catch (e) {
                                    return e.message;
                                  }
                                }
                              : null,
                        ),
                      )
                    else if (_tab == 1)
                      _RelationshipCardTab(state: _state, couple: couple)
                    else
                      _RecentGiftsTab(
                        couple: couple,
                        onSendBlessing: _openSendBlessing,
                      ),
                    SizedBox(height: 32 + media.padding.bottom),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinnedTabsDelegate extends SliverPersistentHeaderDelegate {
  const _PinnedTabsDelegate({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  @override
  double get minExtent => _kTabsHeight;

  @override
  double get maxExtent => _kTabsHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) =>
      SizedBox.expand(
        child: ColoredBox(
          color: const Color(0xFF211B52),
          child: _HomeTabBar(selected: selected, onSelect: onSelect),
        ),
      );

  @override
  bool shouldRebuild(_PinnedTabsDelegate old) => old.selected != selected;
}

class _CoupleHeroDelegate extends SliverPersistentHeaderDelegate {
  const _CoupleHeroDelegate({
    required this.state,
    required this.couple,
    required this.topPad,
    required this.minExtent,
    required this.maxExtent,
    required this.onBack,
    required this.onMore,
    required this.onTapPerson,
    required this.onTapBlessing,
    required this.onTapLovePts,
  });

  final CoupleState state;
  final Couple couple;
  final double topPad;
  @override
  final double minExtent;
  @override
  final double maxExtent;
  final VoidCallback onBack;
  final VoidCallback? onMore;
  final ValueChanged<GiftPerson> onTapPerson;
  final VoidCallback onTapBlessing;
  final VoidCallback onTapLovePts;

  String _ymd(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final span = math.max(1.0, maxExtent - minExtent);
    final rawT = (shrinkOffset / span).clamp(0.0, 1.0);
    final t = Curves.easeOutCubic.transform(rawT);
    final currentH = (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    final width = MediaQuery.sizeOf(context).width;
    final fadeOut = (1.0 - rawT * 2.1).clamp(0.0, 1.0);
    final days = couple.daysAt(DateTime.now());
    final bgUrl = couple.backgroundUrl.trim();

    // Smoothly move the two avatars + ring from bottom-left into top-center bar
    const expandedScale = 1.0;
    const collapsedScale = 0.72;
    final scale = lerpDouble(expandedScale, collapsedScale, t)!;
    const basePairW = 132.0;
    const basePairH = 54.0;
    final pairW = basePairW * scale;
    final pairH = basePairH * scale;

    const startX = 16.0;
    final endX = (width - pairW) / 2.0;
    final pairX = lerpDouble(startX, endX, t)!;

    final startY = currentH - _kSheetLipHeight - 86.0;
    final endY = topPad + (_kTopBarHeight - pairH) / 2.0;
    final pairY = lerpDouble(startY, endY, t)!;

    return SizedBox(
      height: currentH,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Background photo or dreamy starry couple sky
          if (bgUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: bgUrl,
              fit: BoxFit.cover,
              placeholder: (_, __) => const _DefaultCoupleSky(),
              errorWidget: (_, __, ___) => const _DefaultCoupleSky(),
            )
          else
            const _DefaultCoupleSky(),

          // 2. Top & bottom readability scrims (darkens softly as header collapses)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: lerpDouble(0.32, 0.56, t)!),
                  Colors.black.withValues(alpha: lerpDouble(0.05, 0.42, t)!),
                  Colors.black.withValues(alpha: lerpDouble(0.58, 0.65, t)!),
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),

          // 3. Top pinned bar: Back + "My Home" (fades) + "More"
          Positioned(
            top: topPad,
            left: 4,
            right: 8,
            height: _kTopBarHeight,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                  onPressed: onBack,
                ),
                Opacity(
                  opacity: fadeOut,
                  child: const Text(
                    'My Home',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                const Spacer(),
                if (onMore != null)
                  TextButton(
                    onPressed: onMore,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Text(
                          'More',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 15.5,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                          ),
                        ),
                        if (state.needsAnswer)
                          Positioned(
                            right: -7,
                            top: -2,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: Color(0xFFE11D48),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // 4. Date pill ("You and Partner became a couple on YYYY/MM/DD")
          if (fadeOut > 0.02)
            Positioned(
              top: topPad + _kTopBarHeight,
              left: 20,
              right: 20,
              child: IgnorePointer(
                child: Opacity(
                  opacity: fadeOut,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.36),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        couple.isMember
                            ? 'You and ${couple.partner.fullName} became a couple on ${_ymd(couple.since)}'
                            : '${state.person.fullName} and ${couple.partner.fullName} became a couple on ${_ymd(couple.since)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 5. "We have been together for X days" (bottom-left, fades on scroll)
          if (fadeOut > 0.02)
            Positioned(
              left: 16,
              bottom: _kSheetLipHeight + 10,
              right: 142,
              child: IgnorePointer(
                child: Opacity(
                  opacity: fadeOut,
                  child: RichText(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: const TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                        shadows: [
                          Shadow(color: Color(0xAA000000), blurRadius: 4),
                        ],
                      ),
                      children: [
                        const TextSpan(text: 'We have been together for '),
                        TextSpan(
                          text: formatCount(days),
                          style: const TextStyle(
                            color: Color(0xFFF5C14E),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(text: days == 1 ? ' day' : ' days'),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // 6. Love Pts & Blessing stacked pills (bottom-right, fades on scroll)
          if (fadeOut > 0.02)
            Positioned(
              right: 14,
              bottom: _kSheetLipHeight + 12,
              child: IgnorePointer(
                ignoring: fadeOut < 0.25,
                child: Opacity(
                  opacity: fadeOut,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _HeroStatPill(
                        badge: _LoveLevelBadge(level: couple.loveLevel),
                        label: 'Love Pts',
                        value: '${couple.lovePts}',
                        onTap: onTapLovePts,
                      ),
                      const SizedBox(height: 8),
                      _HeroStatPill(
                        badge: const _BlessingGiftBadge(),
                        label: 'Blessing',
                        value: '${couple.blessingValue}',
                        onTap: onTapBlessing,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 7. Curved starry top lip of the purple sheet
          Positioned(
            left: 0,
            right: 0,
            bottom: -1,
            height: _kSheetLipHeight + 1,
            child: const CustomPaint(
              painter: _StarrySheetLipPainter(),
            ),
          ),

          // 8. Scroll-animated pair of avatars with central glowing ring
          Positioned(
            left: pairX,
            top: pairY,
            width: pairW,
            height: pairH,
            child: FittedBox(
              fit: BoxFit.contain,
              child: _CoupleAvatarRingPair(
                left: state.person,
                right: couple.partner,
                ringKey: couple.ringKey,
                onTapLeft: () => onTapPerson(state.person),
                onTapRight: () => onTapPerson(couple.partner),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_CoupleHeroDelegate old) =>
      old.state != state ||
      old.couple != couple ||
      old.topPad != topPad ||
      old.minExtent != minExtent ||
      old.maxExtent != maxExtent;
}

class _CoupleAvatarRingPair extends StatelessWidget {
  const _CoupleAvatarRingPair({
    required this.left,
    required this.right,
    required this.ringKey,
    required this.onTapLeft,
    required this.onTapRight,
  });

  final GiftPerson left;
  final GiftPerson right;
  final String ringKey;
  final VoidCallback onTapLeft;
  final VoidCallback onTapRight;

  @override
  Widget build(BuildContext context) {
    final art = CoupleRingArt.of(ringKey);
    return SizedBox(
      width: 132,
      height: 54,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            child: _FramedFace(person: left, onTap: onTapLeft),
          ),
          Positioned(
            right: 0,
            child: _FramedFace(person: right, onTap: onTapRight),
          ),
          IgnorePointer(
            child: CoupleRingPicture(
              ringKey: ringKey,
              height: 46,
              width: 46 * art.ringAspect,
            ),
          ),
        ],
      ),
    );
  }
}

class _FramedFace extends StatelessWidget {
  const _FramedFace({required this.person, required this.onTap});

  final GiftPerson person;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(1.8),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: PersonPicture(person: person, radius: 24),
        ),
      );
}

class _HeroStatPill extends StatelessWidget {
  const _HeroStatPill({
    required this.badge,
    required this.label,
    required this.value,
    this.onTap,
  });

  final Widget badge;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onTap!();
              },
        child: Container(
          width: 112,
          padding: const EdgeInsets.fromLTRB(4, 3, 12, 3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.44),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              badge,
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.86),
                        height: 1.1,
                      ),
                    ),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.15,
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

class _LoveLevelBadge extends StatelessWidget {
  const _LoveLevelBadge({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Icon(
              Icons.favorite_rounded,
              size: 22,
              color: Color(0xFFFF6B9D),
            ),
            Text(
              'Lv$level',
              style: const TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 8.5,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                shadows: [Shadow(color: Color(0xAA881337), blurRadius: 2)],
              ),
            ),
          ],
        ),
      );
}

class _BlessingGiftBadge extends StatelessWidget {
  const _BlessingGiftBadge();

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: const Icon(
          Icons.card_giftcard_rounded,
          size: 18,
          color: Color(0xFFF43F5E),
        ),
      );
}

class _DefaultCoupleSky extends StatelessWidget {
  const _DefaultCoupleSky();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF172356),
              Color(0xFF282069),
              Color(0xFF3E2978),
              Color(0xFF181A44),
            ],
          ),
        ),
        child: CustomPaint(painter: const _SkyStarsPainter()),
      );
}

class _SkyStarsPainter extends CustomPainter {
  const _SkyStarsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.25, -0.2),
        radius: 0.85,
        colors: [
          const Color(0x4438BDF8),
          const Color(0x00172356),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glow);

    const stars = [
      (0.14, 0.22, 1.4), (0.31, 0.16, 1.1), (0.58, 0.26, 1.6),
      (0.76, 0.18, 1.3), (0.87, 0.34, 1.0), (0.22, 0.44, 1.2),
      (0.68, 0.48, 1.5), (0.45, 0.36, 1.0), (0.82, 0.62, 1.2),
    ];
    final p = Paint()..color = Colors.white.withValues(alpha: 0.55);
    for (final (fx, fy, r) in stars) {
      canvas.drawCircle(Offset(size.width * fx, size.height * fy), r, p);
    }
  }

  @override
  bool shouldRepaint(_SkyStarsPainter old) => false;
}

/// Paints the rounded starry top border of the purple My Home sheet.
class _StarrySheetLipPainter extends CustomPainter {
  const _StarrySheetLipPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndCorners(
      Rect.fromLTWH(0, 0, size.width, size.height + 24),
      topLeft: const Radius.circular(24),
      topRight: const Radius.circular(24),
    );
    final fill = Paint()..color = const Color(0xFF211B52);
    canvas.drawRRect(rrect, fill);

    // Subtle starry lavender sheen along the rounded top rim
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = const LinearGradient(
        colors: [
          Color(0x88A5B4FC),
          Color(0xCCDDD6FE),
          Color(0x66818CF8),
          Color(0xDDE0E7FF),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, rim);

    // Crisp 4-point sparkles along the top lip
    final starPaint = Paint()..color = Colors.white.withValues(alpha: 0.92);
    final haloPaint = Paint()
      ..color = const Color(0x99C4B5FD)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    for (final (fx, fy, r) in const [
      (0.03, 0.68, 4.5),
      (0.68, 0.28, 3.8),
      (0.97, 0.72, 5.5),
    ]) {
      final path = _star(size.width * fx, size.height * fy, r);
      canvas.drawPath(path, haloPaint);
      canvas.drawPath(path, starPaint);
    }
  }

  Path _star(double cx, double cy, double r) {
    final i = r * 0.24;
    return Path()
      ..moveTo(cx, cy - r)
      ..quadraticBezierTo(cx + i, cy - i, cx + r, cy)
      ..quadraticBezierTo(cx + i, cy + i, cx, cy + r)
      ..quadraticBezierTo(cx - i, cy + i, cx - r, cy)
      ..quadraticBezierTo(cx - i, cy - i, cx, cy - r)
      ..close();
  }

  @override
  bool shouldRepaint(_StarrySheetLipPainter old) => false;
}

class _HomeTabBar extends StatelessWidget {
  const _HomeTabBar({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  static const _tabs = [
    'Ring Box',
    'Exclusive Relationship Card',
    'Recent Gifts',
  ];

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++) ...[
                if (i > 0) const SizedBox(width: 18),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelect(i);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _tabs[i],
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 13.8,
                          fontWeight:
                              selected == i ? FontWeight.w700 : FontWeight.w500,
                          color: selected == i
                              ? Colors.white
                              : const Color(0xFF9C95C6),
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: selected == i ? 16 : 0,
                        height: 3,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
}

class _RingBoxTab extends StatelessWidget {
  const _RingBoxTab({
    required this.couple,
    required this.onChange,
    required this.onTapRing,
  });

  final Couple couple;
  final VoidCallback? onChange;
  final ValueChanged<CoupleOwnedRing> onTapRing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Rings: ${couple.totalRings}',
                  style: const TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFFB4AED8),
                  ),
                ),
                const Spacer(),
                if (onChange != null)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      onChange!();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: const Text(
                        'Change',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 22,
              runSpacing: 22,
              children: [
                for (final ring in couple.rings)
                  _RingBoxTile(ring: ring, onTap: () => onTapRing(ring)),
              ],
            ),
          ],
        ),
      );
}

class _RingBoxTile extends StatelessWidget {
  const _RingBoxTile({required this.ring, required this.onTap});

  final CoupleOwnedRing ring;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final art = CoupleRingArt.of(ring.key);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 92,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 72,
              height: 68,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  CoupleRingPicture(
                    ringKey: ring.key,
                    height: 62,
                    width: 62 * art.ringAspect,
                  ),
                  if (ring.equipped)
                    Positioned(
                      left: -2,
                      top: 0,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: art.dialogAccent,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.4),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  Positioned(
                    right: -4,
                    bottom: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'x${ring.count}',
                        style: const TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.34),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.diamond_outlined,
                    size: 11,
                    color: art.cardLabelColor,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '${ring.charmPts}',
                    style: const TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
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

class _RelationshipCardTab extends StatelessWidget {
  const _RelationshipCardTab({required this.state, required this.couple});

  final CoupleState state;
  final Couple couple;

  @override
  Widget build(BuildContext context) {
    final days = couple.daysAt(DateTime.now());
    final art = CoupleRingArt.of(couple.ringKey);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: art.cardGradient,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: art.cardBorderColor.withValues(alpha: 0.45),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: art.cardGlowColor.withValues(alpha: 0.16),
              blurRadius: 18,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Column(
          children: [
            Text(
              'EXCLUSIVE RELATIONSHIP CARD',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: art.cardLabelColor,
              ),
            ),
            const SizedBox(height: 16),
            CoupleRingButton(
              state: state,
              size: 56,
              onTap: () {},
            ),
            const SizedBox(height: 16),
            Text(
              '${state.person.fullName} & ${couple.partner.fullName}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${formatCount(days)} ${days == 1 ? 'day' : 'days'} together · Love Pts ${formatCount(couple.lovePts)}',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.78),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentGiftsTab extends StatelessWidget {
  const _RecentGiftsTab({required this.couple, required this.onSendBlessing});

  final Couple couple;
  final VoidCallback onSendBlessing;

  @override
  Widget build(BuildContext context) {
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: Row(
        children: [
          Text(
            'Blessing Pts: ${formatCount(couple.blessingValue)}',
            style: const TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Color(0xFFB4AED8),
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              onSendBlessing();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFEC4899), Color(0xFFF43F5E)],
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Text(
                'Send Blessing',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (couple.giftsHidden) {
      return Column(
        children: [
          header,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 36,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
                const SizedBox(height: 10),
                Text(
                  'Only the couple can view recent gifts',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 13.5,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (couple.recentGifts.isEmpty) {
      return Column(
        children: [
          header,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Column(
              children: [
                Icon(
                  Icons.card_giftcard_rounded,
                  size: 36,
                  color: Colors.white.withValues(alpha: 0.45),
                ),
                const SizedBox(height: 10),
                Text(
                  'No gifts or blessings yet',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 13.5,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        header,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (final g in couple.recentGifts)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.card_giftcard_rounded,
                        color: Color(0xFFF472B6),
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${g.giftName} x${g.quantity}',
                              style: const TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              '${g.senderName} to ${g.receiverName}',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const KatsCoinIcon(size: 13),
                          const SizedBox(width: 4),
                          Text(
                            formatCount(g.coins),
                            style: const TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SendBlessingSheet extends StatefulWidget {
  const _SendBlessingSheet({
    required this.username,
    required this.gifts,
    required this.service,
  });

  final String username;
  final List<CoupleBlessingGift> gifts;
  final CoupleService service;

  @override
  State<_SendBlessingSheet> createState() => _SendBlessingSheetState();
}

class _SendBlessingSheetState extends State<_SendBlessingSheet> {
  int _selected = 0;
  bool _busy = false;
  String? _error;

  IconData _iconFor(String key) => switch (key) {
        'rose' => Icons.local_florist_rounded,
        'bouquet' => Icons.favorite_rounded,
        'fireworks' => Icons.auto_awesome_rounded,
        'castle' => Icons.castle_rounded,
        _ => Icons.card_giftcard_rounded,
      };

  Color _colorFor(String key) => switch (key) {
        'rose' => const Color(0xFFF43F5E),
        'bouquet' => const Color(0xFFEC4899),
        'fireworks' => const Color(0xFFF59E0B),
        'castle' => const Color(0xFF38BDF8),
        _ => const Color(0xFFEC4899),
      };

  Future<void> _send() async {
    if (_busy || widget.gifts.isEmpty) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.sendBlessing(
        widget.username,
        widget.gifts[_selected],
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on CoupleException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final gift = widget.gifts[_selected];
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.page,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        22,
        20,
        18 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Send a Blessing',
            style: taskText(16.5, colors.text, FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Increases Love Pts and Blessing Pts in this Home.',
            textAlign: TextAlign.center,
            style: taskText(12.5, colors.muted, FontWeight.w500),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (var i = 0; i < widget.gifts.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: _busy ? null : () => setState(() => _selected = i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _selected == i
                            ? colors.accent.withValues(alpha: 0.12)
                            : colors.line.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _selected == i
                              ? colors.accent
                              : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _iconFor(widget.gifts[i].key),
                            size: 26,
                            color: _colorFor(widget.gifts[i].key),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 28,
                            child: Center(
                              child: Text(
                                widget.gifts[i].name,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: taskText(
                                  10.5,
                                  colors.text,
                                  FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const KatsCoinIcon(size: 11),
                              const SizedBox(width: 2),
                              Text(
                                formatCount(widget.gifts[i].price),
                                style: taskText(
                                  11,
                                  colors.muted,
                                  FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: taskText(12, const Color(0xFFDC2626), FontWeight.w600),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: TaskButton(
              label:
                  'Send ${gift.name} (+${formatCount(gift.blessingPts)} Pts)',
              filled: true,
              busy: _busy,
              onPressed: _busy ? null : _send,
            ),
          ),
        ],
      ),
    );
  }
}

class _BreakupNoticeBanner extends StatelessWidget {
  const _BreakupNoticeBanner({
    required this.breakup,
    required this.busy,
    required this.onCancel,
    required this.onAgree,
  });

  final CoupleBreakup breakup;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onAgree;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFE11D48).withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFE11D48).withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                breakup.byMe
                    ? 'You requested a divorce.'
                    : 'Your partner wants to divorce.',
                style: const TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
            TextButton(
              onPressed: busy ? null : (breakup.byMe ? onCancel : onAgree),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: const Color(0xFFE11D48),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                breakup.byMe ? 'Stay together' : 'Agree',
                style: const TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
}
