import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../services/global_audio_player_service.dart';

/// Reusable, theme-aware "Up Next" queue bottom sheet for [NowPlayingScreen]
/// and other global audio surfaces.
class NowPlayingQueueSheet extends StatelessWidget {
  const NowPlayingQueueSheet({
    required this.queue,
    required this.currentIndex,
    required this.isPlaying,
    required this.onSelectIndex,
    super.key,
  });

  final List<GlobalAudioQueueItem> queue;
  final int currentIndex;
  final bool isPlaying;
  final ValueChanged<int> onSelectIndex;

  static Future<void> show({
    required BuildContext context,
    required List<GlobalAudioQueueItem> queue,
    required int currentIndex,
    required bool isPlaying,
    required ValueChanged<int> onSelectIndex,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      isScrollControlled: true,
      builder: (sheetContext) => NowPlayingQueueSheet(
        queue: queue,
        currentIndex: currentIndex,
        isPlaying: isPlaying,
        onSelectIndex: (index) {
          Navigator.of(sheetContext).pop();
          onSelectIndex(index);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF18191A) : Colors.white;
    final handleColor =
        isDark ? const Color(0xFF3A3B3C) : const Color(0xFFD1D5DB);
    final titleColor =
        isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827);
    final subtleColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final borderColor =
        isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);
    final tileBg = isDark ? const Color(0xFF202124) : Colors.white;
    final activeTileBg =
        isDark ? const Color(0xFF262A44) : const Color(0xFFEEF2FF);
    final activeAccent =
        isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
    final placeholderBg =
        isDark ? const Color(0xFF2C2D2E) : const Color(0xFFF3F4F6);

    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return Material(
      color: sheetBg,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: isDark
            ? BoxDecoration(
                border: Border(top: BorderSide(color: borderColor, width: 0.8)),
              )
            : null,
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomPadding),
        child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.68,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: handleColor,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Up Next (${queue.length})',
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: subtleColor),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: queue.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = queue[index];
                  final active = index == currentIndex;
                  return ListTile(
                    onTap: () => onSelectIndex(index),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: active ? activeAccent : borderColor,
                      ),
                    ),
                    tileColor: active ? activeTileBg : tileBg,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: item.artworkUrl.isEmpty
                            ? ColoredBox(
                                color: placeholderBg,
                                child: Icon(
                                  Icons.music_note_rounded,
                                  color: subtleColor,
                                ),
                              )
                            : CachedNetworkImage(
                                imageUrl: item.artworkUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => ColoredBox(
                                  color: placeholderBg,
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    color: subtleColor,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? activeAccent : titleColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      item.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: subtleColor, fontSize: 12),
                    ),
                    trailing: Icon(
                      active && isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.play_arrow_rounded,
                      color: active ? activeAccent : subtleColor,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
