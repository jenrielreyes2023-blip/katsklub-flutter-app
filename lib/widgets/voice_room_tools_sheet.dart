import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../games/jackaroo/jackaroo_assets.dart';
import '../games/uno/uno_assets.dart';
import '../games/uno/uno_multiplayer_models.dart';
import '../screens/jackaroo_game_screen.dart';
import '../screens/jackaroo_lobby_screen.dart';
import '../screens/uno_lobby_screen.dart';
import '../services/voice_room_controller.dart';
import 'voice_room_chat_toast.dart';

/// Asset path map for "Game Entertainment" icons.
/// Replace any `null` value with a local asset path (e.g. `'assets/images/games/red_packet.png'`)
/// to swap out the built-in 3D icon for a custom asset without layout changes.
const Map<String, String?> kVoiceRoomGameIconAssets = {
  'jackaroo': JackarooAssets.iconUrl,
  'uno': UnoAssets.iconUrl,
  'red_packet': null,
  'draw': null,
  'big_winner': null,
  'bingo': null,
  'cultivation': null,
  'bag': null,
  'smash_go': null,
  'texas_cowboy': null,
  'paint_hide_and_seek': null,
};

class _GameItem {
  const _GameItem({
    required this.id,
    required this.label,
    required this.topColor,
    required this.bottomColor,
    required this.bevelColor,
    this.isNew = false,
  });

  final String id;
  final String label;
  final Color topColor;
  final Color bottomColor;
  final Color bevelColor;
  final bool isNew;
}

class _RoomToolItem {
  const _RoomToolItem({
    required this.id,
    required this.label,
    required this.icon,
  });

  final String id;
  final String label;
  final IconData icon;
}

const List<_GameItem> _kGameEntertainmentItems = [
  _GameItem(
    id: 'jackaroo',
    label: 'Jackaroo',
    topColor: Color(0xFFFFC145),
    bottomColor: Color(0xFFD97706),
    bevelColor: Color(0xFF78350F),
    isNew: true,
  ),
  _GameItem(
    id: 'uno',
    label: 'UNO',
    topColor: Color(0xFFFF5E62),
    bottomColor: Color(0xFFC81E1E),
    bevelColor: Color(0xFF7F1D1D),
    isNew: true,
  ),
  _GameItem(
    id: 'red_packet',
    label: 'Red Packet',
    topColor: Color(0xFFFF5E62),
    bottomColor: Color(0xFFD61A3C),
    bevelColor: Color(0xFF8C0D24),
  ),
  _GameItem(
    id: 'draw',
    label: 'Draw',
    topColor: Color(0xFF56CCF2),
    bottomColor: Color(0xFF2F80ED),
    bevelColor: Color(0xFF1A4B9C),
  ),
  _GameItem(
    id: 'big_winner',
    label: 'Big Winner',
    topColor: Color(0xFFFFD952),
    bottomColor: Color(0xFFFF7B00),
    bevelColor: Color(0xFFB34D00),
  ),
  _GameItem(
    id: 'bingo',
    label: 'Bingo',
    topColor: Color(0xFF42E695),
    bottomColor: Color(0xFF16A085),
    bevelColor: Color(0xFF0B6150),
  ),
  _GameItem(
    id: 'cultivation',
    label: 'Cultivation',
    topColor: Color(0xFF9D7BFF),
    bottomColor: Color(0xFF5B3CE8),
    bevelColor: Color(0xFF351E9E),
  ),
  _GameItem(
    id: 'bag',
    label: 'Bag',
    topColor: Color(0xFFFF7EB3),
    bottomColor: Color(0xFFE93B81),
    bevelColor: Color(0xFF9B1C51),
  ),
  _GameItem(
    id: 'smash_go',
    label: 'Smash GO!',
    topColor: Color(0xFFFF9A44),
    bottomColor: Color(0xFFFC4A1A),
    bevelColor: Color(0xFFA82305),
  ),
  _GameItem(
    id: 'texas_cowboy',
    label: 'Texas Cowboy',
    topColor: Color(0xFFE6B57E),
    bottomColor: Color(0xFFA8642B),
    bevelColor: Color(0xFF693B14),
  ),
  _GameItem(
    id: 'paint_hide_and_seek',
    label: 'Paint Hide & Seek',
    topColor: Color(0xFF36D1DC),
    bottomColor: Color(0xFF5B86E5),
    bevelColor: Color(0xFF2D4B9E),
    isNew: true,
  ),
];

