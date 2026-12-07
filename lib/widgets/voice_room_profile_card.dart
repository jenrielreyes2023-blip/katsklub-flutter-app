import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../config/api_config.dart';
import '../models/user.dart';
import '../models/voice_room.dart';
import '../screens/user_profile_screen.dart';
import '../services/auth_service.dart';
import '../services/feed_service.dart';
import 'user_avatar_with_frame.dart';

/// Centered Profile Card modal shown when tapping an occupied seat in a Voice Room.
class VoiceRoomProfileCard extends StatefulWidget {
  const VoiceRoomProfileCard({
    super.key,
    required this.user,
    required this.isRoomOwner,
    required this.isRoomAdmin,
    required this.isMe,
    this.isMuted = false,
    this.onFlirt,
    this.onSendGift,
    this.onToggleMute,
    this.onLeaveSeat,
    this.onHostStageOptions,
    this.onMoreOptions,
  });

  final VoiceRoomUser user;
  final bool isRoomOwner;
  final bool isRoomAdmin;
  final bool isMe;
  final bool isMuted;
  final VoidCallback? onFlirt;
  final VoidCallback? onSendGift;
  final VoidCallback? onToggleMute;
  final VoidCallback? onLeaveSeat;
  final VoidCallback? onHostStageOptions;
  final VoidCallback? onMoreOptions;

