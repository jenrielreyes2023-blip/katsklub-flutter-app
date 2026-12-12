import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../services/global_audio_player_service.dart';
import '../services/music_service.dart';
import '../services/youtube_service.dart';
import '../widgets/playlist_add_track_sheet.dart';
import 'now_playing_screen.dart';

/// Album / Playlist detail screen.
///
/// Shows the album cover (with cover upload for owners), metadata, Play All /
/// Shuffle actions, and the full track list. Tapping a track plays it and
/// reveals the bottom Now Playing bar; tapping the Now Playing bar (or an
/// already-active track) opens the full-screen [NowPlayingScreen].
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
  List<GlobalAudioQueueItem> _cachedQueue = const <GlobalAudioQueueItem>[];
  bool _isLoading = true;
  bool _isUploadingCover = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPlaylist();
  }

  void _rebuildCachedQueue(Playlist? playlist) {
    if (playlist == null) {
      _cachedQueue = const <GlobalAudioQueueItem>[];
      return;
    }
    final playable = playlist.tracks
        .where((track) => track.isPlayable)
        .toList(growable: false);
    final fallbackArtwork = playlist.resolvedCoverUrl;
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
    bool shuffle = false,
  }) async {
    final queue = _cachedQueue;
    if (queue.isEmpty) {
      _showMessage('This playlist has no playable songs yet. Tap + to add one.');
      return;
    }

    final player = context.read<GlobalAudioPlayerService>();
    if (shuffle && !player.shuffleEnabled) {
      await player.toggleShuffle();
    }

    final startIndex = startTrackId == null
        ? 0
        : queue.indexWhere((item) => item.trackId == startTrackId);
    final boundedIndex = startIndex < 0 ? 0 : startIndex;

    if (player.queueMatches(queue)) {
      if (startTrackId != null && player.currentTrack?.trackId == startTrackId) {
        _openNowPlaying(playlist.title);
        return;
      }
      await player.playTrack(boundedIndex);
      return;
    }

    await player.setPlaylist(queue, startIndex: boundedIndex);
  }

  void _openNowPlaying(String? title) {
    Navigator.of(context).push(NowPlayingScreen.route(playlistTitle: title));
  }

  Future<void> _pickAndUploadCover() async {
    final playlist = _playlist;
    if (playlist == null || !playlist.ownedByMe || _isUploadingCover) return;

    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;

    setState(() => _isUploadingCover = true);
    final coverUrl = await _musicService.updatePlaylistCover(
      playlistId: playlist.id,
      imageFile: File(picked.path),
    );
    if (!mounted) return;

    setState(() => _isUploadingCover = false);
    if (coverUrl == null || coverUrl.isEmpty) {
      _showMessage('Failed to update album cover.');
      return;
    }

    final updated = playlist.copyWith(coverUrl: coverUrl);
    _rebuildCachedQueue(updated);
    setState(() => _playlist = updated);
    _showMessage('Album cover updated!');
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
    await PlaylistAddTrackSheet.show(
      context: context,
      playlistId: playlist.id,
      musicService: _musicService,
      youtubeService: _youtubeService,
      onTrackAdded: (track) {
        addedAny = true;
        if (mounted) {
          _appendTrackLocally(track);
        }
      },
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

  String _albumCoverUrl(Playlist playlist) {
    if (playlist.resolvedCoverUrl.isNotEmpty) {
      return playlist.resolvedCoverUrl;
    }
    for (final track in playlist.tracks) {
      if (track.resolvedArtworkUrl.isNotEmpty) {
        return track.resolvedArtworkUrl;
      }
    }
    return '';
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

    final playlist = _playlist!;
    final coverUrl = _albumCoverUrl(playlist);

    return Consumer<GlobalAudioPlayerService>(
      builder: (context, player, _) {
        final queue = _cachedQueue;
        final isCurrentQueue = player.queueMatches(queue);
        final isPlayingThis = isCurrentQueue && player.playing;
        final isBufferingThis = isCurrentQueue && player.isBuffering;
        final hasPlayableTracks = queue.isNotEmpty;
        final showNowPlayingBar = player.hasTrack && !player.isVoiceRoomMode;

        return Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          body: Stack(
            children: [
              RepaintBoundary(
                child: _AlbumBackdrop(imageUrl: coverUrl),
              ),
              SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    // Top Bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Row(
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
                            const SizedBox(width: 8),
                          ],
                          _GlassIconButton(
                            icon: Icons.refresh_rounded,
                            onTap: _loadPlaylist,
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Album Header + Track List
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 14, 20, 20),
                              child: Column(
                                children: [
                                  _AlbumCoverHeader(
                                    imageUrl: coverUrl,
                                    canEdit: playlist.ownedByMe,
                                    isUploading: _isUploadingCover,
                                    onEditCover: _pickAndUploadCover,
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    playlist.title.isEmpty
                                        ? 'Untitled Playlist'
                                        : playlist.title,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      height: 1.15,
                                    ),
                                  ),
                                  if (playlist.description.trim().isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      playlist.description.trim(),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xB3FFFFFF),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Text(
                                    _metaText(
                                      trackCount: playlist.tracks.length,
                                      ownerUsername: playlist.ownerUsername,
                                    ),
                                    style: const TextStyle(
                                      color: Color(0x99FFFFFF),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: FilledButton.icon(
                                          key: const Key('album_play_all_btn'),
                                          onPressed: !hasPlayableTracks
                                              ? null
                                              : () async {
                                                  if (isCurrentQueue) {
                                                    await player
                                                        .togglePlaying();
                                                    return;
                                                  }
                                                  await _playPlaylist(
                                                    context,
                                                    playlist,
                                                  );
                                                },
                                          style: FilledButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor:
                                                const Color(0xFF111827),
                                            disabledBackgroundColor:
                                                const Color(0x33FFFFFF),
                                            disabledForegroundColor:
                                                const Color(0x88FFFFFF),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 13,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          icon: isBufferingThis
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2.2,
                                                    color: Color(0xFF111827),
                                                  ),
                                                )
                                              : Icon(
                                                  isPlayingThis
                                                      ? Icons.pause_rounded
                                                      : Icons
                                                          .play_arrow_rounded,
                                                  size: 22,
                                                ),
                                          label: Text(
                                            isPlayingThis
                                                ? 'Pause'
                                                : 'Play All',
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          key: const Key('album_shuffle_btn'),
                                          onPressed: !hasPlayableTracks
                                              ? null
                                              : () => _playPlaylist(
                                                    context,
                                                    playlist,
                                                    shuffle: true,
                                                  ),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.white,
                                            side: const BorderSide(
                                              color: Color(0x40FFFFFF),
                                            ),
                                            backgroundColor:
                                                const Color(0x1FFFFFFF),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 13,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.shuffle_rounded,
                                            size: 20,
                                          ),
                                          label: const Text(
                                            'Shuffle',
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Section Header
                          SliverToBoxAdapter(
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(20, 4, 20, 10),
                              child: Row(
                                children: [
                                  Text(
                                    'Songs (${playlist.tracks.length})',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          if (playlist.tracks.isEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 32,
                                ),
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.queue_music_rounded,
                                      color: Color(0x66FFFFFF),
                                      size: 46,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      playlist.ownedByMe
                                          ? 'No songs yet. Tap Add Song to start building your album.'
                                          : 'No songs in this playlist yet.',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Color(0xB3FFFFFF),
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    if (playlist.ownedByMe) ...[
                                      const SizedBox(height: 14),
                                      FilledButton.icon(
                                        onPressed: _openAddTrackSheet,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor:
                                              const Color(0xFF111827),
                                        ),
                                        icon: const Icon(
                                          Icons.add_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Add Songs'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                0,
                                16,
                                showNowPlayingBar ? 18 : 28,
                              ),
                              sliver: SliverList.separated(
                                itemCount: playlist.tracks.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final track = playlist.tracks[index];
                                  final isActive = isCurrentQueue &&
                                      player.currentTrack?.trackId == track.id;
                                  return _AlbumTrackTile(
                                    index: index,
                                    track: track,
                                    isActive: isActive,
                                    isPlaying: isActive && player.playing,
                                    isBuffering: isActive && player.isBuffering,
                                    onTap: () {
                                      if (!track.isPlayable) {
                                        _showMessage(
                                          'This track has no playable audio source yet.',
                                        );
                                        return;
                                      }
                                      unawaited(
                                        _playPlaylist(
                                          context,
                                          playlist,
                                          startTrackId: track.id,
                                        ),
                                      );
                                    },
                                    onDelete: playlist.ownedByMe
                                        ? () => _removeTrack(track)
                                        : null,
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Sticky Bottom Now Playing Bar -> opens Full-Screen Player
                    if (showNowPlayingBar)
                      _AlbumNowPlayingBar(
                        track: player.currentTrack!,
                        isPlaying: player.playing,
                        isBuffering: player.isBuffering,
                        duration: player.duration,
                        positionListenable: player.positionNotifier,
                        onTap: () => _openNowPlaying(playlist.title),
                        onTogglePlay: () => unawaited(player.togglePlaying()),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _metaText({
    required int trackCount,
    required String ownerUsername,
  }) {
    final trackLabel = '$trackCount ${trackCount == 1 ? 'song' : 'songs'}';
    final username = ownerUsername.trim();
    if (username.isEmpty) {
      return trackLabel;
    }
    return '@$username • $trackLabel';
  }
}

class _AlbumBackdrop extends StatelessWidget {
  const _AlbumBackdrop({required this.imageUrl});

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
                Color(0x800F172A),
                Color(0xEB0F172A),
                Color(0xFF0F172A),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AlbumCoverHeader extends StatelessWidget {
  const _AlbumCoverHeader({
    required this.imageUrl,
    required this.canEdit,
    required this.isUploading,
    required this.onEditCover,
  });

  final String imageUrl;
  final bool canEdit;
  final bool isUploading;
  final VoidCallback onEditCover;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: canEdit ? onEditCover : null,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 188,
            height: 188,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 30,
                  offset: Offset(0, 14),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: DecoratedBox(
                decoration: const BoxDecoration(color: Color(0x26FFFFFF)),
                child: imageUrl.isEmpty
                    ? const Center(
                        child: Icon(
                          Icons.album_rounded,
                          color: Color(0x99FFFFFF),
                          size: 68,
                        ),
                      )
                    : CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const Center(
                          child: Icon(
                            Icons.album_rounded,
                            color: Color(0x99FFFFFF),
                            size: 68,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          if (isUploading)
            Container(
              width: 188,
              height: 188,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            )
          else if (canEdit)
            Positioned(
              right: 8,
              bottom: 8,
              child: Container(
                key: const Key('album_change_cover_btn'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.camera_alt_rounded,
                      color: Colors.white,
                      size: 13,
                    ),
                    SizedBox(width: 4),
                    Text(
                      'Cover',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AlbumTrackTile extends StatelessWidget {
  const _AlbumTrackTile({
    required this.index,
    required this.track,
    required this.isActive,
    required this.isPlaying,
    required this.isBuffering,
    required this.onTap,
    this.onDelete,
  });

  final int index;
  final Track track;
  final bool isActive;
  final bool isPlaying;
  final bool isBuffering;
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
      color: isActive ? const Color(0x334F46E5) : const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isActive
                  ? const Color(0x99818CF8)
                  : const Color(0x1FFFFFFF),
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 48,
                  height: 48,
                  color: const Color(0x26FFFFFF),
                  child: artworkUrl.isEmpty
                      ? Center(
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: artworkUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Center(
                            child: Text(
                              '${index + 1}',
                              style: const TextStyle(
                                color: Colors.white70,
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
                      style: TextStyle(
                        color: isActive
                            ? const Color(0xFFC7D2FE)
                            : Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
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
                              color: const Color(0x33EF4444),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'YT',
                              style: TextStyle(
                                color: Color(0xFFFCA5A5),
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
                              color: Color(0xB3FFFFFF),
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
                    color: Color(0x99FFFFFF),
                    size: 20,
                  ),
                  onPressed: onDelete,
                ),
              if (isBuffering)
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: Colors.white,
                  ),
                )
              else
                Icon(
                  !playable
                      ? Icons.lock_outline_rounded
                      : (isActive && isPlaying
                          ? Icons.graphic_eq_rounded
                          : Icons.play_circle_fill_rounded),
                  color: !playable
                      ? const Color(0x66FFFFFF)
                      : (isActive ? const Color(0xFFA5B4FC) : Colors.white),
                  size: 26,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sticky bottom bar showing the active song; tapping it opens the full-screen
/// [NowPlayingScreen].
class _AlbumNowPlayingBar extends StatelessWidget {
  const _AlbumNowPlayingBar({
    required this.track,
    required this.isPlaying,
    required this.isBuffering,
    required this.duration,
    required this.positionListenable,
    required this.onTap,
    required this.onTogglePlay,
  });

  final GlobalAudioQueueItem track;
  final bool isPlaying;
  final bool isBuffering;
  final Duration duration;
  final ValueListenable<Duration> positionListenable;
  final VoidCallback onTap;
  final VoidCallback onTogglePlay;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return Material(
      color: const Color(0xFF1E293B),
      child: InkWell(
        key: const Key('album_now_playing_bar'),
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<Duration>(
              valueListenable: positionListenable,
              builder: (_, position, __) {
                final totalMs = duration.inMilliseconds;
                final ratio = totalMs <= 0
                    ? 0.0
                    : (position.inMilliseconds / totalMs)
                        .clamp(0.0, 1.0)
                        .toDouble();
                return LinearProgressIndicator(
                  value: ratio,
                  minHeight: 2.5,
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF818CF8),
                  ),
                );
              },
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(14, 10, 10, 10 + bottomPadding),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: track.artworkUrl.isEmpty
                          ? const ColoredBox(
                              color: Color(0x26FFFFFF),
                              child: Icon(
                                Icons.music_note_rounded,
                                color: Colors.white,
                              ),
                            )
                          : CachedNetworkImage(
                              imageUrl: track.artworkUrl,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => const ColoredBox(
                                color: Color(0x26FFFFFF),
                                child: Icon(
                                  Icons.music_note_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          track.title.isEmpty ? 'Audio track' : track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (track.artist.trim().isNotEmpty)
                          Text(
                            track.artist.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xB3FFFFFF),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isBuffering)
                    const Padding(
                      padding: EdgeInsets.all(10),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      ),
                    )
                  else
                    IconButton(
                      onPressed: onTogglePlay,
                      icon: Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  const Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: Color(0x99FFFFFF),
                    size: 22,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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
