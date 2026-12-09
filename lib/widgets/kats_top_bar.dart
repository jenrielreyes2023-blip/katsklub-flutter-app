import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';
import '../screens/top_users_screen.dart';
import '../screens/voice_room/voice_rooms_lobby_screen.dart';
import '../services/feed_service.dart';
import 'remote_themed_icon.dart';

const String _icon3dPartyMic = 'assets/icons/3d/party_mic.webp';
const String _icon3dTrophy = 'assets/icons/3d/trophy_top.webp';
const String _icon3dYoutube = 'assets/icons/3d/youtube_play.webp';
const String _icon3dBell = 'assets/icons/3d/notif_bell.webp';

class KatsTopBar extends StatelessWidget {
  const KatsTopBar({
    required this.unreadNotifications,
    required this.isMenuOpen,
    this.onHomeTap,
    this.onNotificationsTap,
    this.showAmbientEffect = true,
    super.key,
  });

  final int unreadNotifications;
  final bool isMenuOpen;
  final VoidCallback? onHomeTap;
  final VoidCallback? onNotificationsTap;
  final bool showAmbientEffect;

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final remoteTheme = themeProvider.remoteTheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (showAmbientEffect)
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
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const VoiceRoomsLobbyScreen(),
                              ),
                            );
                          },
                          splashRadius: 20,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          icon: RemoteThemedIcon(
                            fallbackAsset: _icon3dPartyMic,
                            remoteUrl: remoteTheme.iconUrl('party'),
                            size: remoteTheme.headerIconSize,
                          ),
                          tooltip: 'Voice Rooms',
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const TopUsersScreen(),
                              ),
                            );
                          },
                          splashRadius: 20,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          icon: RemoteThemedIcon(
                            fallbackAsset: _icon3dTrophy,
                            remoteUrl: remoteTheme.iconUrl('trophy'),
                            size: remoteTheme.headerIconSize,
                          ),
                          tooltip: 'Top Outstanding Users',
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).pushNamed('/youtube');
                          },
                          splashRadius: 20,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          icon: RemoteThemedIcon(
                            fallbackAsset: _icon3dYoutube,
                            remoteUrl: remoteTheme.iconUrl('youtube'),
                            size: remoteTheme.headerIconSize,
                          ),
                          tooltip: 'YouTube',
                        ),
                        const SizedBox(width: 4),
                        RepaintBoundary(
                          child: ValueListenableBuilder<int>(
                            valueListenable: FeedService.unreadNotificationsNotifier,
                            builder: (context, count, _) {
                              return NotificationBellButton(
                                unreadNotifications: count,
                                remoteBellUrl: remoteTheme.iconUrl('bell'),
                                iconSize: remoteTheme.headerIconSize,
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
    this.iconSize = 28.0,
    this.onPressed,
    super.key,
  });

  final int unreadNotifications;
  final String? remoteBellUrl;
  final double iconSize;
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
        width: 38,
        height: 38,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(
              child: RemoteThemedIcon(
                fallbackAsset: _icon3dBell,
                remoteUrl: remoteBellUrl,
                size: iconSize,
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