  static Future<void> show(
    BuildContext context, {
    required VoiceRoomUser user,
    required bool isRoomOwner,
    required bool isRoomAdmin,
    required bool isMe,
    bool isMuted = false,
    VoidCallback? onFlirt,
    VoidCallback? onSendGift,
    VoidCallback? onToggleMute,
    VoidCallback? onLeaveSeat,
    VoidCallback? onHostStageOptions,
    VoidCallback? onMoreOptions,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'VoiceRoomProfileCard',
      barrierColor: Colors.black.withValues(alpha: 0.65),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: VoiceRoomProfileCard(
              user: user,
              isRoomOwner: isRoomOwner,
              isRoomAdmin: isRoomAdmin,
              isMe: isMe,
              isMuted: isMuted,
              onFlirt: onFlirt,
              onSendGift: onSendGift,
              onToggleMute: onToggleMute,
              onLeaveSeat: onLeaveSeat,
              onHostStageOptions: onHostStageOptions,
              onMoreOptions: onMoreOptions,
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  @override
  State<VoiceRoomProfileCard> createState() => _VoiceRoomProfileCardState();
}

class _VoiceRoomProfileCardState extends State<VoiceRoomProfileCard> {
  User? _hydratedProfile;

  @override
  void initState() {
    super.initState();
    _hydrateProfile();
  }

  Future<void> _hydrateProfile() async {
    final username = widget.user.username.trim();
    if (username.isEmpty) return;
    try {
      final profile = await FeedService().loadUserProfile(username);
      if (mounted && profile != null) {
        setState(() {
          _hydratedProfile = profile;
        });
      }
    } catch (_) {
      // Keep initial VoiceRoomUser data silently if network fetch fails
    }
  }

  String _resolveCoverUrl() {
    final hydrated = _hydratedProfile?.coverUrl?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    final fromSeat = widget.user.coverUrl?.trim();
    if (fromSeat != null && fromSeat.isNotEmpty) return fromSeat;
    if (widget.isMe) {
      final meCover = AuthService().currentUser?.coverUrl?.trim();
      if (meCover != null && meCover.isNotEmpty) return meCover;
    }
    return '';
  }

  String _resolveAvatarUrl() {
    final hydrated = _hydratedProfile?.avatarUrl?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    return widget.user.avatarUrl;
  }

  String? _resolveAvatarFrame() {
    final hydrated = _hydratedProfile?.avatarFrame?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    if (widget.user.avatarFrame != null && widget.user.avatarFrame!.isNotEmpty) {
      return widget.user.avatarFrame;
    }
    if (widget.isMe) {
      return AuthService().currentUser?.avatarFrame;
    }
    return null;
  }

  String _resolveLocation() {
    final hydrated = _hydratedProfile?.location?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    final fromSeat = widget.user.location?.trim();
    if (fromSeat != null && fromSeat.isNotEmpty) return fromSeat;
    if (widget.isMe) {
      final meLoc = AuthService().currentUser?.location?.trim();
      if (meLoc != null && meLoc.isNotEmpty) return meLoc;
    }
    return '';
  }

  String _resolveFullName() {
    final hydrated = _hydratedProfile?.fullName?.trim();
    if (hydrated != null && hydrated.isNotEmpty) return hydrated;
    if (widget.user.fullName.trim().isNotEmpty) return widget.user.fullName.trim();
    return widget.user.username;
  }

  void _openFullProfile() {
    final username = widget.user.username.trim();
    if (username.isEmpty) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(username: username),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = math.min(320.w, screenWidth - 36.w);
    final coverUrl = _resolveCoverUrl();
    final avatarUrl = _resolveAvatarUrl();
    final avatarFrame = _resolveAvatarFrame();
    final location = _resolveLocation();
    final fullName = _resolveFullName();

    final coverHeight = 122.h;
    final avatarRadius = 38.r;

    return Container(
      width: cardWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF141620),
        borderRadius: BorderRadius.circular(24.r),
        border: Border.all(
          color: widget.isRoomOwner
              ? const Color(0xFFFFB800).withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.14),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Cover Photo + Overlapping Avatar
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              // Cover Photo Area
              SizedBox(
                width: double.infinity,
                height: coverHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (coverUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: ApiConfig.assetUrl(coverUrl),
                        fit: BoxFit.cover,
                        placeholder: (_, __) => _buildDefaultCoverGradient(),
                        errorWidget: (_, __, ___) => _buildDefaultCoverGradient(),
                      )
                    else
                      _buildDefaultCoverGradient(),
                    // Smooth dark gradient blend into card body
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.25),
                            Colors.black.withValues(alpha: 0.10),
                            const Color(0xFF141620).withValues(alpha: 0.85),
                            const Color(0xFF141620),
                          ],
                          stops: const [0.0, 0.45, 0.85, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Top-left Charm Level Badge
              Positioned(
                top: 10.h,
                left: 12.w,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14.r),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        widget.user.charmBadgeAsset,
                        height: 18.h,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.auto_awesome_rounded,
                          color: const Color(0xFFFFD166),
                          size: 14.r,
                        ),
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'Lv.${widget.user.charmLevel}',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Top-right Manage (optional) & Close buttons
              Positioned(
                top: 10.h,
                right: 10.w,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.onMoreOptions != null) ...[
                      _buildCoverIconButton(
                        icon: Icons.more_horiz_rounded,
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onMoreOptions?.call();
                        },
                      ),
                      SizedBox(width: 6.w),
                    ],
                    _buildCoverIconButton(
                      icon: Icons.close_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // Overlapping Avatar
              Positioned(
                top: coverHeight - avatarRadius - 4.h,
                child: GestureDetector(
                  onTap: _openFullProfile,
                  child: Container(
                    padding: EdgeInsets.all(3.r),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF141620),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: UserAvatarWithFrame(
                      avatarUrl: avatarUrl,
                      avatarFrame: avatarFrame,
                      radius: avatarRadius,
                      preserveLayoutFootprint: true,
                      border: Border.all(
                        color: widget.isRoomOwner
                            ? const Color(0xFFFFB800)
                            : Colors.white.withValues(alpha: 0.25),
                        width: widget.isRoomOwner ? 2.2 : 1.6,
                      ),
                      initials: fullName.isNotEmpty ? fullName[0].toUpperCase() : '?',
                    ),
                  ),
                ),
              ),
            ],
          ),

          SizedBox(height: avatarRadius + 8.h),

