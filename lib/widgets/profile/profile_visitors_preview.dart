import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../config/api_config.dart';
import '../../models/user.dart';

/// The overlapping visitor faces and "+N" badge on the owner's profile.
///
/// Listens to [preview] itself, so new visitors redraw only this row and not
/// the whole profile.
class ProfileVisitorsPreview extends StatelessWidget {
  const ProfileVisitorsPreview({
    required this.preview,
    required this.onTap,
    super.key,
  });

  final ValueListenable<VisitorsPreview> preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ValueListenableBuilder<VisitorsPreview>(
        valueListenable: preview,
        builder: (context, value, _) {
          final visitors = value.visitors.take(3).toList();
          if (visitors.isEmpty) return const SizedBox.shrink();
          final isDark = Theme.of(context).brightness == Brightness.dark;

          return GestureDetector(
            onTap: onTap,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14.0 * (visitors.length - 1) + 24.0,
                    height: 24,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var i = 0; i < visitors.length; i++)
                          Positioned(
                            left: i * 14.0,
                            top: 0,
                            child: _VisitorFace(
                              visitor: visitors[i],
                              isDark: isDark,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Text(
                        'Visitors',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 12.5.sp,
                          color: isDark
                              ? const Color(0xFF9CA3AF)
                              : const Color(0xFF65676B),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (value.newCount > 0)
                        Positioned(
                          right: -16,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF5E3A),
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFFF5E3A).withValues(alpha: 0.4),
                                  blurRadius: 4,
                                  spreadRadius: 0.5,
                                )
                              ],
                            ),
                            child: Text(
                              '+${value.newCount}',
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                color: Colors.white,
                                fontSize: 8.5.sp,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _VisitorFace extends StatelessWidget {
  const _VisitorFace({required this.visitor, required this.isDark});

  final ProfileVisitorInfo visitor;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: isDark ? const Color(0xFF18191A) : Colors.white,
          width: 1.5,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: visitor.avatarUrl.isEmpty
            ? _fallback()
            // With tickers off, Image shows the first frame of a GIF or
            // animated WebP and then stops. A plain Image, because the fade of
            // CachedNetworkImage would be stopped too, at invisible.
            : TickerMode(
                enabled: false,
                child: Image(
                  image: ResizeImage(
                    CachedNetworkImageProvider(
                      ApiConfig.assetUrl(visitor.avatarUrl),
                    ),
                    width: 60,
                  ),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  frameBuilder: (context, child, frame, _) => frame == null
                      ? ColoredBox(
                          color: isDark
                              ? const Color(0xFF2D2E30)
                              : const Color(0xFFE6EBF2),
                          child: const SizedBox.expand(),
                        )
                      : SizedBox.expand(child: child),
                  errorBuilder: (_, __, ___) => _fallback(),
                ),
              ),
      ),
    );
  }

  Widget _fallback() {
    final username = visitor.username;
    final initial = username.isNotEmpty ? username[0].toUpperCase() : 'K';
    return Container(
      color: const Color(0xFFFFEADC),
      child: Center(
        child: Text(
          initial,
          style: const TextStyle(
            color: Color(0xFFFF5E3A),
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}
