import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../models/daily_reward_item.dart';
import '../services/daily_rewards_service.dart';
import '../services/game_sound_service.dart';
import '../widgets/user_avatar_with_frame.dart';

class DailyRewardsOverlay extends StatefulWidget {
  const DailyRewardsOverlay({
    super.key,
    this.initialStatus,
  });

  final DailyRewardsStatus? initialStatus;

  static Future<void> show(
    BuildContext context, {
    DailyRewardsStatus? initialStatus,
  }) async {
    await showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'DailyRewardsOverlay',
      barrierColor: Colors.black.withValues(alpha: 0.68),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (ctx, anim1, anim2) => DailyRewardsOverlay(
        initialStatus: initialStatus,
      ),
      transitionBuilder: (ctx, anim1, anim2, child) {
        final curved = CurvedAnimation(
          parent: anim1,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeIn,
        );
        return ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
          child: FadeTransition(
            opacity: anim1,
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<DailyRewardsOverlay> createState() => _DailyRewardsOverlayState();
}

class _DailyRewardsOverlayState extends State<DailyRewardsOverlay> {
  final DailyRewardsService _rewardsService = DailyRewardsService();
  DailyRewardsStatus? _status;
  bool _isLoading = true;
  bool _isClaiming = false;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    if (_status != null) {
      _isLoading = false;
    }
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    if (_status == null && mounted) {
      setState(() => _isLoading = true);
    }
    final fetched = await _rewardsService.getDailyRewardsStatus();
    if (mounted) {
      setState(() {
        if (fetched != null) _status = fetched;
        _isLoading = false;
      });
    }
  }

  Future<void> _claimToday() async {
    if (_isClaiming || _status == null || !_status!.canClaimToday) return;
    HapticFeedback.mediumImpact();

    setState(() => _isClaiming = true);
    try {
      final res = await _rewardsService.claimDailyReward();
      if (!mounted) return;

      if (res != null && res.ok && res.reward != null) {
        GameSoundService.playCorrect();
        if (res.reward!.type == 'avatar_frame' && res.reward!.path != null) {
          equippedAdminFrameNotifier.value = res.reward!.path!;
        }

        await _showClaimCelebration(res.reward!, res.coinsBalance);
        await _loadStatus();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res?.error ?? res?.message ?? 'Failed to claim reward',
            ),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
        await _loadStatus();
      }
    } finally {
      if (mounted) {
        setState(() => _isClaiming = false);
      }
    }
  }

  Future<void> _showClaimCelebration(
    ClaimedReward reward,
    double balance,
  ) async {
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _ClaimCelebrationDialog(
        reward: reward,
        newBalance: balance,
        isAdmin: _status?.isAdmin ?? false,
      ),
    );
  }