          // Name + Owner / Admin Badge
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 18.w),
            child: GestureDetector(
              onTap: _openFullProfile,
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6.w,
                runSpacing: 4.h,
                children: [
                  Text(
                    fullName,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white,
                      fontSize: 17.5.sp,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (widget.isRoomOwner)
                    _buildRoleBadge(
                      label: 'Owner',
                      icon: Icons.workspace_premium_rounded,
                      gradient: const [Color(0xFFFFD166), Color(0xFFF59E0B)],
                      textColor: const Color(0xFF2B1800),
                    )
                  else if (widget.isRoomAdmin)
                    _buildRoleBadge(
                      label: 'Admin',
                      icon: Icons.shield_rounded,
                      gradient: const [Color(0xFF38BDF8), Color(0xFF2563EB)],
                      textColor: Colors.white,
                    ),
                ],
              ),
            ),
          ),

          if (widget.user.username.isNotEmpty) ...[
            SizedBox(height: 2.h),
            Text(
              '@${widget.user.username}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.52),
                fontSize: 12.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],

          // Region / Location Row
          SizedBox(height: 8.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14.r),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.location_on_rounded,
                  size: 13.r,
                  color: location.isNotEmpty
                      ? const Color(0xFFFF6B9D)
                      : Colors.white.withValues(alpha: 0.4),
                ),
                SizedBox(width: 4.w),
                Flexible(
                  child: Text(
                    location.isNotEmpty ? location : 'Region not set',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: location.isNotEmpty
                          ? Colors.white.withValues(alpha: 0.88)
                          : Colors.white.withValues(alpha: 0.45),
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),

          SizedBox(height: 18.h),

          // Divider
          Divider(
            height: 1,
            thickness: 0.8,
            color: Colors.white.withValues(alpha: 0.08),
          ),

          // Bottom Action Buttons
          Padding(
            padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 16.h),
            child: widget.isMe ? _buildSelfActions() : _buildOtherUserActions(),
          ),
        ],
      ),
    );
  }

  Widget _buildDefaultCoverGradient() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF3B1D5E),
            Color(0xFF1F2242),
            Color(0xFF4C1D4B),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverIconButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30.w,
        height: 30.w,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.48),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.8,
          ),
        ),
        child: Icon(
          icon,
          color: Colors.white.withValues(alpha: 0.92),
          size: 17.r,
        ),
      ),
    );
  }

  Widget _buildRoleBadge({
    required String label,
    required IconData icon,
    required List<Color> gradient,
    required Color textColor,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 2.5.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: gradient),
        borderRadius: BorderRadius.circular(10.r),
        boxShadow: [
          BoxShadow(
            color: gradient.last.withValues(alpha: 0.35),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11.r, color: textColor),
          SizedBox(width: 3.w),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: textColor,
              fontSize: 10.sp,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtherUserActions() {
    return Row(
      children: [
        // Flirt Button
        Expanded(
          child: _buildActionButton(
            label: 'Flirt',
            icon: Icons.favorite_rounded,
            gradient: const [Color(0xFFFF4D8D), Color(0xFFE11D48)],
            shadowColor: const Color(0xFFFF4D8D),
            onTap: () {
              Navigator.of(context).pop();
              widget.onFlirt?.call();
            },
          ),
        ),
        SizedBox(width: 10.w),
        // Send Gifts Button
        Expanded(
          child: _buildActionButton(
            label: 'Send Gifts',
            icon: Icons.card_giftcard_rounded,
            gradient: const [Color(0xFFFFB800), Color(0xFFF97316)],
            shadowColor: const Color(0xFFFFB800),
            onTap: () {
              Navigator.of(context).pop();
              widget.onSendGift?.call();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSelfActions() {
    return Row(
      children: [
        Expanded(
          child: _buildActionButton(
            label: widget.isMuted ? 'Unmute Mic' : 'Mute Mic',
            icon: widget.isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
            gradient: widget.isMuted
                ? const [Color(0xFFEF4444), Color(0xFFDC2626)]
                : const [Color(0xFF22C55E), Color(0xFF16A34A)],
            shadowColor: widget.isMuted
                ? const Color(0xFFEF4444)
                : const Color(0xFF22C55E),
            onTap: () {
              Navigator.of(context).pop();
              widget.onToggleMute?.call();
            },
          ),
        ),
        SizedBox(width: 10.w),
        if (widget.isRoomOwner)
          Expanded(
            child: _buildActionButton(
              label: 'Stage Options',
              icon: Icons.tune_rounded,
              gradient: const [Color(0xFF8B5CF6), Color(0xFF6366F1)],
              shadowColor: const Color(0xFF8B5CF6),
              onTap: () {
                Navigator.of(context).pop();
                widget.onHostStageOptions?.call();
              },
            ),
          )
        else
          Expanded(
            child: _buildActionButton(
              label: 'Leave Mic',
              icon: Icons.arrow_downward_rounded,
              gradient: const [Color(0xFF475569), Color(0xFF334155)],
              shadowColor: const Color(0xFF334155),
              onTap: () {
                Navigator.of(context).pop();
                widget.onLeaveSeat?.call();
              },
            ),
          ),
      ],
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required List<Color> gradient,
    required Color shadowColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 42.h,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          borderRadius: BorderRadius.circular(14.r),
          boxShadow: [
            BoxShadow(
              color: shadowColor.withValues(alpha: 0.34),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 17.r),
            SizedBox(width: 6.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
