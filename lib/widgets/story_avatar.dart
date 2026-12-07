import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';
import 'remote_themed_icon.dart';
import 'user_avatar_with_frame.dart';

class StoryAvatar extends StatelessWidget {
  const StoryAvatar({
    required this.label,
    required this.initials,
    this.avatarUrl = '',
    this.avatarFrame,
    this.isAdmin = false,
    this.isOwnStory = false,
    this.hasActiveStory = true,
    this.isSeen = false,
    this.showPlus = false,
    this.onTap,
    this.onPlusTap,
    super.key,
  });

  final String label;
  final String initials;
  final String avatarUrl;
  final String? avatarFrame;
  final bool isAdmin;
  final bool isOwnStory;
  final bool hasActiveStory;
  final bool isSeen;
  final bool showPlus;
  final VoidCallback? onTap;
  final VoidCallback? onPlusTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showSnowCap = context.select<ThemeProvider, bool>(
      (p) => p.remoteTheme.ambientEffect == 'snow',
    );
    final Gradient? gradient;
    if (!hasActiveStory) {
      gradient = null;
    } else if (isSeen) {
      gradient = LinearGradient(
        colors: isDark
            ? const [Color(0xFF4B5563), Color(0xFF374151)]
            : const [Color(0xFFD1D5DB), Color(0xFF9CA3AF)],
      );
    } else if (isOwnStory) {
      gradient = const LinearGradient(
        colors: [Color(0xFF2563EB), Color(0xFF06B6D4)],
      );
    } else if (showSnowCap) {
      gradient = const LinearGradient(
        colors: [Color(0xFFEF4444), Color(0xFF16A34A)],
      );
    } else {
      gradient = const LinearGradient(
        colors: [Color(0xFFF97316), Color(0xFFEC4899)],
      );
    }

    final inactiveBorder = !hasActiveStory
        ? Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.16)
                : const Color(0xFFD1D5DB),
            width: 1.5.w,
          )
        : null;

    return RepaintBoundary(
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 62.w,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  UserAvatarWithFrame(
                    avatarUrl: avatarUrl,
                    initials: initials,
                    radius: 26.w,
                    avatarFrame: avatarFrame,
                    isAdmin: isOwnStory && isAdmin,
                    isCurrentUser: isOwnStory,
                    storyRingGradient: gradient,
                    border: inactiveBorder,
                  ),
                  if (showSnowCap)
                    Positioned(
                      top: -3.h,
                      left: 4.w,
                      right: 4.w,
                      child: IgnorePointer(
                        child: SnowCapOverlay(
                          height: 14.h,
                          seed: '${label}_$initials',
                        ),
                      ),
                    ),
                  if (showPlus)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onPlusTap ?? onTap,
                        child: Container(
                          width: 17.w,
                          height: 17.w,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2563EB),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.2.w),
                          ),
                          child: Icon(
                            Icons.add,
                            color: Colors.white,
                            size: 12.r,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: 4.h),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 10.5.sp,
                  height: 1.1,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