  List<DailyRewardDay> _effectiveRewards() {
    if (_status != null && _status!.rewards.length >= 7) {
      return _status!.rewards;
    }
    return const [
      DailyRewardDay(
        day: 1,
        type: 'avatar_frame',
        title: 'Magical Potion Animated Frame',
        description: '3-day animated frame',
        durationDays: 3,
        icon: 'frame',
        badge: '3 DAYS',
        isToday: true,
      ),
      DailyRewardDay(
        day: 2,
        type: 'coins',
        title: 'KatsCoins',
        description: '10-25 KatsCoins',
        coinsRange: [10, 25],
        icon: 'coins',
        badge: 'COINS',
        isLocked: true,
      ),
      DailyRewardDay(
        day: 3,
        type: 'coins',
        title: 'KatsCoins',
        description: '15-30 KatsCoins',
        coinsRange: [15, 30],
        icon: 'coins',
        badge: 'COINS',
        isLocked: true,
      ),
      DailyRewardDay(
        day: 4,
        type: 'coins',
        title: 'KatsCoins',
        description: '20-40 KatsCoins',
        coinsRange: [20, 40],
        icon: 'coins',
        badge: 'COINS',
        isLocked: true,
      ),
      DailyRewardDay(
        day: 5,
        type: 'mystery_theme_frame',
        title: 'Frame or Postcard Theme',
        description: 'Random Theme or Frame',
        durationDays: 5,
        icon: 'postcard',
        badge: '5 DAYS',
        isLocked: true,
      ),
      DailyRewardDay(
        day: 6,
        type: 'coins',
        title: 'KatsCoins',
        description: '30-50 KatsCoins',
        coinsRange: [30, 50],
        icon: 'coins',
        badge: 'COINS',
        isLocked: true,
      ),
      DailyRewardDay(
        day: 7,
        type: 'profile_effect',
        title: 'Profile Effect',
        description: 'Grand Mystery Gift',
        durationDays: 7,
        icon: 'effect',
        badge: '7 DAYS',
        isLocked: true,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cardWidth = 328.w;
    final headerTopOffset = 94.h;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: cardWidth + 24.w,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              // 1. Main white card with soft warm cream/peach outer rim
              Padding(
                padding: EdgeInsets.only(top: headerTopOffset),
                child: Container(
                  width: cardWidth,
                  padding: EdgeInsets.all(6.r),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFE6CC),
                    borderRadius: BorderRadius.circular(28.r),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.36),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22.r),
                    ),
                    padding: EdgeInsets.fromLTRB(14.w, 34.h, 14.w, 18.h),
                    child: _isLoading && _status == null
                        ? SizedBox(
                            height: 250.h,
                            child: const Center(
                              child: CircularProgressIndicator(
                                color: Color(0xFFFF883E),
                                strokeWidth: 2.6,
                              ),
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildSevenDayGrid(),
                              SizedBox(height: 18.h),
                              _buildClaimButton(),
                            ],
                          ),
                  ),
                ),
              ),

              // 2. Kawaii Cat Mascot + Clouds + Gift + Coins + Balloons topper
              Positioned(
                top: 0,
                child: IgnorePointer(
                  child: Image.asset(
                    'assets/images/daily_rewards_cat_header.png',
                    width: 248.w,
                    height: 112.h,
                    fit: BoxFit.contain,
                  ),
                ),
              ),

              // 3. Curved 3D Coral-Orange "Weekly Rewards" Ribbon overlapping card top
              Positioned(
                top: headerTopOffset - 18.h,
                child: _WeeklyRewardsRibbon(
                  width: cardWidth - 10.w,
                  height: 44.h,
                  title: 'Weekly Rewards',
                ),
              ),

              // 4. Floating circular white-outlined close (X) button outside top-right
              Positioned(
                top: 26.h,
                right: 10.w,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop();
                  },
                  child: Container(
                    width: 32.r,
                    height: 32.r,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.22),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.92),
                        width: 1.8,
                      ),
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 18.r,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSevenDayGrid() {
    final rewards = _effectiveRewards();
    final canClaimToday = _status?.canClaimToday ?? false;

    final row1 = rewards.take(4).toList();
    final day5 = rewards[4];
    final day6 = rewards[5];
    final day7 = rewards[6];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Row 1: Day 1 - Day 4 (4 equal cards)
        Row(
          children: [
            for (int i = 0; i < row1.length; i++) ...[
              Expanded(
                child: _buildDayCard(
                  row1[i],
                  canClaimToday: canClaimToday,
                ),
              ),
              if (i < row1.length - 1) SizedBox(width: 8.w),
            ],
          ],
        ),
        SizedBox(height: 9.h),
        // Row 2: Day 5, Day 6, and wide Day 7 (Mystery Gift spanning 2 columns)
        Row(
          children: [
            Expanded(
              flex: 1,
              child: _buildDayCard(day5, canClaimToday: canClaimToday),
            ),
            SizedBox(width: 8.w),
            Expanded(
              flex: 1,
              child: _buildDayCard(day6, canClaimToday: canClaimToday),
            ),
            SizedBox(width: 8.w),
            Expanded(
              flex: 2,
              child: _buildDay7WideCard(day7, canClaimToday: canClaimToday),
            ),
          ],
        ),
      ],
    );
  }

  String _shortValueLabel(DailyRewardDay item) {
    if (item.type == 'coins') {
      if (item.coinsRange != null && item.coinsRange!.length == 2) {
        return '${item.coinsRange![0]}-${item.coinsRange![1]}';
      }
      return 'Coins';
    }
    if (item.type == 'avatar_frame') return 'Frame';
    if (item.type == 'mystery_theme_frame') return 'Mystery';
    if (item.type == 'profile_effect') return 'Mystery Gift';
    return item.title;
  }

  Widget _buildDayCard(
    DailyRewardDay item, {
    required bool canClaimToday,
  }) {
    final isActive = item.isToday && canClaimToday && !item.isClaimed;
    final isClaimed = item.isClaimed;

    final BoxDecoration decoration;
    if (isActive) {
      decoration = BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFA04E), Color(0xFFFF7B35)],
        ),
        borderRadius: BorderRadius.circular(14.r),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF863E).withValues(alpha: 0.34),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      );
    } else if (isClaimed) {
      decoration = BoxDecoration(
        color: const Color(0xFFFFF4EA),
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(
          color: const Color(0xFFFFD8B3),
          width: 1,
        ),
      );
    } else {
      decoration = BoxDecoration(
        color: const Color(0xFFF6F7FA),
        borderRadius: BorderRadius.circular(14.r),
      );
    }

    final dayLabelColor = isActive
        ? Colors.white
        : (isClaimed ? const Color(0xFFCC7A3D) : const Color(0xFF7D8797));
    final valueColor = isActive
        ? Colors.white
        : (isClaimed ? const Color(0xFF22C55E) : const Color(0xFFFF7A35));

    return GestureDetector(
      onTap: isActive && !_isClaiming ? _claimToday : null,
      child: Container(
        height: 98.h,
        decoration: decoration,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 8.h),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Day ${item.day}',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 11.5.sp,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w700,
                    color: dayLabelColor,
                  ),
                ),
                Opacity(
                  opacity: isClaimed ? 0.72 : 1.0,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      _buildRewardGraphic(item, size: 37.r, isActive: isActive),
                      if (isActive)
                        Positioned(
                          right: -6.r,
                          bottom: -4.r,
                          child: _TinySparkleStar(size: 11.r),
                        ),
                    ],
                  ),
                ),
                Text(
                  isClaimed ? 'Claimed' : _shortValueLabel(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: isClaimed ? 10.sp : 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                  ),
                ),
              ],
            ),
            if (isClaimed)
              Positioned(
                top: -2.h,
                right: 0.w,
                child: Icon(
                  Icons.check_circle_rounded,
                  color: const Color(0xFF22C55E),
                  size: 14.r,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDay7WideCard(
    DailyRewardDay item, {
    required bool canClaimToday,
  }) {
    final isActive = item.isToday && canClaimToday && !item.isClaimed;
    final isClaimed = item.isClaimed;

    final BoxDecoration decoration;
    if (isActive) {
      decoration = BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFA04E), Color(0xFFFF7B35)],
        ),
        borderRadius: BorderRadius.circular(14.r),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF863E).withValues(alpha: 0.34),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      );
    } else if (isClaimed) {
      decoration = BoxDecoration(
        color: const Color(0xFFFFF4EA),
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(
          color: const Color(0xFFFFD8B3),
          width: 1,
        ),
      );
    } else {
      decoration = BoxDecoration(
        color: const Color(0xFFF6F7FA),
        borderRadius: BorderRadius.circular(14.r),
      );
    }

    final dayLabelColor = isActive
        ? Colors.white
        : (isClaimed ? const Color(0xFFCC7A3D) : const Color(0xFF7D8797));
    final titleColor = isActive
        ? Colors.white
        : (isClaimed ? const Color(0xFF22C55E) : const Color(0xFFFF7A35));

    return GestureDetector(
      onTap: isActive && !_isClaiming ? _claimToday : null,
      child: Container(
        height: 98.h,
        decoration: decoration,
        padding: EdgeInsets.fromLTRB(10.w, 8.h, 10.w, 8.h),
        child: Stack(
          children: [
            Column(
              children: [
                Text(
                  'Day 7',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 11.5.sp,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w700,
                    color: dayLabelColor,
                  ),
                ),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Opacity(
                        opacity: isClaimed ? 0.72 : 1.0,
                        child: Image.asset(
                          'assets/images/daily_rewards_mystery_gift.png',
                          width: 48.r,
                          height: 48.r,
                          fit: BoxFit.contain,
                        ),
                      ),
                      SizedBox(width: 8.w),
                      Flexible(
                        child: Text(
                          isClaimed ? 'Claimed!' : 'Mystery\nGift',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                            color: titleColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (isClaimed)
              Positioned(
                top: 0,
                right: 0,
                child: Icon(
                  Icons.check_circle_rounded,
                  color: const Color(0xFF22C55E),
                  size: 15.r,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRewardGraphic(
    DailyRewardDay item, {
    required double size,
    required bool isActive,
  }) {
    if (item.type == 'coins') {
      return _GoldStarCoinIcon(size: size);
    }

    if (item.type == 'avatar_frame') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFC084FC), Color(0xFF7C3AED)],
          ),
          border: Border.all(
            color: isActive ? Colors.white : const Color(0xFFFFD66B),
            width: 2.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.25),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          Icons.auto_awesome_rounded,
          color: Colors.white,
          size: size * 0.54,
        ),
      );
    }

    // Day 5: Mystery Frame or Postcard Theme
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF60A5FA), Color(0xFF38BDF8)],
        ),
        border: Border.all(
          color: isActive ? Colors.white : const Color(0xFFFFD66B),
          width: 2.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF38BDF8).withValues(alpha: 0.25),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Icon(
        Icons.card_giftcard_rounded,
        color: Colors.white,
        size: size * 0.54,
      ),
    );
  }

  Widget _buildClaimButton() {
    final canClaim = _status?.canClaimToday ?? false;

    if (canClaim) {
      return GestureDetector(
        onTap: _isClaiming ? null : _claimToday,
        child: Container(
          width: double.infinity,
          height: 46.h,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0xFFFFA54F), Color(0xFFFF8A3C)],
            ),
            borderRadius: BorderRadius.circular(999.r),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFF8C3E).withValues(alpha: 0.36),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Center(
            child: _isClaiming
                ? SizedBox(
                    width: 20.r,
                    height: 20.r,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    'Claim',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white,
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      height: 46.h,
      decoration: BoxDecoration(
        color: const Color(0xFFF1F3F7),
        borderRadius: BorderRadius.circular(999.r),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_rounded,
            color: const Color(0xFF22C55E),
            size: 18.r,
          ),
          SizedBox(width: 7.w),
          Text(
            'Claimed · Resets 12:00 AM PH',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: const Color(0xFF6B7280),
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Curved 3D orange-coral ribbon banner matching the WePlay "Weekly Rewards" header.
class _WeeklyRewardsRibbon extends StatelessWidget {
  const _WeeklyRewardsRibbon({
    required this.width,
    required this.height,
    required this.title,
  });

  final double width;
  final double height;
  final String title;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width + 24.w,
      height: height + 10.h,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RibbonPainter(),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: Text(
              title,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white,
                fontSize: 18.sp,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.2,
                shadows: [
                  Shadow(
                    color: const Color(0xFFB84214).withValues(alpha: 0.35),
                    offset: const Offset(0, 1.5),
                    blurRadius: 3,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RibbonPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bodyH = h * 0.72;
    final tailW = w * 0.11;
    final bodyLeft = tailW * 0.65;
    final bodyRight = w - tailW * 0.65;

    // 1. Left & right swallowtail ends
    final tailPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFF8F49), Color(0xFFFF6E38)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    final leftTail = Path()
      ..moveTo(bodyLeft + 10, h * 0.28)
      ..lineTo(0, h * 0.24)
      ..lineTo(tailW * 0.42, h * 0.56)
      ..lineTo(2, h * 0.90)
      ..lineTo(bodyLeft + 14, h * 0.84)
      ..close();
    canvas.drawPath(leftTail, tailPaint);

    final rightTail = Path()
      ..moveTo(bodyRight - 10, h * 0.28)
      ..lineTo(w, h * 0.24)
      ..lineTo(w - tailW * 0.42, h * 0.56)
      ..lineTo(w - 2, h * 0.90)
      ..lineTo(bodyRight - 14, h * 0.84)
      ..close();
    canvas.drawPath(rightTail, tailPaint);

    // 2. Folded shadow triangles beneath ribbon edges
    final foldPaint = Paint()..color = const Color(0xFFD65124);
    final leftFold = Path()
      ..moveTo(bodyLeft, bodyH)
      ..lineTo(bodyLeft + 14, bodyH)
      ..lineTo(bodyLeft + 14, h * 0.86)
      ..close();
    canvas.drawPath(leftFold, foldPaint);

    final rightFold = Path()
      ..moveTo(bodyRight, bodyH)
      ..lineTo(bodyRight - 14, bodyH)
      ..lineTo(bodyRight - 14, h * 0.86)
      ..close();
    canvas.drawPath(rightFold, foldPaint);

    // 3. Soft drop shadow beneath main ribbon
    final shadowPath = _buildMainBodyPath(bodyLeft, bodyRight, bodyH, 3);
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = const Color(0xFFD95929).withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // 4. Main curved coral-orange front ribbon
    final mainPath = _buildMainBodyPath(bodyLeft, bodyRight, bodyH, 0);
    final mainPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFA556), Color(0xFFFF7E39), Color(0xFFFF6D32)],
        stops: [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(bodyLeft, 0, bodyRight - bodyLeft, bodyH));
    canvas.drawPath(mainPath, mainPaint);

    // 5. Crisp subtle cream highlight along upper curve
    final highlightPath = Path()
      ..moveTo(bodyLeft + 4, 4.5)
      ..quadraticBezierTo(w / 2, 0.5, bodyRight - 4, 4.5);
    canvas.drawPath(
      highlightPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.42)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  Path _buildMainBodyPath(
    double left,
    double right,
    double bodyH,
    double yShift,
  ) {
    final midX = (left + right) / 2;
    return Path()
      ..moveTo(left, 4 + yShift)
      ..quadraticBezierTo(midX, -2 + yShift, right, 4 + yShift)
      ..lineTo(right, bodyH + yShift)
      ..quadraticBezierTo(midX, bodyH - 5 + yShift, left, bodyH + yShift)
      ..close();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Crisp custom-painted gold star-coin matching the glossy WePlay coin icon.
class _GoldStarCoinIcon extends StatelessWidget {
  const _GoldStarCoinIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _GoldStarCoinPainter(),
      ),
    );
  }
}

class _GoldStarCoinPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;

    // Outer warm golden rim
    final rimPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFE57F), Color(0xFFF5A623)],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, rimPaint);

    // Inner recessed gold face
    final innerPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFFCF4B), Color(0xFFF9A825)],
      ).createShader(Rect.fromCircle(center: c, radius: r * 0.80));
    canvas.drawCircle(c, r * 0.80, innerPaint);

    // Subtle inner rim ring
    canvas.drawCircle(
      c,
      r * 0.78,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.07,
    );

    // 4-point cream-white star in center
    final starR = r * 0.50;
    final starInner = r * 0.19;
    final starPath = Path();
    for (int i = 0; i < 8; i++) {
      final angle = (i * math.pi / 4) - (math.pi / 2);
      final rad = i.isEven ? starR : starInner;
      final pt = Offset(c.dx + rad * math.cos(angle), c.dy + rad * math.sin(angle));
      if (i == 0) {
        starPath.moveTo(pt.dx, pt.dy);
      } else {
        starPath.lineTo(pt.dx, pt.dy);
      }
    }
    starPath.close();
    canvas.drawPath(
      starPath,
      Paint()..color = const Color(0xFFFFFBE6),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TinySparkleStar extends StatelessWidget {
  const _TinySparkleStar({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SparkleStarPainter(),
      ),
    );
  }
}

