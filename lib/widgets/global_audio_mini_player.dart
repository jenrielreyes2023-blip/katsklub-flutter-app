import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/playlist_screen.dart';
import '../services/global_audio_player_service.dart';

class GlobalAudioMiniPlayer extends StatefulWidget {
  const GlobalAudioMiniPlayer({super.key});

  @override
  State<GlobalAudioMiniPlayer> createState() => _GlobalAudioMiniPlayerState();
}

class _GlobalAudioMiniPlayerState extends State<GlobalAudioMiniPlayer>
    with SingleTickerProviderStateMixin {
  static const double _discSize = 52;
  static const double _collapsedVisibleWidth = _discSize / 2;
  static const double _expandedPanelWidth = 216;
  static const double _expandedHeight = 62;
  static const double _expandedGap = 8;
  static const double _expandedInset = 12;
  static const double _topInset = 20;
  static const double _bottomInset = 20;
  static const Duration _snapDuration = Duration(milliseconds: 220);
  static const Duration _rotationDuration = Duration(seconds: 14);
  static const Duration _autoCollapseDelay = Duration(seconds: 7);

  late final AnimationController _rotationController;

  bool _isDockedLeft = false;
  bool _isExpanded = false;
  bool _isDragging = false;
  bool _hasInitializedPosition = false;
  bool _wasPlaying = false;

  Timer? _autoCollapseTimer;
  double _top = 180;
  double? _dragLeft;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: _rotationDuration,
    );
  }

  @override
  void dispose() {
    _autoCollapseTimer?.cancel();
    _rotationController.dispose();
    super.dispose();
  }

  void _syncRotation(bool playing) {
    if (playing == _wasPlaying) {
      return;
    }
    _wasPlaying = playing;
    if (playing) {
      _rotationController.repeat(
        min: _rotationController.value,
        max: 1,
        period: _rotationDuration,
      );
    } else {
      _rotationController.stop(canceled: false);
    }
  }

  void _ensureInitialPosition(Size size, EdgeInsets padding) {
    if (_hasInitializedPosition || size.height <= 0) {
      return;
    }
    _hasInitializedPosition = true;
    _top = _clampTop(size.height * 0.32, size.height, padding);
  }

  double _clampTop(double value, double height, EdgeInsets padding) {
    final minTop = padding.top + _topInset;
    final maxTop = height - padding.bottom - _discSize - _bottomInset;
    if (maxTop <= minTop) {
      return minTop;
    }
    return value.clamp(minTop, maxTop).toDouble();
  }

  double _collapsedLeft(double width) {
    return _isDockedLeft
        ? -(_discSize - _collapsedVisibleWidth)
        : width - _collapsedVisibleWidth;
  }

  double _expandedLeft(double width) {
    final expandedWidth = _discSize + _expandedGap + _expandedPanelWidth;
    return _isDockedLeft
        ? _expandedInset
        : width - expandedWidth - _expandedInset;
  }

  double _restingLeft(double width) {
    return _isExpanded ? _expandedLeft(width) : _collapsedLeft(width);
  }

  void _scheduleAutoCollapse() {
    _autoCollapseTimer?.cancel();
    _autoCollapseTimer = Timer(_autoCollapseDelay, () {
      if (!mounted || !_isExpanded || _isDragging) {
        return;
      }
      setState(() {
        _isExpanded = false;
      });
    });
  }

  void _cancelAutoCollapse() {
    _autoCollapseTimer?.cancel();
    _autoCollapseTimer = null;
  }

  Future<void> _openPlaylist(BuildContext context, int? playlistId) async {
    if (playlistId == null) {
      return;
    }
    _cancelAutoCollapse();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistScreen(playlistId: playlistId),
      ),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _isExpanded = false;
    });
  }

  Future<void> _openTrackDetails(
    BuildContext context,
    GlobalAudioPlayerService player,
    GlobalAudioQueueItem track,
  ) async {
    if (track.playlistId != null) {
      _cancelAutoCollapse();
      await _openPlaylist(context, track.playlistId);
      return;
    }
    _scheduleAutoCollapse();
    await player.togglePlaying();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<GlobalAudioPlayerService>(
      builder: (context, player, child) {
        final track = player.currentTrack;
        if (track == null || player.hidden || player.isVoiceRoomMode) {
          _syncRotation(false);
          return const SizedBox.shrink();
        }

        _syncRotation(player.playing);

        final size = MediaQuery.sizeOf(context);
        final padding = MediaQuery.paddingOf(context);
        _ensureInitialPosition(size, padding);
        final top = _clampTop(_top, size.height, padding);
        final left = _isDragging
            ? (_dragLeft ?? _restingLeft(size.width))
            : _restingLeft(size.width);

        final maxLeft = _isExpanded
            ? size.width -
                (_discSize + _expandedGap + _expandedPanelWidth) -
                _expandedInset
            : size.width - _collapsedVisibleWidth;

        return AnimatedPositioned(
          duration: _isDragging ? Duration.zero : _snapDuration,
          curve: Curves.easeOutCubic,
          top: top,
          left: left,
          child: GestureDetector(
            key: const Key('mini_player_disc_gesture'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!_isExpanded) {
                setState(() {
                  _isExpanded = true;
                });
                _scheduleAutoCollapse();
                return;
              }
              _scheduleAutoCollapse();
              unawaited(player.togglePlaying());
            },
            onPanStart: (_) {
              _cancelAutoCollapse();
              setState(() {
                _isDragging = true;
                _dragLeft = _restingLeft(size.width);
              });
            },
            onPanUpdate: (details) {
              setState(() {
                _dragLeft =
                    ((_dragLeft ?? _restingLeft(size.width)) + details.delta.dx)
                        .clamp(-(_discSize - _collapsedVisibleWidth), maxLeft)
                        .toDouble();
                _top = _clampTop(_top + details.delta.dy, size.height, padding);
              });
            },
            onPanEnd: (_) {
              final currentLeft = _dragLeft ?? _restingLeft(size.width);
              final discCenterX = _isExpanded
                  ? (_isDockedLeft
                      ? currentLeft + (_discSize / 2)
                      : currentLeft +
                          _expandedPanelWidth +
                          _expandedGap +
                          (_discSize / 2))
                  : currentLeft + (_discSize / 2);
              setState(() {
                _isDockedLeft = discCenterX < (size.width / 2);
                _isDragging = false;
                _isExpanded = false;
                _dragLeft = null;
              });
            },
            onPanCancel: () {
              if (!_isDragging) {
                return;
              }
              _cancelAutoCollapse();
              setState(() {
                _isDragging = false;
                _dragLeft = null;
              });
            },
            child: _DiscBody(
              rotation: _rotationController,
              artworkUrl: track.artworkUrl,
              title: track.title,
              artist: track.artist,
              playing: player.playing,
              positionListenable: player.positionNotifier,
              duration: player.duration,
              hasPrevious: player.hasPrevious,
              hasNext: player.hasNext,
              isExpanded: _isExpanded,
              isDockedLeft: _isDockedLeft,
              canOpen: track.playlistId != null || track.source == 'youtube',
              onOpen: () {
                unawaited(_openTrackDetails(context, player, track));
              },
              onTogglePlaying: () {
                _scheduleAutoCollapse();
                unawaited(player.togglePlaying());
              },
              onPrevious: player.hasPrevious
                  ? () {
                      _scheduleAutoCollapse();
                      unawaited(player.playRelative(-1));
                    }
                  : null,
              onNext: player.hasNext
                  ? () {
                      _scheduleAutoCollapse();
                      unawaited(player.playRelative(1));
                    }
                  : null,
              onClose: () {
                _cancelAutoCollapse();
                setState(() {
                  _isExpanded = false;
                });
                unawaited(player.clearPlayer());
              },
            ),
          ),
        );
      },
    );
  }
}

