import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:provider/provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../services/global_audio_player_service.dart';
import '../services/music_service.dart';
import '../services/youtube_service.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    required this.playlistId,
    this.musicService,
    this.youtubeService,
    super.key,
  });

  final int playlistId;
  final MusicService? musicService;
  final YouTubeService? youtubeService;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late final MusicService _musicService = widget.musicService ?? MusicService();
  late final YouTubeService _youtubeService =
      widget.youtubeService ?? YouTubeService();

  Playlist? _playlist;
  List<Track> _cachedPlayableTracks = const <Track>[];
  List<GlobalAudioQueueItem> _cachedQueue = const <GlobalAudioQueueItem>[];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPlaylist();
  }

  void _rebuildCachedQueue(Playlist? playlist) {
    if (playlist == null) {
      _cachedPlayableTracks = const <Track>[];
      _cachedQueue = const <GlobalAudioQueueItem>[];
      return;
    }
    final playable = playlist.tracks
        .where((track) => track.isPlayable)
        .toList(growable: false);
    final fallbackArtwork = playlist.resolvedCoverUrl;
    _cachedPlayableTracks = playable;
    _cachedQueue = playable
        .map(
          (track) => GlobalAudioQueueItem(
            id: 'playlist:${playlist.id}:track:${track.id}',
            src: track.isYouTube ? '' : track.playableUrl,
            title: track.title.isEmpty ? 'Audio track' : track.title,
            artist: track.artist,
            artworkUrl: track.resolvedArtworkUrl.isEmpty
                ? fallbackArtwork
                : track.resolvedArtworkUrl,
            playlistId: playlist.id,
            trackId: track.id,
            source: track.isYouTube ? 'youtube' : 'playlist',
            youtubeVideoId: track.youtubeVideoId,
          ),
        )
        .toList(growable: false);
  }

  Future<void> _loadPlaylist({bool showLoader = true}) async {
    if (showLoader) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    final playlist = await _musicService.getPlaylist(widget.playlistId);
    if (!mounted) {
      return;
    }

    if (playlist == null && !showLoader && _playlist != null) {
      return;
    }

    _rebuildCachedQueue(playlist);
    setState(() {
      _playlist = playlist;
      _isLoading = false;
      if (playlist == null) {
        _errorMessage = 'Playlist unavailable.';
      }
    });
  }

  Future<void> _playPlaylist(
    BuildContext context,
    Playlist playlist, {
    int? startTrackId,
  }) async {
    final queue = _cachedQueue;
    if (queue.isEmpty) {
      _showMessage('This playlist has no playable songs yet. Tap + to add one.');
      return;
    }

    final player = context.read<GlobalAudioPlayerService>();
    final startIndex = startTrackId == null
        ? 0
        : queue.indexWhere((item) => item.trackId == startTrackId);
    final boundedIndex = startIndex < 0 ? 0 : startIndex;

    if (player.queueMatches(queue)) {
      await player.playTrack(boundedIndex);
      return;
    }

    await player.setPlaylist(queue, startIndex: boundedIndex);
  }

  Future<void> _removeTrack(Track track) async {
    final playlist = _playlist;
    if (playlist == null || !playlist.ownedByMe) return;

    final ok = await _musicService.removeTrack(
      playlistId: playlist.id,
      trackId: track.id,
    );
    if (!mounted) return;
    if (!ok) {
      _showMessage('Could not remove track.');
      return;
    }

    final updatedTracks =
        playlist.tracks.where((t) => t.id != track.id).toList(growable: false);
    final updated = playlist.copyWith(tracks: updatedTracks);
    _rebuildCachedQueue(updated);
    setState(() => _playlist = updated);
    _showMessage('Removed "${track.title}".');
  }

  void _appendTrackLocally(Track track) {
    final playlist = _playlist;
    if (playlist == null) return;
    if (playlist.tracks.any((t) => t.id == track.id)) return;
    final nextCover = playlist.coverUrl.isEmpty && track.artworkUrl.isNotEmpty
        ? track.artworkUrl
        : playlist.coverUrl;
    final updated = playlist.copyWith(
      coverUrl: nextCover,
      tracks: [...playlist.tracks, track],
    );
    _rebuildCachedQueue(updated);
    setState(() => _playlist = updated);
  }

  Future<void> _openAddTrackSheet() async {
    final playlist = _playlist;
    if (playlist == null || !playlist.ownedByMe) return;

    var addedAny = false;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      isScrollControlled: true,
      builder: (_) => _AddTrackBottomSheet(
        playlistId: playlist.id,
        musicService: _musicService,
        youtubeService: _youtubeService,
        onTrackAdded: (track) {
          addedAny = true;
          if (mounted) {
            _appendTrackLocally(track);
          }
        },
      ),
    );

    if (addedAny && mounted) {
      unawaited(_loadPlaylist(showLoader: false));
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _openQueueSheet(
    BuildContext context,
    Playlist playlist,
    GlobalAudioPlayerService player,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.58),
      isScrollControlled: true,
      builder: (sheetContext) => _PlaylistQueueSheet(
        playlist: playlist,
        currentTrackId: player.queueMatches(_cachedQueue)
            ? player.currentTrack?.trackId
            : null,
        isPlayingCurrentQueue:
            player.queueMatches(_cachedQueue) && player.playing,
        canManage: playlist.ownedByMe,
        onAddSongTap: playlist.ownedByMe
            ? () {
                Navigator.of(sheetContext).pop();
                unawaited(_openAddTrackSheet());
              }
            : null,
        onDeleteTrack: playlist.ownedByMe
            ? (track) async {
                Navigator.of(sheetContext).pop();
                await _removeTrack(track);
              }
            : null,
        onTrackTap: (track) async {
          Navigator.of(sheetContext).pop();
          if (!track.isPlayable) {
            _showMessage('This track has no playable audio source yet.');
            return;
          }
          await _playPlaylist(context, playlist, startTrackId: track.id);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0F172A),
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    if (_playlist == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: _PlaylistErrorState(
          message: _errorMessage ?? 'Playlist unavailable.',
          onRetry: _loadPlaylist,
        ),
      );
    }

    return Consumer<GlobalAudioPlayerService>(
      builder: (context, player, child) {
        final playlist = _playlist!;
        final playableTracks = _cachedPlayableTracks;
        final queue = _cachedQueue;
        final isCurrentQueue = player.queueMatches(queue);
        final activeQueueTrack = isCurrentQueue ? player.currentTrack : null;
        final fallbackTrack = playableTracks.isNotEmpty
            ? playableTracks.first
            : (playlist.tracks.isNotEmpty ? playlist.tracks.first : null);
        final displayTitle = _displayTitle(
          playlist: playlist,
          activeQueueTrack: activeQueueTrack,
          fallbackTrack: fallbackTrack,
        );
        final displaySubtitle = _displaySubtitle(
          playlist: playlist,
          activeQueueTrack: activeQueueTrack,
          fallbackTrack: fallbackTrack,
        );
        final displayArtwork = _displayArtwork(
          playlist: playlist,
          activeQueueTrack: activeQueueTrack,
          fallbackTrack: fallbackTrack,
        );
        final duration = isCurrentQueue ? player.duration : Duration.zero;
        final isPlaying = isCurrentQueue && player.playing;
        final isBuffering = isCurrentQueue && player.isBuffering;
        final activeError = isCurrentQueue ? player.lastError : null;
        final hasPlayableTracks = queue.isNotEmpty;
        final canStep = isCurrentQueue && hasPlayableTracks;
        final queueCount = playlist.tracks.length;

        return Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          body: Stack(
            children: [
              RepaintBoundary(
                child: _PlaylistBackdrop(imageUrl: displayArtwork),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 42,
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                _GlassActionButton(
                                  icon: Icons.arrow_back_rounded,
                                  label: 'Back',
                                  expanded: true,
                                  onTap: () => Navigator.of(context).maybePop(),
                                ),
                                const Spacer(),
                                if (playlist.ownedByMe) ...[
                                  _GlassActionButton(
                                    key: const Key('playlist_add_song_btn'),
                                    icon: Icons.add_rounded,
                                    label: 'Add Song',
                                    expanded: true,
                                    onTap: _openAddTrackSheet,
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                _GlassIconButton(
                                  icon: Icons.refresh_rounded,
                                  onTap: _loadPlaylist,
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 430),
                                child: _PlaylistPlayerShell(
                                  playlistTitle: playlist.title,
                                  artworkUrl: displayArtwork,
                                  title: displayTitle,
                                  subtitle: displaySubtitle,
                                  ownerUsername: playlist.ownerUsername,
                                  trackCount: playlist.trackCount,
                                  positionListenable: player.positionNotifier,
                                  isCurrentQueue: isCurrentQueue,
                                  duration: duration,
                                  hasPlayableTracks: hasPlayableTracks,
                                  isPlaying: isPlaying,
                                  isBuffering: isBuffering,
                                  shuffleEnabled: player.shuffleEnabled,
                                  loopMode: player.loopMode,
                                  canGoPrevious: canStep && player.hasPrevious,
                                  canGoNext: canStep && player.hasNext,
                                  queueCount: queueCount,
                                  errorMessage: activeError,
                                  onSeek: (value) {
                                    if (!isCurrentQueue ||
                                        player.duration.inMilliseconds <= 0) {
                                      return;
                                    }
                                    final nextMs =
                                        (player.duration.inMilliseconds * value)
                                            .round();
                                    unawaited(
                                      player.seek(
                                        Duration(milliseconds: nextMs),
                                      ),
                                    );
                                  },
                                  onPlayPause: !hasPlayableTracks
                                      ? null
                                      : () async {
                                          if (isCurrentQueue) {
                                            await player.togglePlaying();
                                            return;
                                          }
                                          await _playPlaylist(
                                            context,
                                            playlist,
                                          );
                                        },
                                  onPrevious: canStep && player.hasPrevious
                                      ? () => unawaited(player.playRelative(-1))
                                      : null,
                                  onNext: canStep && player.hasNext
                                      ? () => unawaited(player.playRelative(1))
                                      : null,
                                  onToggleShuffle: hasPlayableTracks
                                      ? () => unawaited(player.toggleShuffle())
                                      : null,
                                  onCycleLoop: hasPlayableTracks
                                      ? () => unawaited(player.cycleLoopMode())
                                      : null,
                                  onQueueTap: () => _openQueueSheet(
                                    context,
                                    playlist,
                                    player,
                                  ),
                                ),
                              ),
                            ),
                            if (!hasPlayableTracks) ...[
                              const SizedBox(height: 18),
                              Text(
                                playlist.ownedByMe
                                    ? 'Add YouTube or library songs to start listening.'
                                    : 'No playable songs in this playlist yet.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xCCFFFFFF),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (playlist.ownedByMe) ...[
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _openAddTrackSheet,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF111827),
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text('Add Songs'),
                                ),
                              ],
                            ],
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

  String _displayTitle({
    required Playlist playlist,
    required GlobalAudioQueueItem? activeQueueTrack,
    required Track? fallbackTrack,
  }) {
    final activeTitle = activeQueueTrack?.title.trim() ?? '';
    if (activeTitle.isNotEmpty) {
      return activeTitle;
    }
    final fallbackTitle = fallbackTrack?.title.trim() ?? '';
    if (fallbackTitle.isNotEmpty) {
      return fallbackTitle;
    }
    final playlistTitle = playlist.title.trim();
    return playlistTitle.isEmpty ? 'No track' : playlistTitle;
  }

  String _displaySubtitle({
    required Playlist playlist,
    required GlobalAudioQueueItem? activeQueueTrack,
    required Track? fallbackTrack,
  }) {
    final activeArtist = activeQueueTrack?.artist.trim() ?? '';
    if (activeArtist.isNotEmpty) {
      return activeArtist;
    }
    final fallbackArtist = fallbackTrack?.artist.trim() ?? '';
    if (fallbackArtist.isNotEmpty) {
      return fallbackArtist;
    }
    final playlistDescription = playlist.description.trim();
    if (playlistDescription.isNotEmpty) {
      return playlistDescription;
    }
    return playlist.title.trim();
  }

  String _displayArtwork({
    required Playlist playlist,
    required GlobalAudioQueueItem? activeQueueTrack,
    required Track? fallbackTrack,
  }) {
    final activeArtwork = activeQueueTrack?.artworkUrl.trim() ?? '';
    if (activeArtwork.isNotEmpty) {
      return activeArtwork;
    }
    final fallbackArtwork = fallbackTrack?.resolvedArtworkUrl.trim() ?? '';
    if (fallbackArtwork.isNotEmpty) {
      return fallbackArtwork;
    }
    return playlist.resolvedCoverUrl;
  }
}

class _PlaylistPlayerShell extends StatelessWidget {
  const _PlaylistPlayerShell({
    required this.playlistTitle,
    required this.artworkUrl,
    required this.title,
    required this.subtitle,
    required this.ownerUsername,
    required this.trackCount,
    required this.positionListenable,
    required this.isCurrentQueue,
    required this.duration,
    required this.hasPlayableTracks,
    required this.isPlaying,
    required this.isBuffering,
    required this.shuffleEnabled,
    required this.loopMode,
    required this.canGoPrevious,
    required this.canGoNext,
    required this.queueCount,
    required this.onSeek,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleShuffle,
    required this.onCycleLoop,
    required this.onQueueTap,
    this.errorMessage,
  });

  final String playlistTitle;
  final String artworkUrl;
  final String title;
  final String subtitle;
  final String ownerUsername;
  final int trackCount;
  final ValueListenable<Duration> positionListenable;
  final bool isCurrentQueue;
  final Duration duration;
  final bool hasPlayableTracks;
  final bool isPlaying;
  final bool isBuffering;
  final bool shuffleEnabled;
  final LoopMode loopMode;
  final bool canGoPrevious;
  final bool canGoNext;
  final int queueCount;
  final String? errorMessage;
  final ValueChanged<double> onSeek;
  final Future<void> Function()? onPlayPause;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onToggleShuffle;
  final VoidCallback? onCycleLoop;
  final VoidCallback onQueueTap;

  @override
  Widget build(BuildContext context) {
    final eyebrow = playlistTitle.trim().isEmpty ? 'Playlist' : playlistTitle;
    final loopActive = loopMode != LoopMode.off;
    final loopIcon = loopMode == LoopMode.one
        ? Icons.repeat_one_rounded
        : Icons.repeat_rounded;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _PlaylistEyebrow(label: eyebrow),
        const SizedBox(height: 16),
        _PlaylistCoverArtwork(imageUrl: artworkUrl),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w800,
            height: 1.15,
          ),
        ),
        if (subtitle.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xCCFFFFFF),
              fontSize: 15,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          _metaText(trackCount: trackCount, ownerUsername: ownerUsername),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0x99FFFFFF),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
        if (errorMessage != null && errorMessage!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0x33EF4444),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x66EF4444)),
            ),
            child: Text(
              errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFFCA5A5),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        _PlaylistProgressSection(
          positionListenable: positionListenable,
          isCurrentQueue: isCurrentQueue,
          duration: duration,
          enabled: hasPlayableTracks && isCurrentQueue && duration > Duration.zero,
          onSeek: onSeek,
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PlayerGhostControlButton(
              key: const Key('playlist_shuffle_btn'),
              icon: Icons.shuffle_rounded,
              enabled: hasPlayableTracks,
              active: shuffleEnabled,
              onTap: onToggleShuffle,
            ),
            const SizedBox(width: 12),
            _PlayerGhostControlButton(
              key: const Key('playlist_prev_btn'),
              icon: Icons.skip_previous_rounded,
              enabled: canGoPrevious,
              onTap: canGoPrevious ? onPrevious : null,
            ),
            const SizedBox(width: 14),
            _PlayerMainControlButton(
              key: const Key('playlist_play_pause_btn'),
              icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              enabled: hasPlayableTracks,
              isBuffering: isBuffering,
              onTap: onPlayPause,
            ),
            const SizedBox(width: 14),
            _PlayerGhostControlButton(
              key: const Key('playlist_next_btn'),
              icon: Icons.skip_next_rounded,
              enabled: canGoNext,
              onTap: canGoNext ? onNext : null,
            ),
            const SizedBox(width: 12),
            _PlayerGhostControlButton(
              key: const Key('playlist_repeat_btn'),
              icon: loopIcon,
              enabled: hasPlayableTracks,
              active: loopActive,
              onTap: onCycleLoop,
            ),
          ],
        ),
        const SizedBox(height: 26),
        _PlaylistSongsButton(
          count: queueCount,
          onTap: onQueueTap,
        ),
      ],
    );
  }

  static String _metaText({
    required int trackCount,
    required String ownerUsername,
  }) {
    final trackLabel = '$trackCount ${trackCount == 1 ? 'track' : 'tracks'}';
    final username = ownerUsername.trim();
    if (username.isEmpty) {
      return trackLabel;
    }
    return '$trackLabel • @$username';
  }
}

