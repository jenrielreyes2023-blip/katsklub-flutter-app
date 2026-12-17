import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Translates a [LinearGradient] horizontally across the widget bounds
/// to produce a smooth left-to-right Facebook-style shimmer wave.
class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform(this.slidePercent);

  final double slidePercent;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * slidePercent, 0.0, 0.0);
  }
}

/// Smooth Facebook-style left-to-right diagonal shimmer wave.
/// Uses [BlendMode.srcATop] with a subtle translucent sheen so only opaque
/// skeleton shapes receive the sweep while transparent gaps stay untouched.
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
    duration: const Duration(milliseconds: 1450),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlightColor = isDark
        ? Colors.white.withValues(alpha: 0.095)
        : Colors.white.withValues(alpha: 0.55);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          // Sweep from -1.2 to +2.2 so there is a soft calm breath between waves
          final slide = -1.2 + (_controller.value * 3.4);
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) {
              return LinearGradient(
                begin: const Alignment(-1.0, -0.25),
                end: const Alignment(1.0, 0.25),
                colors: [
                  Colors.transparent,
                  highlightColor,
                  Colors.transparent,
                ],
                stops: const [0.18, 0.5, 0.82],
                tileMode: TileMode.clamp,
                transform: _SlidingGradientTransform(slide),
              ).createShader(bounds);
            },
            child: child,
          );
        },
      ),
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

  static Color fillColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? const Color(0xFF222429) : const Color(0xFFE4E6EB);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: fillColor(context),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonPulse(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 0),
                  child: Row(
                    children: [
                      const SkeletonBox(
                        width: 40,
                        height: 40,
                        radius: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SkeletonBox(width: nameWidth, height: 12, radius: 6),
                            const SizedBox(height: 6),
                            SkeletonBox(width: metaWidth, height: 10, radius: 5),
                          ],
                        ),
                      ),
                      const SkeletonBox(width: 20, height: 10, radius: 5),
                    ],
                  ),
                ),
                SizedBox(height: 8.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: const SkeletonBox(
                    width: double.infinity,
                    height: 11,
                    radius: 6,
                  ),
                ),
                const SizedBox(height: 7),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: SkeletonBox(width: lineTwoWidth, height: 11, radius: 6),
                ),
                const SizedBox(height: 7),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: SkeletonBox(width: lineThreeWidth, height: 11, radius: 6),
                ),
                SizedBox(height: 10.h),
                SkeletonBox(
                  width: double.infinity,
                  height: mediaHeight,
                  radius: 0,
                ),
                SizedBox(height: 10.h),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: const Row(
                    children: [
                      SkeletonBox(width: 44, height: 14, radius: 7),
                      SizedBox(width: 16),
                      SkeletonBox(width: 44, height: 14, radius: 7),
                      SizedBox(width: 16),
                      SkeletonBox(width: 36, height: 14, radius: 7),
                      Spacer(),
                      SkeletonBox(width: 20, height: 16, radius: 6),
                    ],
                  ),
                ),
                SizedBox(height: 10.h),
              ],
            ),
          ),
          Divider(
            height: 0.8,
            thickness: 0.8,
            color: isDark ? const Color(0xFF23252A) : const Color(0xFFE5E7EB),
          ),
        ],
      ),
    );
  }
}

class PostDetailSkeleton extends StatelessWidget {
  const PostDetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: CustomScrollView(
        physics: const NeverScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 10.h, 16, 0),
              child: const Row(
                children: [
                  SkeletonBox(width: 40, height: 40, radius: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: 132, height: 12, radius: 6),
                        SizedBox(height: 6),
                        SkeletonBox(width: 88, height: 10, radius: 5),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 10.h, 16, 0),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: double.infinity, height: 11, radius: 6),
                  SizedBox(height: 7),
                  SkeletonBox(width: 242, height: 11, radius: 6),
                  SizedBox(height: 7),
                  SkeletonBox(width: 146, height: 11, radius: 6),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 10.h),
              child: const SkeletonBox(
                width: double.infinity,
                height: 300,
                radius: 0,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 10.h, 16, 0),
              child: const Row(
                children: [
                  SkeletonBox(width: 42, height: 14, radius: 7),
                  SizedBox(width: 16),
                  SkeletonBox(width: 42, height: 14, radius: 7),
                  SizedBox(width: 16),
                  SkeletonBox(width: 34, height: 14, radius: 7),
                  Spacer(),
                  SkeletonBox(width: 20, height: 16, radius: 6),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 14.h, 16, 0),
              child: const SkeletonBox(width: 104, height: 13, radius: 6),
            ),
          ),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 28),
              child: PostCommentsSkeletonList(animate: false),
            ),
          ),
        ],
      ),
    );
  }
}

