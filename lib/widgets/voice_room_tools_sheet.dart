import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../services/voice_room_controller.dart';
import 'voice_room_chat_toast.dart';

/// Asset path map for "Game Entertainment" icons.
/// Replace any `null` value with a local asset path (e.g. `'assets/images/games/red_packet.png'`)
/// to swap out the placeholder tile for a final 3D icon without layout changes.
const Map<String, String?> kVoiceRoomGameIconAssets = {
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
    required this.emoji,
    required this.gradient,
    this.isNew = false,
  });

  final String id;
  final String label;
  final String emoji;
  final List<Color> gradient;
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
    id: 'red_packet',
    label: 'Red Packet',
    emoji: '🧧',
    gradient: [Color(0xFFFF5A5F), Color(0xFFD91E36)],
  ),
  _GameItem(
    id: 'draw',
    label: 'Draw',
    emoji: '🎨',
    gradient: [Color(0xFF4FACFE), Color(0xFF2B6CB0)],
  ),
  _GameItem(
    id: 'big_winner',
    label: 'Big Winner',
    emoji: '🏆',
    gradient: [Color(0xFFFFC837), Color(0xFFFF8008)],
  ),
  _GameItem(
    id: 'bingo',
    label: 'Bingo',
    emoji: '🎱',
    gradient: [Color(0xFF38EF7D), Color(0xFF11998E)],
  ),
  _GameItem(
    id: 'cultivation',
    label: 'Cultivation',
    emoji: '🌿',
    gradient: [Color(0xFF7F7FD5), Color(0xFF5B4BDB)],
  ),
  _GameItem(
    id: 'bag',
    label: 'Bag',
    emoji: '🎒',
    gradient: [Color(0xFFF093FB), Color(0xFFF5576C)],
  ),
  _GameItem(
    id: 'smash_go',
    label: 'Smash GO!',
    emoji: '💥',
    gradient: [Color(0xFFFF7A45), Color(0xFFE53935)],
  ),
  _GameItem(
    id: 'texas_cowboy',
    label: 'Texas Cowboy',
    emoji: '🤠',
    gradient: [Color(0xFFD4A373), Color(0xFF8D5524)],
  ),
  _GameItem(
    id: 'paint_hide_and_seek',
    label: 'Paint Hide & Seek',
    emoji: '🖌️',
    gradient: [Color(0xFF00C6FF), Color(0xFF6A11CB)],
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

/// WePlay-style bottom sheet opened from the voice room bottom bar tools/games button.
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
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x8A000000),
      builder: (_) => VoiceRoomToolsSheet(controller: controller),
    );
  }

  void _showComingSoon(BuildContext context) {
    HapticFeedback.selectionClick();
    VoiceRoomChatToast.show(context, 'Coming soon');
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.75;

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final isPillVisible = controller.isMusicPillVisible;

        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            constraints: BoxConstraints(maxHeight: maxHeight),
            decoration: BoxDecoration(
              color: const Color(0xFF141414),
              borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 18.h),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Drag handle
                    Center(
                      child: Container(
                        width: 36.w,
                        height: 3.5.h,
                        margin: EdgeInsets.only(bottom: 14.h),
                        decoration: BoxDecoration(
                          color: const Color(0xFF38383A),
                          borderRadius: BorderRadius.circular(999.r),
                        ),
                      ),
                    ),

                    // Section 1: Game Entertainment
                    Padding(
                      padding: EdgeInsets.only(left: 4.w, bottom: 12.h),
                      child: Text(
                        'Game Entertainment',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: const Color(0xFF8E8E93),
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    _buildGameGrid(context),

                    SizedBox(height: 18.h),

                    // Section 2: Room Tools
                    Padding(
                      padding: EdgeInsets.only(left: 4.w, bottom: 12.h),
                      child: Text(
                        'Room Tools',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: const Color(0xFF8E8E93),
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    _buildRoomToolsRow(context, isPillVisible: isPillVisible),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGameGrid(BuildContext context) {
    final row1 = _kGameEntertainmentItems.sublist(0, 5);
    final row2 = _kGameEntertainmentItems.sublist(5);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in row1)
              Expanded(child: _buildGameTile(context, item)),
          ],
        ),
        SizedBox(height: 14.h),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in row2)
              Expanded(child: _buildGameTile(context, item)),
            for (int i = row2.length; i < 5; i++) const Expanded(child: SizedBox()),
          ],
        ),
      ],
    );
  }

  Widget _buildGameTile(BuildContext context, _GameItem item) {
    final assetPath = kVoiceRoomGameIconAssets[item.id];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _showComingSoon(context),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 2.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _buildGameIconBox(item, assetPath),
                if (item.isNew)
                  Positioned(
                    top: -4.h,
                    right: -6.w,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.5.h),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF8A00), Color(0xFFFF5500)],
                        ),
                        borderRadius: BorderRadius.circular(8.r),
                        border: Border.all(
                          color: const Color(0xFF141414),
                          width: 1.2,
                        ),
                      ),
                      child: Text(
                        'New',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 8.5.sp,
                          fontWeight: FontWeight.w700,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 6.h),
            Text(
              item.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white,
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGameIconBox(_GameItem item, String? assetPath) {
    final placeholder = Container(
      width: 52.r,
      height: 52.r,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: item.gradient,
        ),
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: item.gradient.last.withValues(alpha: 0.32),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        item.emoji,
        style: TextStyle(fontSize: 25.sp),
      ),
    );

    if (assetPath != null && assetPath.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14.r),
        child: Image.asset(
          assetPath,
          width: 52.r,
          height: 52.r,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder,
        ),
      );
    }

    return placeholder;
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
        if (isToggleTile) {
          HapticFeedback.lightImpact();
          controller.toggleMusicPillVisibility();
        } else {
          _showComingSoon(context);
        }
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 2.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36.r,
              height: 36.r,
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
                    size: 28.r,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              displayLabel,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white,
                fontSize: 10.sp,
                fontWeight: FontWeight.w500,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
