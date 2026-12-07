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
  final bool showPlus;
  final VoidCallback? onTap;
  final VoidCallback? onPlusTap;

  @override
  Widget build(BuildContext context) {
    final remoteTheme = context.watch<ThemeProvider>().remoteTheme;
    final showSnowCap = remoteTheme.ambientEffect == 'snow';
    final gradient = LinearGradient(
      colors: isOwnStory
          ? const [Color(0xFF2563EB), Color(0xFF06B6D4)]
          : showSnowCap
              ? const [Color(0xFFEF4444), Color(0xFF16A34A)]
              : const [Color(0xFFF97316), Color(0xFFEC4899)],
    );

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
