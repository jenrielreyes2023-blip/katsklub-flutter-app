import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:provider/provider.dart';

import '../services/global_audio_player_service.dart';

/// Full-screen Now Playing music player driven by [GlobalAudioPlayerService].
///
/// Position updates (~5x/sec) are isolated inside [_NowPlayingProgressSection]
/// via [ValueListenableBuilder] so the backdrop, artwork, and controls never
/// rebuild on every tick.
class NowPlayingScreen extends StatelessWidget {
  const NowPlayingScreen({
    this.playlistTitle,
    super.key,
  });

  final String? playlistTitle;

  static Route<void> route({String? playlistTitle}) {
    return PageRouteBuilder<void>(
      pageBuilder: (_, __, ___) =>
          NowPlayingScreen(playlistTitle: playlistTitle),
      transitionsBuilder: (_, animation, __, child) {
        final offset = Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      transitionDuration: const Duration(milliseconds: 220),
    );
  }

  void _openQueueSheet(
    BuildContext context,
    GlobalAudioPlayerService player,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      isScrollControlled: true,
      builder: (sheetContext) => _NowPlayingQueueSheet(
        queue: player.queue,
        currentIndex: player.currentIndex,
        isPlaying: player.playing,
        onSelectIndex: (index) {
          Navigator.of(sheetContext).pop();
          unawaited(player.playTrack(index));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<GlobalAudioPlayerService>(
      builder: (context, player, _) {
        final track = player.currentTrack;
        if (track == null) {
          return Scaffold(
            backgroundColor: const Color(0xFF0F172A),
            body: SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.music_note_rounded,
                      color: Color(0x88FFFFFF),
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Nothing playing right now',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final artworkUrl = track.artworkUrl.trim();
        final headerLabel = (playlistTitle != null &&
                playlistTitle!.trim().isNotEmpty)
            ? playlistTitle!.trim()
            : (track.source == 'youtube' ? 'YouTube Audio' : 'Now Playing');
        final loopActive = player.loopMode != LoopMode.off;
        final loopIcon = player.loopMode == LoopMode.one
            ? Icons.repeat_one_rounded
            : Icons.repeat_rounded;

        return Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          body: Stack(
            children: [
              RepaintBoundary(
                child: _NowPlayingBackdrop(imageUrl: artworkUrl),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 40,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                _NowPlayingIconButton(
                                  key: const Key('now_playing_close_btn'),
                                  icon: Icons.keyboard_arrow_down_rounded,
                                  onTap: () => Navigator.of(context).maybePop(),
                                ),
                                Expanded(
                                  child: Column(
                                    children: [
                                      const Text(
                                        'PLAYING FROM',
                                        style: TextStyle(
                                          color: Color(0x99FFFFFF),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.1,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        headerLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _NowPlayingIconButton(
                                  key: const Key('now_playing_queue_btn'),
                                  icon: Icons.queue_music_rounded,
                                  onTap: () => _openQueueSheet(context, player),
                                ),
                              ],
                            ),
                            const SizedBox(height: 24),
                            Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 420),
                                child: Column(
                                  children: [
                                    _NowPlayingArtwork(imageUrl: artworkUrl),
                                    const SizedBox(height: 28),
                                    Text(
                                      track.title.isEmpty
                                          ? 'Audio track'
                                          : track.title,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        height: 1.18,
                                      ),
                                    ),
                                    if (track.artist.trim().isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        track.artist.trim(),
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xCCFFFFFF),
                                          fontSize: 15,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                    if (player.lastError != null &&
                                        player.lastError!.isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0x33EF4444),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: const Color(0x66EF4444),
                                          ),
                                        ),
                                        child: Text(
                                          player.lastError!,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Color(0xFFFCA5A5),
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 24),
                                    _NowPlayingProgressSection(
                                      positionListenable:
                                          player.positionNotifier,
                                      duration: player.duration,
                                      enabled: player.duration > Duration.zero,
                                      onSeek: (value) {
                                        if (player.duration.inMilliseconds <=
                                            0) {
                                          return;
                                        }
                                        final nextMs =
                                            (player.duration.inMilliseconds *
                                                    value)
                                                .round();
                                        unawaited(
                                          player.seek(
                                            Duration(milliseconds: nextMs),
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 24),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        _ControlCircle(
                                          key: const Key('now_playing_shuffle'),
                                          icon: Icons.shuffle_rounded,
                                          enabled: player.queue.length > 1,
                                          active: player.shuffleEnabled,
                                          onTap: () =>
                                              unawaited(player.toggleShuffle()),
                                        ),
                                        const SizedBox(width: 12),
                                        _ControlCircle(
                                          key: const Key('now_playing_prev'),
                                          icon: Icons.skip_previous_rounded,
                                          enabled: player.hasPrevious,
                                          onTap: () => unawaited(
                                            player.playRelative(-1),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        _MainPlayButton(
                                          key: const Key(
                                            'now_playing_play_pause',
                                          ),
                                          isPlaying: player.playing,
                                          isBuffering: player.isBuffering,
                                          onTap: () => unawaited(
                                            player.togglePlaying(),
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        _ControlCircle(
                                          key: const Key('now_playing_next'),
                                          icon: Icons.skip_next_rounded,
                                          enabled: player.hasNext,
                                          onTap: () => unawaited(
                                            player.playRelative(1),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        _ControlCircle(
                                          key: const Key('now_playing_repeat'),
                                          icon: loopIcon,
                                          enabled: true,
                                          active: loopActive,
                                          onTap: () =>
                                              unawaited(player.cycleLoopMode()),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (player.queue.length > 1)
                              TextButton.icon(
                                onPressed: () =>
                                    _openQueueSheet(context, player),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(
                                  Icons.queue_music_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  'Up Next (${player.queue.length} songs)',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              )
                            else
                              const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NowPlayingBackdrop extends StatelessWidget {
  const _NowPlayingBackdrop({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(color: Color(0xFF0F172A)),
        ),
        if (imageUrl.isNotEmpty)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Transform.scale(
              scale: 1.08,
              child: CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x730F172A),
                Color(0xD90F172A),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NowPlayingArtwork extends StatelessWidget {
  const _NowPlayingArtwork({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 260,
      height: 260,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 36,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Color(0x26FFFFFF)),
          child: imageUrl.isEmpty
              ? const Center(
                  child: Icon(
                    Icons.music_note_rounded,
                    color: Color(0x99FFFFFF),
                    size: 76,
                  ),
                )
              : CachedNetworkImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      color: Color(0x99FFFFFF),
                      size: 76,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _NowPlayingIconButton extends StatelessWidget {
  const _NowPlayingIconButton({
    required this.icon,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Ink(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0x26FFFFFF),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0x2EFFFFFF)),
          ),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _NowPlayingProgressSection extends StatefulWidget {
  const _NowPlayingProgressSection({
    required this.positionListenable,
    required this.duration,
    required this.enabled,
    required this.onSeek,
  });

  final ValueListenable<Duration> positionListenable;
  final Duration duration;
  final bool enabled;
  final ValueChanged<double> onSeek;

  @override
  State<_NowPlayingProgressSection> createState() =>
      _NowPlayingProgressSectionState();
}

class _NowPlayingProgressSectionState
    extends State<_NowPlayingProgressSection> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;

    return ValueListenableBuilder<Duration>(
      valueListenable: widget.positionListenable,
      builder: (context, position, _) {
        final progress = durationMs <= 0
            ? 0.0
            : (position.inMilliseconds / durationMs).clamp(0.0, 1.0).toDouble();
        final sliderValue = (_dragValue ?? progress).clamp(0.0, 1.0);
        final displayTime = _dragValue != null && durationMs > 0
            ? Duration(milliseconds: (durationMs * _dragValue!).round())
            : position;

        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: Colors.white,
                inactiveTrackColor: const Color(0x40FFFFFF),
                thumbColor: Colors.white,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(
                value: sliderValue,
                onChangeStart: widget.enabled
                    ? (v) => setState(() => _dragValue = v)
                    : null,
                onChanged: widget.enabled
                    ? (v) => setState(() => _dragValue = v)
                    : null,
                onChangeEnd: widget.enabled
                    ? (v) {
                        setState(() => _dragValue = null);
                        widget.onSeek(v);
                      }
                    : null,
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Text(
                    _formatDuration(displayTime),
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _formatDuration(widget.duration),
                    style: const TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static String _formatDuration(Duration value) {
    final totalSeconds = value.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
    }
    return '$minutes:$seconds';
  }
}

class _ControlCircle extends StatelessWidget {
  const _ControlCircle({
    required this.icon,
    required this.enabled,
    required this.onTap,
    this.active = false,
    super.key,
  });

  final IconData icon;
  final bool enabled;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Material(
          color: active ? const Color(0xFF4F46E5) : const Color(0x26FFFFFF),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? onTap : null,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _MainPlayButton extends StatelessWidget {
  const _MainPlayButton({
    required this.isPlaying,
    required this.isBuffering,
    required this.onTap,
    super.key,
  });

  final bool isPlaying;
  final bool isBuffering;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      height: 68,
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: isBuffering ? null : onTap,
          child: Center(
            child: isBuffering
                ? const SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      color: Color(0xFF4F46E5),
                    ),
                  )
                : Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: const Color(0xFF4F46E5),
                    size: 34,
                  ),
          ),
        ),
      ),
    );
  }
}

class _NowPlayingQueueSheet extends StatelessWidget {
  const _NowPlayingQueueSheet({
    required this.queue,
    required this.currentIndex,
    required this.isPlaying,
    required this.onSelectIndex,
  });

  final List<GlobalAudioQueueItem> queue;
  final int currentIndex;
  final bool isPlaying;
  final ValueChanged<int> onSelectIndex;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
                color: const Color(0xFFD1D5DB),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Up Next (${queue.length})',
                    style: const TextStyle(
                      color: Color(0xFF111827),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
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
                        color: active
                            ? const Color(0xFF4F46E5)
                            : const Color(0xFFE5E7EB),
                      ),
                    ),
                    tileColor: active ? const Color(0xFFEEF2FF) : Colors.white,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: item.artworkUrl.isEmpty
                            ? const ColoredBox(
                                color: Color(0xFFF3F4F6),
                                child: Icon(Icons.music_note_rounded),
                              )
                            : CachedNetworkImage(
                                imageUrl: item.artworkUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) => const ColoredBox(
                                  color: Color(0xFFF3F4F6),
                                  child: Icon(Icons.music_note_rounded),
                                ),
                              ),
                      ),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      item.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Icon(
                      active && isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.play_arrow_rounded,
                      color: active
                          ? const Color(0xFF4F46E5)
                          : const Color(0xFF6B7280),
                    ),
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