const List<_RoomToolItem> _kRoomToolItems = [
  _RoomToolItem(
    id: 'lottery',
    label: 'Lottery',
    icon: Icons.confirmation_number_outlined,
  ),
  _RoomToolItem(
    id: 'pk',
    label: 'PK',
    icon: Icons.bolt_outlined,
  ),
  _RoomToolItem(
    id: 'toggle_music_pill',
    label: 'Turn off',
    icon: Icons.power_settings_new_rounded,
  ),
  _RoomToolItem(
    id: 'sound_effect',
    label: 'Sound Effect',
    icon: Icons.graphic_eq_rounded,
  ),
  _RoomToolItem(
    id: 'order',
    label: 'Order',
    icon: Icons.receipt_long_outlined,
  ),
  _RoomToolItem(
    id: 'scoreboard',
    label: 'Scoreboard',
    icon: Icons.leaderboard_outlined,
  ),
];

/// Ultra-compact WePlay-style Room Tools & Games bottom sheet matching VoiceRoomGiftSheet.
class VoiceRoomToolsSheet extends StatelessWidget {
  const VoiceRoomToolsSheet({
    super.key,
    required this.controller,
  });

  final VoiceRoomController controller;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoomController controller,
  }) {
    return showGeneralDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomToolsSheet',
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: Colors.transparent,
          child: VoiceRoomToolsSheet(controller: controller),
        ),
      ),
    );
  }

  void _showComingSoon(BuildContext context) {
    HapticFeedback.selectionClick();
    VoiceRoomChatToast.show(context, 'Coming soon');
  }

  void _launchJackaroo(BuildContext context) {
    HapticFeedback.lightImpact();
    final currentUser = controller.currentUser;
    if (currentUser == null) {
      VoiceRoomChatToast.show(context, 'Sign in required to play Jackaroo');
      return;
    }

    final room = controller.currentRoom;
    final peers = <JackarooPeerInfo>[];
    final seenIds = <String>{currentUser.id.toString()};

    if (room != null) {
      // Populate Partner & Opponents from live room host + seated members
      if (!seenIds.contains(room.host.id.toString())) {
        seenIds.add(room.host.id.toString());
        peers.add(JackarooPeerInfo(
          name: room.host.fullName.isNotEmpty
              ? room.host.fullName
              : room.host.username,
          avatarUrl: room.host.avatarUrl,
          avatarFrame: room.host.avatarFrame,
        ));
      }
      for (final seat in room.seats) {
        final u = seat.user;
        if (u == null) continue;
        if (seenIds.contains(u.id.toString())) continue;
        seenIds.add(u.id.toString());
        peers.add(JackarooPeerInfo(
          name: u.fullName.isNotEmpty ? u.fullName : u.username,
          avatarUrl: u.avatarUrl,
          avatarFrame: u.avatarFrame,
        ));
        if (peers.length >= 3) break;
      }
    }

    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => JackarooLobbyScreen(
          user: currentUser,
          voiceRoomId: room?.id.toString(),
          voiceRoomTitle: room?.title,
          voiceRoomPeers: peers,
        ),
      ),
    );
  }

  void _launchUno(BuildContext context) {
    HapticFeedback.lightImpact();
    final currentUser = controller.currentUser;
    if (currentUser == null) {
      VoiceRoomChatToast.show(context, 'Sign in required to play UNO');
      return;
    }

    final room = controller.currentRoom;
    final peers = <UnoPeerInfo>[];
    final seenIds = <String>{currentUser.id.toString()};

    if (room != null) {
      if (!seenIds.contains(room.host.id.toString())) {
        seenIds.add(room.host.id.toString());
        peers.add(UnoPeerInfo(
          name: room.host.fullName.isNotEmpty
              ? room.host.fullName
              : room.host.username,
          avatarUrl: room.host.avatarUrl,
          avatarFrame: room.host.avatarFrame,
        ));
      }
      for (final seat in room.seats) {
        final u = seat.user;
        if (u == null) continue;
        if (seenIds.contains(u.id.toString())) continue;
        seenIds.add(u.id.toString());
        peers.add(UnoPeerInfo(
          name: u.fullName.isNotEmpty ? u.fullName : u.username,
          avatarUrl: u.avatarUrl,
          avatarFrame: u.avatarFrame,
        ));
        if (peers.length >= 3) break;
      }
    }

    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => UnoLobbyScreen(
          user: currentUser,
          voiceRoomId: room?.id.toString(),
          voiceRoomTitle: room?.title,
          voiceRoomPeers: peers,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.65;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final isPillVisible = controller.isMusicPillVisible;
        final canUseRoomTools = controller.isRoomAdminOrOwner;

        return Container(
          width: double.infinity,
          constraints: BoxConstraints(maxHeight: maxHeight),
          decoration: BoxDecoration(
            color: const Color(0xFF121216),
            borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.7,
              ),
            ),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              10.w,
              10.h,
              10.w,
              bottomPad > 0 ? bottomPad + 8.h : 10.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Section 1: Game Entertainment
                Padding(
                  padding: EdgeInsets.only(left: 4.w, bottom: 8.h),
                  child: Text(
                    'Game Entertainment',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white.withValues(alpha: 0.48),
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                _buildGameGrid(context),

                // Section 2: Room Tools (Host & Room Admins only)
                if (canUseRoomTools) ...[
                  SizedBox(height: 11.h),
                  Padding(
                    padding: EdgeInsets.only(left: 4.w, bottom: 7.h),
                    child: Text(
                      'Room Tools',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: Colors.white.withValues(alpha: 0.48),
                        fontSize: 9.5.sp,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  _buildRoomToolsRow(context, isPillVisible: isPillVisible),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGameGrid(BuildContext context) {
    final rows = <List<_GameItem>>[];
    for (int i = 0; i < _kGameEntertainmentItems.length; i += 5) {
      final end = (i + 5).clamp(0, _kGameEntertainmentItems.length);
      rows.add(_kGameEntertainmentItems.sublist(i, end));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int r = 0; r < rows.length; r++) ...[
          if (r > 0) SizedBox(height: 8.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in rows[r])
                Expanded(child: _buildGameTile(context, item)),
              for (int i = rows[r].length; i < 5; i++)
                const Expanded(child: SizedBox()),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildGameTile(BuildContext context, _GameItem item) {
    final assetPath = kVoiceRoomGameIconAssets[item.id];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (item.id == 'jackaroo') {
          _launchJackaroo(context);
        } else if (item.id == 'uno') {
          _launchUno(context);
        } else {
          _showComingSoon(context);
        }
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 2.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _build3DGameIcon(item, assetPath),
                if (item.isNew)
                  Positioned(
                    top: -3.h,
                    right: -5.w,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF8A00), Color(0xFFFF4E00)],
                        ),
                        borderRadius: BorderRadius.circular(6.r),
                        border: Border.all(
                          color: const Color(0xFF121216),
                          width: 1.0,
                        ),
                      ),
                      child: Text(
                        'New',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 7.sp,
                          fontWeight: FontWeight.w700,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 3.5.h),
            Text(
              item.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 8.5.sp,
                fontWeight: FontWeight.w400,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build3DGameIcon(_GameItem item, String? assetPath) {
    final size = 38.r;
    final radius = 11.r;

    if (assetPath != null && assetPath.isNotEmpty) {
      final isNetwork = assetPath.startsWith('http://') || assetPath.startsWith('https://');
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: isNetwork
            ? CachedNetworkImage(
                imageUrl: assetPath,
                width: size,
                height: size,
                fit: BoxFit.cover,
                placeholder: (_, __) => _Glossy3DGameBadge(
                  item: item,
                  size: size,
                  radius: radius,
                ),
                errorWidget: (_, __, ___) => _Glossy3DGameBadge(
                  item: item,
                  size: size,
                  radius: radius,
                ),
              )
            : Image.asset(
                assetPath,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _Glossy3DGameBadge(
                  item: item,
                  size: size,
                  radius: radius,
                ),
              ),
      );
    }

    return _Glossy3DGameBadge(
      item: item,
      size: size,
      radius: radius,
    );
  }

  Widget _buildRoomToolsRow(
    BuildContext context, {
    required bool isPillVisible,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final tool in _kRoomToolItems)
          Expanded(
            child: _buildRoomToolTile(
              context,
              tool: tool,
              isPillVisible: isPillVisible,
            ),
          ),
      ],
    );
  }

  Widget _buildRoomToolTile(
    BuildContext context, {
    required _RoomToolItem tool,
    required bool isPillVisible,
  }) {
    final isToggleTile = tool.id == 'toggle_music_pill';
    final displayLabel = isToggleTile
        ? (isPillVisible ? 'Turn off' : 'Turn on')
        : tool.label;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!controller.isRoomAdminOrOwner) return;
        if (isToggleTile) {
          HapticFeedback.lightImpact();
          controller.toggleMusicPillVisibility();
        } else {
          _showComingSoon(context);
        }
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 1.5.w, vertical: 1.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26.r,
              height: 26.r,
              child: Center(
                child: ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFFF5FA2), Color(0xFFA855F7)],
                  ).createShader(bounds),
                  blendMode: BlendMode.srcIn,
                  child: Icon(
                    tool.icon,
                    size: 21.r,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            SizedBox(height: 3.h),
            Text(
              displayLabel,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 8.5.sp,
                fontWeight: FontWeight.w400,
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pure-Dart 3D glossy squircle icon with extruded bottom bevel, specular highlight,
/// and custom-crafted layered 3D emblem per game (Shorebird OTA safe).
class _Glossy3DGameBadge extends StatelessWidget {
  const _Glossy3DGameBadge({
    required this.item,
    required this.size,
    required this.radius,
  });

  final _GameItem item;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size + 2.r,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          // 3D extruded bottom bevel / depth layer
          Positioned(
            top: 2.2.r,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: item.bevelColor,
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 5,
                    offset: const Offset(0, 2.5),
                  ),
                ],
              ),
            ),
          ),

          // Main 3D glossy face
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [item.topColor, item.bottomColor],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.32),
                width: 0.8,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Stack(
                children: [
                  // Top curved specular gloss highlight
                  Positioned(
                    top: -size * 0.28,
                    left: -size * 0.12,
                    right: -size * 0.12,
                    height: size * 0.72,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(size),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: 0.42),
                            Colors.white.withValues(alpha: 0.04),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Bottom inner ambient bounce glow
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: size * 0.28,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.22),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Custom 3D emblem
                  Center(child: _build3DEmblem(item.id, size)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _build3DEmblem(String id, double s) {
    switch (id) {
      case 'jackaroo':
        final dot = s * 0.22;
        Widget marble(Color c) => Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  center: const Alignment(-0.35, -0.35),
                  colors: [Color.lerp(c, Colors.white, 0.55)!, c],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.7),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            );
        return SizedBox(
          width: s * 0.64,
          height: s * 0.64,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(top: 1, left: 1, child: marble(const Color(0xFFEF4444))),
              Positioned(top: 1, right: 1, child: marble(const Color(0xFF3B82F6))),
              Positioned(bottom: 1, left: 1, child: marble(const Color(0xFF10B981))),
              Positioned(bottom: 1, right: 1, child: marble(const Color(0xFFFDE047))),
              Container(
                width: s * 0.24,
                height: s * 0.30,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 3,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  'J',
                  style: TextStyle(
                    color: const Color(0xFFB91C1C),
                    fontWeight: FontWeight.w900,
                    fontSize: s * 0.19,
                    height: 1.0,
                  ),
                ),
              ),
            ],
          ),
        );

      case 'uno':
        return Container(
          width: s * 0.62,
          height: s * 0.44,
          decoration: BoxDecoration(
            color: const Color(0xFF18181B),
            borderRadius: BorderRadius.circular(s * 0.24),
            border: Border.all(color: const Color(0xFFFACC15), width: 1.5),
          ),
          alignment: Alignment.center,
          child: Text(
            'UNO',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontStyle: FontStyle.italic,
              fontSize: s * 0.19,
              height: 1.0,
            ),
          ),
        );

      case 'red_packet':
        return SizedBox(
          width: s * 0.62,
          height: s * 0.66,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Red envelope body
              Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFFF3B30), Color(0xFFB71C1C)],
                  ),
                  borderRadius: BorderRadius.circular(4.r),
                  border: Border.all(color: const Color(0xFFFFD54F), width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 3,
                      offset: const Offset(0, 1.5),
                    ),
                  ],
                ),
              ),
              // Gold seal coin
              Container(
                width: s * 0.30,
                height: s * 0.30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    center: Alignment(-0.3, -0.3),
                    colors: [Color(0xFFFFF59D), Color(0xFFFFB300)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  '¥',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFFB71C1C),
                    fontSize: s * 0.20,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                  ),
                ),
              ),
            ],
          ),
        );

      case 'draw':
        return _Layered3DIcon(
          icon: Icons.palette_rounded,
          size: s * 0.60,
          colors: const [Color(0xFFFFFFFF), Color(0xFFFFF176), Color(0xFFFF8A65)],
        );

      case 'big_winner':
        return _Layered3DIcon(
          icon: Icons.emoji_events_rounded,
          size: s * 0.62,
          colors: const [Color(0xFFFFFDE7), Color(0xFFFFD54F), Color(0xFFFFA000)],
        );

      case 'bingo':
        // 3D glossy Bingo ball
        return Container(
          width: s * 0.60,
          height: s * 0.60,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              center: Alignment(-0.35, -0.35),
              radius: 0.9,
              colors: [Color(0xFFFFFFFF), Color(0xFFE0F7FA), Color(0xFF80CBC4)],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 3,
                offset: const Offset(0, 1.8),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            '7',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: const Color(0xFF00695C),
              fontSize: s * 0.34,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
        );

      case 'cultivation':
        return _Layered3DIcon(
          icon: Icons.spa_rounded,
          size: s * 0.62,
          colors: const [Color(0xFFE8FFF3), Color(0xFF69F0AE), Color(0xFF00BFA5)],
        );

      case 'bag':
        return _Layered3DIcon(
          icon: Icons.work_rounded,
          size: s * 0.58,
          colors: const [Color(0xFFFFF8E1), Color(0xFFFFD54F), Color(0xFFFF8F00)],
        );

      case 'smash_go':
        return _Layered3DIcon(
          icon: Icons.flash_on_rounded,
          size: s * 0.66,
          colors: const [Color(0xFFFFFFFF), Color(0xFFFFEE58), Color(0xFFFFAB00)],
        );

      case 'texas_cowboy':
        return _Layered3DIcon(
          icon: Icons.stars_rounded,
          size: s * 0.62,
          colors: const [Color(0xFFFFFDE7), Color(0xFFFFCA28), Color(0xFFFF8F00)],
        );

      case 'paint_hide_and_seek':
        return _Layered3DIcon(
          icon: Icons.brush_rounded,
          size: s * 0.60,
          colors: const [Color(0xFFFFFFFF), Color(0xFFFFEB3B), Color(0xFFFF4081)],
        );

      default:
        return Icon(Icons.extension_rounded, color: Colors.white, size: s * 0.56);
    }
  }
}

/// Renders an extruded 3D-feel icon with a soft drop shadow + metallic/glossy gradient fill.
class _Layered3DIcon extends StatelessWidget {
  const _Layered3DIcon({
    required this.icon,
    required this.size,
    required this.colors,
  });

  final IconData icon;
  final double size;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // 3D depth shadow
        Transform.translate(
          offset: Offset(0, 1.8.r),
          child: Icon(
            icon,
            size: size,
            color: Colors.black.withValues(alpha: 0.34),
          ),
        ),
        // Glossy gradient foreground
        ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: Icon(
            icon,
            size: size,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}
