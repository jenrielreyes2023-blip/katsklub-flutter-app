import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../config/api_config.dart';

/// A small remote picture that never plays: a GIF or animated WebP shows its
/// first frame and stops. For rows of avatars, where playing costs battery and
/// smooth scrolling.
class StillNetworkImage extends StatelessWidget {
  const StillNetworkImage({
    required this.url,
    required this.cacheWidth,
    required this.placeholderColor,
    required this.fallback,
    super.key,
  });

  final String url;

  /// Decoded width in pixels.
  final int cacheWidth;
  final Color placeholderColor;

  /// Shown when there is no picture or it cannot be loaded.
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    if (url.trim().isEmpty) return fallback;
    // With tickers off, Image stops after the first frame. A plain Image,
    // because the fade of CachedNetworkImage would be stopped too, at invisible.
    return TickerMode(
      enabled: false,
      child: Image(
        image: ResizeImage(
          CachedNetworkImageProvider(ApiConfig.assetUrl(url)),
          width: cacheWidth,
        ),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, _) => SizedBox.expand(
          child: frame == null ? ColoredBox(color: placeholderColor) : child,
        ),
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