class _SparkleStarPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final inner = r * 0.28;
    final path = Path();
    for (int i = 0; i < 8; i++) {
      final a = (i * math.pi / 4) - math.pi / 2;
      final rad = i.isEven ? r : inner;
      final pt = Offset(c.dx + rad * math.cos(a), c.dy + rad * math.sin(a));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFF8D6));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ClaimCelebrationDialog extends StatelessWidget {
  const _ClaimCelebrationDialog({
    required this.reward,
    required this.newBalance,
    required this.isAdmin,
  });

  final ClaimedReward reward;
  final double newBalance;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 296.w,
          padding: EdgeInsets.all(6.r),
          decoration: BoxDecoration(
            color: const Color(0xFFFFE6CC),
            borderRadius: BorderRadius.circular(26.r),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 22.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20.r),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (reward.type == 'coins')
                  _GoldStarCoinIcon(size: 62.r)
                else
                  Image.asset(
                    'assets/images/daily_rewards_mystery_gift.png',
                    width: 68.r,
                    height: 68.r,
                    fit: BoxFit.contain,
                  ),
                SizedBox(height: 12.h),
                Text(
                  'CONGRATULATIONS!',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFFFF7A35),
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  reward.title,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFF1F2937),
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w900,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8.h),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 7.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6F7FA),
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Text(
                    reward.description,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF6B7280),
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                if (reward.type == 'coins') ...[
                  SizedBox(height: 8.h),
                  Text(
                    'New Balance: ${newBalance.toStringAsFixed(0)} KC',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFFF59E0B),
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ] else ...[
                  SizedBox(height: 8.h),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4EA),
                      borderRadius: BorderRadius.circular(10.r),
                      border: Border.all(color: const Color(0xFFFFD8B3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          color: const Color(0xFFFF7A35),
                          size: 13.r,
                        ),
                        SizedBox(width: 5.w),
                        Text(
                          'Stored in KatShop > Owned tab',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFFCC5F24),
                            fontSize: 10.5.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                SizedBox(height: 18.h),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: double.infinity,
                    height: 44.h,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFFA54F), Color(0xFFFF8235)],
                      ),
                      borderRadius: BorderRadius.circular(999.r),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFFF8C3E).withValues(alpha: 0.34),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'Awesome!',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
