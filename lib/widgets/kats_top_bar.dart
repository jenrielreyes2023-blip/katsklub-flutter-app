import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';
import '../screens/top_users_screen.dart';
import '../screens/voice_room/voice_rooms_lobby_screen.dart';
import '../services/feed_service.dart';
import '../models/daily_reward_item.dart';
import '../services/daily_rewards_service.dart';
import '../widgets/daily_rewards_overlay.dart';
import 'remote_themed_icon.dart';

const String _icon3dPartyMic = 'assets/icons/3d/party_mic.webp';
const String _icon3dGiftBox = 'assets/icons/3d/gift_box.webp';
const String _icon3dFireStreak = 'assets/icons/3d/fire_streak.webp';
const String _icon3dTrophy = 'assets/icons/3d/trophy_top.webp';
const String _icon3dYoutube = 'assets/icons/3d/youtube_play.webp';
const String _icon3dSun = 'assets/icons/3d/theme_sun.webp';
const String _icon3dMoon = 'assets/icons/3d/theme_moon.webp';
const String _icon3dBell = 'assets/icons/3d/notif_bell.webp';

class KatsTopBar extends StatelessWidget {
  const KatsTopBar({
    required this.unreadNotifications,
    required this.isMenuOpen,
    this.onHomeTap,
    this.onNotificationsTap,
    super.key,
  });

  final int unreadNotifications;
  final bool isMenuOpen;
  final VoidCallback? onHomeTap;
  final VoidCallback? onNotificationsTap;

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDark = themeProvider.isDarkMode;
    final remoteTheme = themeProvider.remoteTheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        HeaderAmbientEffectOverlay(
          effect: remoteTheme.ambientEffect,
          accentColor: remoteTheme.accentColor,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onHomeTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        remoteTheme.isDefault
                            ? 'Home'
                            : 'Home ${remoteTheme.emoji}',
                        style: TextStyle(
                          inherit: false,
                          color: remoteTheme.accentColor,
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        isMenuOpen
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: remoteTheme.accentColor,
                        size: 19,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        RepaintBoundary(
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10.r),
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const VoiceRoomsLobbyScreen(),
                                  ),
                                );
                              },
                              child: Container(
                                padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 3.5.h),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      remoteTheme.partyGradientStart,
                                      remoteTheme.partyGradientEnd,
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(10.r),
                                  boxShadow: [
                                    BoxShadow(
                                      color: remoteTheme.partyGradientStart.withValues(alpha: 0.35),
                                      blurRadius: 5,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    RemoteThemedIcon(
                                      fallbackAsset: _icon3dPartyMic,
                                      remoteUrl: remoteTheme.iconUrl('party'),
                                      size: 15,
                                    ),
                                    SizedBox(width: 3.w),
                                    Text(
                                      'Party',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.sp,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        ValueListenableBuilder<DailyRewardsStatus?>(
                          valueListenable: DailyRewardsService.statusNotifier,
                          builder: (context, status, _) {
                            final canClaim = status?.canClaimToday ?? false;
                            final streak = status?.streakCount ?? 0;
                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10.r),
                                onTap: () {
                                  DailyRewardsOverlay.show(context, initialStatus: status);
                                },
                                child: Container(
                                  padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.5.h),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: canClaim
                                          ? [
                                              const Color(0xFFF59E0B),
                                              remoteTheme.primaryColor,
                                            ]
                                          : isDark
                                              ? [
                                                  Colors.white.withValues(alpha: 0.08),
                                                  Colors.white.withValues(alpha: 0.04),
                                                ]
                                              : [
                                                  remoteTheme.primaryColor.withValues(alpha: 0.10),
                                                  remoteTheme.primaryColor.withValues(alpha: 0.16),
                                                ],
                                    ),
                                    borderRadius: BorderRadius.circular(10.r),
                                    border: Border.all(
                                      color: canClaim
                                          ? const Color(0xFFF59E0B)
                                          : isDark
                                              ? Colors.white.withValues(alpha: 0.12)
                                              : remoteTheme.primaryColor.withValues(alpha: 0.35),
                                      width: 0.8,
                                    ),
                                    boxShadow: canClaim
                                        ? [
                                            BoxShadow(
                                              color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                                              blurRadius: 5,
                                              offset: const Offset(0, 1.5),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      RemoteThemedIcon(
                                        fallbackAsset:
                                            canClaim ? _icon3dGiftBox : _icon3dFireStreak,
                                        remoteUrl: remoteTheme.iconUrl(
                                          canClaim ? 'gift' : 'streak',
                                        ),
                                        size: 15,
                                      ),
                                      SizedBox(width: 2.5.w),
                                      Text(
                                        canClaim ? 'Claim' : '${streak}d',
                                        style: TextStyle(
                                          color: canClaim
                                              ? Colors.white
                                              : (isDark
                                                  ? Colors.white
                                                  : remoteTheme.primaryColor),
                                          fontSize: 10.sp,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 3),
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const TopUsersScreen(),
                              ),
                            );
                          },
                          splashRadius: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          icon: RemoteThemedIcon(
                            fallbackAsset: _icon3dTrophy,
                            remoteUrl: remoteTheme.iconUrl('trophy'),
                            size: 22,
                          ),
                          tooltip: 'Top Outstanding Users',
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).pushNamed('/youtube');
                          },
                          splashRadius: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          icon: RemoteThemedIcon(
                            fallbackAsset: _icon3dYoutube,
                            remoteUrl: remoteTheme.iconUrl('youtube'),
                            size: 21,
                          ),
                          tooltip: 'YouTube',
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          onPressed: () {
                            themeProvider.toggleTheme(!isDark);
                          },
                          splashRadius: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          icon: RemoteThemedIcon(
                            fallbackAsset: isDark ? _icon3dSun : _icon3dMoon,
                            remoteUrl: remoteTheme.iconUrl(isDark ? 'sun' : 'moon'),
                            size: 21,
                          ),
                          tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                        ),
                        const SizedBox(width: 3),
                        RepaintBoundary(
                          child: ValueListenableBuilder<int>(
                            valueListenable: FeedService.unreadNotificationsNotifier,
                            builder: (context, count, _) {
                              return NotificationBellButton(
                                unreadNotifications: count,
                                remoteBellUrl: remoteTheme.iconUrl('bell'),
                                onPressed: onNotificationsTap,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class NotificationBellButton extends StatelessWidget {
  const NotificationBellButton({
    required this.unreadNotifications,
    this.remoteBellUrl,
    this.onPressed,
    super.key,
  });

  final int unreadNotifications;
  final String? remoteBellUrl;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final badgeLabel =
        unreadNotifications > 9 ? '9+' : unreadNotifications.toString();
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onPressed,
      child: SizedBox(
        width: 34,
        height: 34,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(
              child: RemoteThemedIcon(
                fallbackAsset: _icon3dBell,
                remoteUrl: remoteBellUrl,
                size: 22,
              ),
            ),
            Positioned(
              right: 1,
              top: 1,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: unreadNotifications > 0
                    ? DecoratedBox(
                        key: ValueKey<int>(unreadNotifications),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE11D48),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: surfaceColor, width: 1.5),
                          boxShadow: [
                            BoxShadow(
                              color: isDark
                                  ? Colors.black38
                                  : const Color(0x14000000),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 15,
                            minHeight: 15,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 0.5,
                            ),
                            child: Center(
                              child: Text(
                                badgeLabel,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  inherit: false,
                                  color: Colors.white,
                                  fontSize: 8.5.sp,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(key: ValueKey<int>(0)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