class _DiscBody extends StatelessWidget {
  const _DiscBody({
    required this.rotation,
    required this.artworkUrl,
    required this.title,
    required this.artist,
    required this.playing,
    required this.positionListenable,
    required this.duration,
    required this.hasPrevious,
    required this.hasNext,
    required this.isExpanded,
    required this.isDockedLeft,
    required this.canOpen,
    required this.onOpen,
    required this.onTogglePlaying,
    required this.onClose,
    this.onPrevious,
    this.onNext,
  });

  final Animation<double> rotation;
  final String artworkUrl;
  final String title;
  final String artist;
  final bool playing;
  final ValueListenable<Duration> positionListenable;
  final Duration duration;
  final bool hasPrevious;
  final bool hasNext;
  final bool isExpanded;
  final bool isDockedLeft;
  final bool canOpen;
  final VoidCallback onOpen;
  final VoidCallback onTogglePlaying;
  final VoidCallback onClose;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final safeTitle = title.trim().isEmpty ? 'Audio track' : title.trim();
    final safeArtist = artist.trim();

    final panel = isExpanded
        ? Material(
            color: Colors.transparent,
            child: Container(
              width: _GlobalAudioMiniPlayerState._expandedPanelWidth,
              height: _GlobalAudioMiniPlayerState._expandedHeight,
              padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.8,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: canOpen ? onOpen : null,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  safeTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                                ),
                                if (safeArtist.isNotEmpty) ...[
                                  const SizedBox(height: 1),
                                  Text(
                                    safeArtist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xCCFFFFFF),
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      height: 1.15,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (hasPrevious && onPrevious != null)
                          _MiniControlButton(
                            key: const Key('mini_player_prev'),
                            icon: Icons.skip_previous_rounded,
                            tooltip: 'Previous',
                            onTap: onPrevious!,
                          ),
                        _MiniControlButton(
                          key: const Key('mini_player_play_pause'),
                          icon: playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          tooltip: playing ? 'Pause' : 'Play',
                          emphasized: true,
                          onTap: onTogglePlaying,
                        ),
                        if (hasNext && onNext != null)
                          _MiniControlButton(
                            key: const Key('mini_player_next'),
                            icon: Icons.skip_next_rounded,
                            tooltip: 'Next',
                            onTap: onNext!,
                          ),
                        _MiniControlButton(
                          key: const Key('mini_player_close'),
                          icon: Icons.close_rounded,
                          tooltip: 'Stop',
                          onTap: onClose,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: ValueListenableBuilder<Duration>(
                      valueListenable: positionListenable,
                      builder: (context, position, _) {
                        final totalMs = duration.inMilliseconds;
                        final ratio = totalMs <= 0
                            ? 0.0
                            : (position.inMilliseconds / totalMs)
                                .clamp(0.0, 1.0)
                                .toDouble();
                        return LinearProgressIndicator(
                          value: ratio,
                          minHeight: 2.5,
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFFEF4444),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          )
        : null;

    final disc = RepaintBoundary(
      child: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        RotationTransition(
          turns: rotation,
          child: Container(
            width: _GlobalAudioMiniPlayerState._discSize,
            height: _GlobalAudioMiniPlayerState._discSize,
            decoration: const BoxDecoration(shape: BoxShape.circle),
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFF8FAFC),
                          Color(0xFFD1D5DB),
                          Color(0xFF9CA3AF),
                        ],
                      ),
                    ),
                  ),
                  if (artworkUrl.trim().isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: artworkUrl,
                      fit: BoxFit.cover,
                      errorWidget: (context, url, error) =>
                          const SizedBox.shrink(),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withValues(alpha: 0.18),
                          Colors.black.withValues(alpha: 0.22),
                        ],
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.88),
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.black.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -2,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.black,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: Icon(
              playing ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
              size: 11,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
    );

    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: isDockedLeft ? Alignment.centerLeft : Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: isDockedLeft
            ? [
                disc,
                if (panel != null) ...[
                  const SizedBox(
                    width: _GlobalAudioMiniPlayerState._expandedGap,
                  ),
                  panel,
                ],
              ]
            : [
                if (panel != null) ...[
                  panel,
                  const SizedBox(
                    width: _GlobalAudioMiniPlayerState._expandedGap,
                  ),
                ],
                disc,
              ],
      ),
    );
  }
}

class _MiniControlButton extends StatelessWidget {
  const _MiniControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.emphasized = false,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 28,
          height: 28,
          margin: const EdgeInsets.only(left: 3),
          decoration: BoxDecoration(
            color: emphasized
                ? const Color(0xFFDC2626)
                : Colors.white.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 16,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
