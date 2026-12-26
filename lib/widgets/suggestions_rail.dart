import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../models/user.dart';
import 'still_network_image.dart';

/// "Suggested for you" on Home: a row of small cards with people to follow.
class SuggestionsRail extends StatelessWidget {
  const SuggestionsRail({
    required this.users,
    required this.followingInFlight,
    required this.onFollow,
    required this.onDismiss,
    required this.onOpenProfile,
    required this.onSeeAll,
    super.key,
  });

  final List<User> users;

  /// Lowercase usernames whose follow is still being sent.
  final Set<String> followingInFlight;
  final ValueChanged<String> onFollow;
  final ValueChanged<String> onDismiss;
  final ValueChanged<String> onOpenProfile;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // The cards have a fixed height, so very large text is limited here.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: 8.h),
        padding: EdgeInsets.only(top: 6.h, bottom: 14.h),
        color: isDark ? theme.colorScheme.surface : Colors.white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: 16.w, right: 6.w),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Suggested for you',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? theme.colorScheme.onSurface
                            : const Color(0xFF111827),
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onSeeAll,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFFF7A45),
                      padding: EdgeInsets.symmetric(horizontal: 10.w),
                      textStyle: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text('See all'),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 78.r + 118.sp,
              child: ListView.separated(
                key: const PageStorageKey<String>('home-suggestions-rail'),
                padding: EdgeInsets.symmetric(horizontal: 16.w),
                physics: const BouncingScrollPhysics(),
                scrollDirection: Axis.horizontal,
                itemCount: users.length,
                separatorBuilder: (_, __) => SizedBox(width: 10.w),
                itemBuilder: (context, index) {
                  final user = users[index];
                  final username = (user.username ?? '').trim();
                  final key = username.toLowerCase();
                  return _SuggestionCard(
                    key: ValueKey<String>(key),
                    user: user,
                    isDark: isDark,
                    isLoading: followingInFlight.contains(key),
                    onFollow: () => onFollow(key),
                    onDismiss: () => onDismiss(key),
                    onTap: () => onOpenProfile(username),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.user,
    required this.isDark,
    required this.isLoading,
    required this.onFollow,
    required this.onDismiss,
    required this.onTap,
    super.key,
  });

  final User user;
  final bool isDark;
  final bool isLoading;
  final VoidCallback onFollow;
  final VoidCallback onDismiss;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final titleColor =
        isDark ? const Color(0xFFE4E6EB) : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFFA8ABB0) : const Color(0xFF6B7280);
    final emptyColor =
        isDark ? const Color(0xFF3A3B3C) : const Color(0xFFE5E7EB);
    final bio = (user.bio ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final radius = BorderRadius.circular(18.r);

    return Material(
      color: isDark ? const Color(0xFF242526) : const Color(0xFFF7F8FA),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: SizedBox(
          width: 142.w,
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(12.w, 14.r, 12.w, 12.r),
                child: Column(
                  children: [
                    SizedBox.square(
                      dimension: 72.r,
                      child: ClipOval(
                        child: StillNetworkImage(
                          url: user.avatarUrl ?? '',
                          cacheWidth: 240,
                          placeholderColor: emptyColor,
                          fallback: ColoredBox(
                            color: emptyColor,
                            child: Center(
                              child: Text(
                                user.initials,
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  fontSize: 24.sp,
                                  fontWeight: FontWeight.w700,
                                  color: titleColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 8.r),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            user.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                              height: 1.2,
                            ),
                          ),
                        ),
                        if (user.isVerified) ...[
                          SizedBox(width: 3.w),
                          Icon(
                            Icons.verified,
                            size: 14.sp,
                            color: const Color(0xFF1D9BF0),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: 2.r),
                    Expanded(
                      child: Text(
                        bio.isEmpty ? '@${user.username ?? ''}' : bio,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 11.5.sp,
                          color: mutedColor,
                          height: 1.2,
                        ),
                      ),
                    ),
                    SizedBox(height: 6.r),
                    _followButton(),
                  ],
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  tooltip: 'Remove',
                  onPressed: isLoading ? null : onDismiss,
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(40),
                    minimumSize: Size.zero,
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon:
                      Icon(Icons.close_rounded, size: 17.r, color: mutedColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _followButton() {
    return SizedBox(
      width: double.infinity,
      height: 32.sp,
      child: FilledButton(
        onPressed: isLoading
            ? null
            : () {
                HapticFeedback.lightImpact();
                onFollow();
              },
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFFF7A45),
          foregroundColor: Colors.white,
          disabledBackgroundColor:
              isDark ? const Color(0xFF3A3B3C) : const Color(0xFFE5E7EB),
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const StadiumBorder(),
          textStyle: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: isLoading
            ? const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFFF7A45),
                ),
              )
            : const Text('Follow'),
      ),
    );
  }
}