class PostCommentsSkeletonList extends StatelessWidget {
  const PostCommentsSkeletonList({
    this.animate = true,
    super.key,
  });

  final bool animate;

  @override
  Widget build(BuildContext context) {
    const content = Column(
      children: [
        PostCommentSkeleton(variant: 0, animate: false),
        SizedBox(height: 16),
        PostCommentSkeleton(variant: 1, animate: false),
        SizedBox(height: 16),
        PostCommentSkeleton(variant: 2, animate: false),
      ],
    );
    return animate ? const SkeletonPulse(child: content) : content;
  }
}

class PostCommentSkeleton extends StatelessWidget {
  const PostCommentSkeleton({
    this.compact = false,
    this.variant = 0,
    this.animate = true,
    super.key,
  });

  final bool compact;
  final int variant;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final avatarSize = compact ? 28.0 : 32.0;
    final nameWidth = switch (variant % 3) {
      0 => compact ? 98.0 : 124.0,
      1 => compact ? 114.0 : 144.0,
      _ => compact ? 86.0 : 110.0,
    };
    final secondLineWidth = switch (variant % 3) {
      0 => 190.0,
      1 => 224.0,
      _ => 164.0,
    };
    final thirdLineWidth = switch (variant % 3) {
      0 => 126.0,
      1 => 168.0,
      _ => 138.0,
    };

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBox(
          width: avatarSize,
          height: avatarSize,
          radius: avatarSize / 2,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: nameWidth, height: 11, radius: 6),
              const SizedBox(height: 7),
              const SkeletonBox(width: double.infinity, height: 10, radius: 5),
              const SizedBox(height: 6),
              SkeletonBox(width: secondLineWidth, height: 10, radius: 5),
              if (!compact) ...[
                const SizedBox(height: 6),
                SkeletonBox(width: thirdLineWidth, height: 10, radius: 5),
              ],
              const SizedBox(height: 8),
              const Row(
                children: [
                  SkeletonBox(width: 28, height: 9, radius: 5),
                  SizedBox(width: 12),
                  SkeletonBox(width: 34, height: 9, radius: 5),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    return animate ? SkeletonPulse(child: row) : row;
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
      child: SkeletonPulse(
        child: ListView.separated(
          padding: EdgeInsets.only(
            left: 10.w,
            right: 10.w,
            top: topPadding,
            bottom: bottomPadding,
          ),
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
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

            return SizedBox(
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
                            ? const Color(0xFF2B2E34)
                            : const Color(0xFFE5E7EB),
                        width: 2.w,
                      ),
                    ),
                    child: ClipOval(
                      child: SkeletonBox(
                        width: avatarSize,
                        height: avatarSize,
                        radius: avatarSize / 2,
                      ),
                    ),
                  ),
                  SizedBox(height: 4.h),
                  SkeletonBox(width: labelWidth, height: 9.h, radius: 5.r),
                ],
              ),
            );
          },
        ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final topPadding = MediaQuery.paddingOf(context).top;
    final coverHeight = topPadding + 140;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonPulse(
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
                                  const SkeletonBox(
                                      width: 34, height: 34, radius: 17),
                                  const SizedBox(width: 10),
                                ],
                                const SkeletonBox(
                                    width: 110, height: 18, radius: 9),
                                const Spacer(),
                                const SkeletonBox(
                                    width: 72, height: 32, radius: 16),
                              ],
                            ),
                          ),
                          Positioned(
                            left: 16,
                            top: coverHeight - 36,
                            child: const SkeletonBox(
                                width: 72, height: 72, radius: 36),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: SkeletonBox(width: 140, height: 16, radius: 8),
                    ),
                    const SizedBox(height: 8),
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
                    if (hasActions) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: SkeletonBox(
                                width: double.infinity,
                                height: 38,
                                radius: 8,
                              ),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: SkeletonBox(
                                width: double.infinity,
                                height: 38,
                                radius: 8,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: List.generate(
                          4,
                          (index) => SkeletonBox(
                            width: index == 0 ? 56 : 48,
                            height: 18,
                            radius: 9,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              Divider(
                height: 0.8,
                thickness: 0.8,
                color:
                    isDark ? const Color(0xFF23252A) : const Color(0xFFE5E7EB),
              ),
              const SizedBox(height: 8),
              const PostSkeletonCard(variant: 0),
              const PostSkeletonCard(variant: 1),
            ],
          ),
        ),
      ),
    );
  }
}
