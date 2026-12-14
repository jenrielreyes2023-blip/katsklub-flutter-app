import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({
    required this.child,
    super.key,
  });

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  )..repeat(reverse: true);

  late final Animation<double> _opacity = Tween<double>(
    begin: 0.45,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: widget.child,
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    required this.width,
    required this.height,
    this.radius = 12,
    super.key,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE6EBF2),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class PostSkeletonCard extends StatelessWidget {
  const PostSkeletonCard({
    this.variant = 0,
    super.key,
  });

  final int variant;

  @override
  Widget build(BuildContext context) {
    final normalizedVariant = variant % 4;
    final nameWidth = switch (normalizedVariant) {
      0 => 132.0,
      1 => 104.0,
      2 => 148.0,
      _ => 118.0,
    };
    final metaWidth = switch (normalizedVariant) {
      0 => 84.0,
      1 => 62.0,
      2 => 96.0,
      _ => 74.0,
    };
    final lineTwoWidth = switch (normalizedVariant) {
      0 => 248.0,
      1 => 212.0,
      2 => 272.0,
      _ => 186.0,
    };
    final lineThreeWidth = switch (normalizedVariant) {
      0 => 158.0,
      1 => 136.0,
      2 => 192.0,
      _ => 124.0,
    };
    final mediaHeight = switch (normalizedVariant) {
      0 => 220.0,
      1 => 248.0,
      2 => 192.0,
      _ => 234.0,
    };
    final topRightChipWidth = switch (normalizedVariant) {
      0 => 56.0,
      1 => 72.0,
      2 => 48.0,
      _ => 64.0,
    };
    final actionOneWidth = switch (normalizedVariant) {
      0 => 68.0,
      1 => 76.0,
      2 => 60.0,
      _ => 84.0,
    };
    final actionTwoWidth = switch (normalizedVariant) {
      0 => 78.0,
      1 => 66.0,
      2 => 88.0,
      _ => 72.0,
    };
    final actionThreeWidth = switch (normalizedVariant) {
      0 => 64.0,
      1 => 54.0,
      2 => 70.0,
      _ => 62.0,
    };

    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SkeletonPulse(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Row(
                children: [
                  SkeletonBox(
                    width: normalizedVariant == 2 ? 42 : 44,
                    height: normalizedVariant == 2 ? 42 : 44,
                    radius: normalizedVariant == 2 ? 21 : 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: nameWidth, height: 14, radius: 7),
                        const SizedBox(height: 8),
                        SkeletonBox(width: metaWidth, height: 11, radius: 6),
                      ],
                    ),
                  ),
                  SkeletonBox(
                    width: normalizedVariant == 1 ? 18 : 22,
                    height: normalizedVariant == 1 ? 18 : 22,
                    radius: normalizedVariant == 1 ? 9 : 11,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SkeletonBox(width: double.infinity, height: 13, radius: 7),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SkeletonBox(width: lineTwoWidth, height: 12, radius: 7),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SkeletonBox(width: lineThreeWidth, height: 12, radius: 7),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              height: mediaHeight,
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF2D2E30)
                    : const Color(0xFFE6EBF2),
                borderRadius: BorderRadius.zero,
              ),
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, right: 12),
                  child: SkeletonBox(
                    width: topRightChipWidth,
                    height: 18,
                    radius: 9,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: Row(
                children: [
                  SkeletonBox(width: actionOneWidth, height: 18, radius: 9),
                  const SizedBox(width: 12),
                  SkeletonBox(width: actionTwoWidth, height: 18, radius: 9),
                  const SizedBox(width: 12),
                  SkeletonBox(width: actionThreeWidth, height: 18, radius: 9),
                  const Spacer(),
                  SkeletonBox(
                    width: normalizedVariant == 3 ? 22 : 24,
                    height: normalizedVariant == 3 ? 22 : 24,
                    radius: normalizedVariant == 3 ? 11 : 12,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Divider(
              height: 1,
              thickness: 0.5,
              color: Color(0x14111827),
            ),
          ],
        ),
      ),
    );
  }
}

