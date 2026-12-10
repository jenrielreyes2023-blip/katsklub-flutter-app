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
    final cardWidth = math.min(252.w, screenWidth - 68.w);
    final coverUrl = _resolveCoverUrl();
    final avatarUrl = _resolveAvatarUrl();
    final avatarFrame = _resolveAvatarFrame();
    final location = _resolveLocation();
    final fullName = _resolveFullName();
    final gender = (_hydratedProfile?.gender?.trim().isNotEmpty == true)
        ? _hydratedProfile!.gender
        : widget.user.gender;

    final coverHeight = 82.h;
    final avatarRadius = 26.r;

    return Container(
      width: cardWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF141620),
        borderRadius: BorderRadius.circular(18.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.58),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(
          color: widget.isRoomOwner
              ? const Color(0xFFFFB800).withValues(alpha: 0.42)
              : Colors.white.withValues(alpha: 0.16),
          width: 1.0,
        ),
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

              // Top-right Manage (optional) & Close buttons
              Positioned(
                top: 8.h,
                right: 8.w,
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
                      SizedBox(width: 5.w),
                    ],
                    _buildCoverIconButton(
                      icon: Icons.close_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Left-aligned Avatar + Right Info Column (Name + Gender + Owner/Admin tag -> Charm Level -> Place)
          Transform.translate(
            offset: Offset(0, -18.h),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12.w),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap: _openFullProfile,
                    child: Container(
                      padding: EdgeInsets.all(2.2.r),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF141620),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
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
                          width: widget.isRoomOwner ? 1.6 : 1.2,
                        ),
                        initials: fullName.isNotEmpty ? fullName[0].toUpperCase() : '?',
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _openFullProfile,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Row 1: Name + Gender + Owner/Admin pill (same style as chat bubble)
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  fullName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: Colors.white,
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                              ),
                              _buildGenderBadge(gender),
                              if (widget.isRoomOwner) ...[
                                SizedBox(width: 4.w),
                                _buildRolePill('Owner', const Color(0xFFEAB308)),
                              ] else if (widget.isRoomAdmin) ...[
                                SizedBox(width: 4.w),
                                _buildRolePill('Admin', const Color(0xFF38BDF8)),
                              ],
                            ],
                          ),

                          // Row 2: Charm Level badge directly below Name
                          SizedBox(height: 4.h),
                          Image.asset(
                            widget.user.charmBadgeAsset,
                            height: 13.h,
                            cacheHeight: 39,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                          ),

                          // Row 3: Place / Location directly below Charm Level
                          SizedBox(height: 4.h),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.location_on_rounded,
                                size: 11.r,
                                color: location.isNotEmpty
                                    ? const Color(0xFFFF6B9D)
                                    : Colors.white.withValues(alpha: 0.4),
                              ),
                              SizedBox(width: 2.5.w),
                              Flexible(
                                child: Text(
                                  location.isNotEmpty ? location : 'Region not set',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    color: location.isNotEmpty
                                        ? Colors.white.withValues(alpha: 0.80)
                                        : Colors.white.withValues(alpha: 0.42),
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Divider
          Divider(
            height: 1,
            thickness: 0.7,
            color: Colors.white.withValues(alpha: 0.08),
          ),

          // Bottom Action Buttons
          Padding(
            padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 12.h),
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
        width: 24.w,
        height: 24.w,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.48),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.7,
          ),
        ),
        child: Icon(
          icon,
          color: Colors.white.withValues(alpha: 0.92),
          size: 14.r,
        ),
      ),
    );
  }

  Widget _buildRolePill(String label, Color bgColor) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.5.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999.r),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'SF Pro Rounded',
          color: Colors.white,
          fontSize: 8.5.sp,
          fontWeight: FontWeight.w400,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _buildGenderBadge(String? gender) {
    final g = (gender ?? '').trim().toLowerCase();
    final isMale = g == 'male' || g == 'm' || g == 'boy' || g == 'lalaki';
    final isFemale = g == 'female' || g == 'f' || g == 'girl' || g == 'babae';
    if (!isMale && !isFemale) return const SizedBox.shrink();

    final color = isMale ? const Color(0xFF60A5FA) : const Color(0xFFF472B6);
    return Container(
      margin: EdgeInsets.only(left: 4.w),
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6.r),
      ),
      child: Icon(
        isMale ? Icons.male_rounded : Icons.female_rounded,
        color: color,
        size: 10.5.r,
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
        SizedBox(width: 8.w),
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
        SizedBox(width: 8.w),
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
        height: 33.h,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          borderRadius: BorderRadius.circular(11.r),
          boxShadow: [
            BoxShadow(
              color: shadowColor.withValues(alpha: 0.30),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 13.5.r),
            SizedBox(width: 4.5.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white,
                  fontSize: 11.sp,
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