class _PlaylistEyebrow extends StatelessWidget {
  const _PlaylistEyebrow({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x2EFFFFFF)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _PlaylistBackdrop extends StatelessWidget {
  const _PlaylistBackdrop({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xFF111827),
          ),
        ),
        if (imageUrl.isNotEmpty)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: Transform.scale(
              scale: 1.08,
              child: CachedNetworkImage(
                imageUrl: imageUrl,
                fit: BoxFit.cover,
                errorWidget: (context, url, error) => const SizedBox.shrink(),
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
                Color(0xC70F172A),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GlassActionButton extends StatelessWidget {
  const _GlassActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.expanded = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Ink(
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? 14 : 12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: const Color(0x26FFFFFF),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0x2EFFFFFF)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 20),
              if (expanded) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.onTap,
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
          width: 44,
          height: 44,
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

class _PlaylistCoverArtwork extends StatelessWidget {
  const _PlaylistCoverArtwork({required this.imageUrl});

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      height: 220,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x59000000),
            blurRadius: 32,
            offset: Offset(0, 16),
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
                    size: 72,
                  ),
                )
              : CachedNetworkImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => const Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      color: Color(0x99FFFFFF),
                      size: 72,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Isolated stateful progress bar driven exclusively by [positionListenable]
/// so position ticks (~5x/sec) never rebuild the rest of [PlaylistScreen].
class _PlaylistProgressSection extends StatefulWidget {
  const _PlaylistProgressSection({
    required this.positionListenable,
    required this.isCurrentQueue,
    required this.duration,
    required this.enabled,
    required this.onSeek,
  });

  final ValueListenable<Duration> positionListenable;
  final bool isCurrentQueue;
  final Duration duration;
  final bool enabled;
  final ValueChanged<double> onSeek;

  @override
  State<_PlaylistProgressSection> createState() =>
      _PlaylistProgressSectionState();
}

class _PlaylistProgressSectionState extends State<_PlaylistProgressSection> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;

    return ValueListenableBuilder<Duration>(
      valueListenable: widget.positionListenable,
      builder: (context, rawPosition, _) {
        final currentTime =
            widget.isCurrentQueue ? rawPosition : Duration.zero;
        final progress = durationMs <= 0
            ? 0.0
            : (currentTime.inMilliseconds / durationMs)
                .clamp(0.0, 1.0)
                .toDouble();
        final sliderValue = (_dragValue ?? progress).clamp(0.0, 1.0);
        final displayTime = _dragValue != null && durationMs > 0
            ? Duration(milliseconds: (durationMs * _dragValue!).round())
            : currentTime;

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

class _PlayerGhostControlButton extends StatelessWidget {
  const _PlayerGhostControlButton({
    required this.icon,
    this.onTap,
    this.enabled = true,
    this.active = false,
    super.key,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool enabled;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Material(
          color: active ? const Color(0xFF4F46E5) : const Color(0x26FFFFFF),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? onTap : null,
            child: Icon(
              icon,
              color: Colors.white,
              size: 22,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerMainControlButton extends StatelessWidget {
  const _PlayerMainControlButton({
    required this.icon,
    required this.enabled,
    this.isBuffering = false,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final bool enabled;
  final bool isBuffering;
  final Future<void> Function()? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: SizedBox(
        width: 68,
        height: 68,
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled && !isBuffering && onTap != null
                ? () => onTap!.call()
                : null,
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
                  : Icon(icon, color: const Color(0xFF4F46E5), size: 34),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistSongsButton extends StatelessWidget {
  const _PlaylistSongsButton({
    required this.count,
    required this.onTap,
  });

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Color(0x36FFFFFF)),
          backgroundColor: const Color(0x1FFFFFFF),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        icon: const Icon(Icons.queue_music_rounded, size: 20),
        label: Text(
          'Playlist Songs ($count)',
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _PlaylistQueueSheet extends StatelessWidget {
  const _PlaylistQueueSheet({
    required this.playlist,
    required this.currentTrackId,
    required this.isPlayingCurrentQueue,
    required this.canManage,
    required this.onTrackTap,
    this.onAddSongTap,
    this.onDeleteTrack,
  });

  final Playlist playlist;
  final int? currentTrackId;
  final bool isPlayingCurrentQueue;
  final bool canManage;
  final ValueChanged<Track> onTrackTap;
  final VoidCallback? onAddSongTap;
  final Future<void> Function(Track track)? onDeleteTrack;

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
          maxHeight: MediaQuery.sizeOf(context).height * 0.76,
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
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Playlist Songs (${playlist.tracks.length})',
                        style: const TextStyle(
                          color: Color(0xFF111827),
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        playlist.title.trim().isEmpty
                            ? 'Current queue'
                            : playlist.title.trim(),
                        style: const TextStyle(
                          color: Color(0xFF6B7280),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (canManage && onAddSongTap != null)
                  TextButton.icon(
                    onPressed: onAddSongTap,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add'),
                  ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (playlist.tracks.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'No tracks in this playlist yet.',
                        style: TextStyle(
                          color: Color(0xFF6B7280),
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (canManage && onAddSongTap != null) ...[
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: onAddSongTap,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add Song'),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.builder(
                  itemCount: playlist.tracks.length,
                  itemBuilder: (context, index) {
                    final track = playlist.tracks[index];
                    final isActive = currentTrackId == track.id;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _QueueTrackTile(
                        index: index,
                        track: track,
                        isActive: isActive,
                        isPlaying: isActive && isPlayingCurrentQueue,
                        onTap: () => onTrackTap(track),
                        onDelete: onDeleteTrack == null
                            ? null
                            : () => onDeleteTrack!(track),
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

class _QueueTrackTile extends StatelessWidget {
  const _QueueTrackTile({
    required this.index,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.onTap,
    this.onDelete,
  });

  final int index;
  final Track track;
  final bool isActive;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final playable = track.isPlayable;
    final title =
        track.title.trim().isEmpty ? 'Audio track' : track.title.trim();
    final artist = track.artist.trim().isEmpty
        ? (playable ? 'Unknown artist' : 'Unavailable track')
        : track.artist.trim();
    final artworkUrl = track.resolvedArtworkUrl.trim();

    return Material(
      color: isActive ? const Color(0xFFEEF2FF) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color:
                  isActive ? const Color(0xFF4F46E5) : const Color(0xFFE5E7EB),
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 46,
                  height: 46,
                  color: const Color(0xFFF3F4F6),
                  child: artworkUrl.isEmpty
                      ? Center(
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              color: Color(0xFF6B7280),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: artworkUrl,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) => Center(
                            child: Text(
                              '${index + 1}',
                              style: const TextStyle(
                                color: Color(0xFF6B7280),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF111827),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (track.isYouTube) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'YT',
                              style: TextStyle(
                                color: Color(0xFFDC2626),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                        Expanded(
                          child: Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF6B7280),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onDelete != null)
                IconButton(
                  tooltip: 'Remove track',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFF9CA3AF),
                    size: 20,
                  ),
                  onPressed: onDelete,
                ),
              Icon(
                !playable
                    ? Icons.lock_outline_rounded
                    : (isActive && isPlaying
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_fill_rounded),
                color: !playable
                    ? const Color(0xFF9CA3AF)
                    : const Color(0xFF111827),
                size: 28,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddTrackBottomSheet extends StatefulWidget {
  const _AddTrackBottomSheet({
    required this.playlistId,
    required this.musicService,
    required this.youtubeService,
    this.onTrackAdded,
  });

  final int playlistId;
  final MusicService musicService;
  final YouTubeService youtubeService;
  final ValueChanged<Track>? onTrackAdded;

  @override
  State<_AddTrackBottomSheet> createState() => _AddTrackBottomSheetState();
}

class _AddTrackBottomSheetState extends State<_AddTrackBottomSheet> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  int _activeTab = 0; // 0 = YouTube, 1 = Library
  bool _isSearching = false;
  String? _error;

  List<YouTubeVideoItem> _ytResults = const <YouTubeVideoItem>[];
  List<MusicLibraryResult> _libResults = const <MusicLibraryResult>[];
  final Set<String> _addingIds = <String>{};
  final Set<String> _addedIds = <String>{};

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      setState(() {
        _ytResults = const <YouTubeVideoItem>[];
        _libResults = const <MusicLibraryResult>[];
        _isSearching = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _runSearch(q));
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _isSearching = true;
      _error = null;
    });

    try {
      if (_activeTab == 0) {
        final results = await widget.youtubeService.searchVideos(query);
        if (!mounted || _searchController.text.trim() != query) return;
        setState(() {
          _ytResults = results;
          _isSearching = false;
        });
      } else {
        final results = await widget.musicService.searchMusicLibrary(query);
        if (!mounted || _searchController.text.trim() != query) return;
        setState(() {
          _libResults = results;
          _isSearching = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _error = 'Search failed. Please try again.';
      });
    }
  }

  Future<void> _addYouTubeVideo(YouTubeVideoItem item) async {
    final key = 'yt:${item.id}';
    if (_addingIds.contains(key) || _addedIds.contains(key)) return;

    setState(() => _addingIds.add(key));
    final track = await widget.musicService.addYouTubeTrack(
      playlistId: widget.playlistId,
      videoId: item.id,
      title: item.title,
      artist: item.author,
      artworkUrl: item.thumbnail,
    );
    if (!mounted) return;

    setState(() {
      _addingIds.remove(key);
      if (track != null) {
        _addedIds.add(key);
        widget.onTrackAdded?.call(track);
      } else {
        _error = 'Could not add "${item.title}".';
      }
    });
  }

  Future<void> _addLibraryTrack(MusicLibraryResult item) async {
    final key = 'lib:${item.id}';
    if (_addingIds.contains(key) || _addedIds.contains(key)) return;

    setState(() => _addingIds.add(key));
    final track = await widget.musicService.addTrackFromLibrary(
      playlistId: widget.playlistId,
      musicId: item.id,
    );
    if (!mounted) return;

    setState(() {
      _addingIds.remove(key);
      if (track != null) {
        _addedIds.add(key);
        widget.onTrackAdded?.call(track);
      } else {
        _error = 'Could not add "${item.title}".';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + bottomPadding),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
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
                  const Expanded(
                    child: Text(
                      'Add Songs',
                      style: TextStyle(
                        color: Color(0xFF111827),
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('YouTube')),
                      selected: _activeTab == 0,
                      onSelected: (_) {
                        if (_activeTab == 0) return;
                        setState(() => _activeTab = 0);
                        final q = _searchController.text.trim();
                        if (q.length >= 2) unawaited(_runSearch(q));
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('KatsKlub Library')),
                      selected: _activeTab == 1,
                      onSelected: (_) {
                        if (_activeTab == 1) return;
                        setState(() => _activeTab = 1);
                        final q = _searchController.text.trim();
                        if (q.length >= 2) unawaited(_runSearch(q));
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: _onQueryChanged,
                onSubmitted: (v) {
                  if (v.trim().length >= 2) unawaited(_runSearch(v.trim()));
                },
                decoration: InputDecoration(
                  hintText: _activeTab == 0
                      ? 'Search YouTube songs or artists...'
                      : 'Search KatsKlub library...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            _onQueryChanged('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: const Color(0xFFF3F4F6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFB91C1C),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: _buildResults(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResults() {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searchController.text.trim().length < 2) {
      return Center(
        child: Text(
          _activeTab == 0
              ? 'Type a song or artist to search YouTube.'
              : 'Type a song or artist to search the library.',
          style: const TextStyle(
            color: Color(0xFF6B7280),
            fontSize: 13.5,
          ),
        ),
      );
    }

    if (_activeTab == 0) {
      if (_ytResults.isEmpty) {
        return const Center(
          child: Text(
            'No YouTube results found.',
            style: TextStyle(color: Color(0xFF6B7280), fontSize: 13.5),
          ),
        );
      }
      return ListView.separated(
        itemCount: _ytResults.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = _ytResults[index];
          final key = 'yt:${item.id}';
          final isAdding = _addingIds.contains(key);
          final isAdded = _addedIds.contains(key);
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 48,
                height: 48,
                child: item.thumbnail.isEmpty
                    ? const ColoredBox(
                        color: Color(0xFFF3F4F6),
                        child: Icon(Icons.music_note_rounded),
                      )
                    : CachedNetworkImage(
                        imageUrl: item.thumbnail,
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
              item.duration.isNotEmpty
                  ? '${item.author} • ${item.duration}'
                  : item.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
            trailing: isAdding
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    icon: Icon(
                      isAdded
                          ? Icons.check_circle_rounded
                          : Icons.add_circle_outline_rounded,
                      color: isAdded
                          ? const Color(0xFF16A34A)
                          : const Color(0xFF4F46E5),
                    ),
                    onPressed: isAdded ? null : () => _addYouTubeVideo(item),
                  ),
          );
        },
      );
    }

    if (_libResults.isEmpty) {
      return const Center(
        child: Text(
          'No library songs found.',
          style: TextStyle(color: Color(0xFF6B7280), fontSize: 13.5),
        ),
      );
    }

    return ListView.separated(
      itemCount: _libResults.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = _libResults[index];
        final key = 'lib:${item.id}';
        final isAdding = _addingIds.contains(key);
        final isAdded = _addedIds.contains(key);
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 48,
              height: 48,
              child: item.resolvedArtworkUrl.isEmpty
                  ? const ColoredBox(
                      color: Color(0xFFF3F4F6),
                      child: Icon(Icons.music_note_rounded),
                    )
                  : CachedNetworkImage(
                      imageUrl: item.resolvedArtworkUrl,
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
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            item.artist.isEmpty ? 'KatsKlub Library' : item.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
          trailing: isAdding
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton(
                  icon: Icon(
                    isAdded
                        ? Icons.check_circle_rounded
                        : Icons.add_circle_outline_rounded,
                    color: isAdded
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF4F46E5),
                  ),
                  onPressed: isAdded ? null : () => _addLibraryTrack(item),
                ),
        );
      },
    );
  }
}

class _PlaylistErrorState extends StatelessWidget {
  const _PlaylistErrorState({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.music_off_rounded,
              size: 44,
              color: Color(0x99FFFFFF),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF111827),
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