class StorySkeletonRow extends StatelessWidget {
  const StorySkeletonRow({
    this.count = 5,
    super.key,
  });

  final int count;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPadding = 12.h;
    final bottomPadding = 6.h;
    final rowHeight = 54.w + 4.h + 14.sp + topPadding + bottomPadding;
    return SizedBox(
      height: rowHeight,
      child: ListView.separated(
        padding: EdgeInsets.only(
          left: 10.w,
          right: 10.w,
          top: topPadding,
          bottom: bottomPadding,
        ),
        scrollDirection: Axis.horizontal,
        itemCount: count,
        separatorBuilder: (_, __) => SizedBox(width: 6.w),
        itemBuilder: (context, index) {
          final avatarSize = 52.w;
          final labelWidth = switch (index % 4) {
            0 => 46.w,
            1 => 38.w,
            2 => 42.w,
            _ => 36.w,
          };

          return SkeletonPulse(
            child: SizedBox(
              width: 62.w,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: avatarSize,
                    height: avatarSize,
                    padding: EdgeInsets.all(2.5.r),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF3E4042)
                            : const Color(0xFFE5E7EB),
                        width: 2.w,
                      ),
                    ),
                    child: Container(
                      padding: EdgeInsets.all(2.r),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Theme.of(context).colorScheme.surface,
                      ),
                      child: ClipOval(
                        child: SkeletonBox(
                          width: avatarSize,
                          height: avatarSize,
                          radius: avatarSize / 2,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 4.h),
                  SkeletonBox(width: labelWidth, height: 10.h, radius: 5.r),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class ProfileSkeleton extends StatelessWidget {
  const ProfileSkeleton({
    this.hasBackButton = true,
    this.hasActions = true,
    super.key,
  });

  final bool hasBackButton;
  final bool hasActions;

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final coverHeight = topPadding + 140;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        top: false,
        child: SkeletonPulse(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Edge-to-edge cover + floating mock bar + overlapping avatar
                SizedBox(
                  height: coverHeight + 36,
                  width: double.infinity,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: coverHeight,
                        child: SkeletonBox(
                          width: double.infinity,
                          height: coverHeight,
                          radius: 0,
                        ),
                      ),
                      Positioned(
                        top: topPadding + 8,
                        left: 16,
                        right: 16,
                        child: Row(
                          children: [
                            if (hasBackButton) ...[
                              const SkeletonBox(width: 34, height: 34, radius: 17),
                              const SizedBox(width: 10),
                            ],
                            const SkeletonBox(width: 110, height: 18, radius: 9),
                            const Spacer(),
                            const SkeletonBox(width: 72, height: 32, radius: 16),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 16,
                        top: coverHeight - 36,
                        child: const SkeletonBox(width: 72, height: 72, radius: 36),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Display Name
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SkeletonBox(width: 140, height: 16, radius: 8),
                ),
                const SizedBox(height: 8),
                // Bio lines
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(width: 260, height: 12, radius: 6),
                      SizedBox(height: 6),
                      SkeletonBox(width: 180, height: 12, radius: 6),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Metadata
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      SkeletonBox(width: 16, height: 16, radius: 8),
                      SizedBox(width: 8),
                      SkeletonBox(width: 100, height: 12, radius: 6),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Action Buttons (Follow / Message)
                if (hasActions) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(child: const SkeletonBox(width: double.infinity, height: 38, radius: 8)),
                        const SizedBox(width: 8),
                        Expanded(child: const SkeletonBox(width: double.infinity, height: 38, radius: 8)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
                // Tab Bar Mock
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(4, (index) => SkeletonBox(
                      width: index == 0 ? 56 : 48,
                      height: 18,
                      radius: 9,
                    )),
                  ),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1, thickness: 0.5, color: Color(0x14111827)),
                const SizedBox(height: 16),
                // Mock Posts List
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 2,
                  itemBuilder: (context, index) => PostSkeletonCard(variant: index),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

