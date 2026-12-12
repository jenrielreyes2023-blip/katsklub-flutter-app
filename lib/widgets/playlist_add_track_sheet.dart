import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import '../services/music_service.dart';
import '../services/youtube_service.dart';

/// Reusable, theme-aware bottom sheet for searching and adding songs
/// (YouTube or KatsKlub Library) into a playlist.
class PlaylistAddTrackSheet extends StatefulWidget {
  const PlaylistAddTrackSheet({
    required this.playlistId,
    required this.musicService,
    required this.youtubeService,
    this.onTrackAdded,
    super.key,
  });

  final int playlistId;
  final MusicService musicService;
  final YouTubeService youtubeService;
  final ValueChanged<Track>? onTrackAdded;

  static Future<void> show({
    required BuildContext context,
    required int playlistId,
    required MusicService musicService,
    required YouTubeService youtubeService,
    ValueChanged<Track>? onTrackAdded,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      isScrollControlled: true,
      builder: (_) => PlaylistAddTrackSheet(
        playlistId: playlistId,
        musicService: musicService,
        youtubeService: youtubeService,
        onTrackAdded: onTrackAdded,
      ),
    );
  }

  @override
  State<PlaylistAddTrackSheet> createState() => _PlaylistAddTrackSheetState();
}

class _PlaylistAddTrackSheetState extends State<PlaylistAddTrackSheet> {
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF18191A) : Colors.white;
    final handleColor =
        isDark ? const Color(0xFF3A3B3C) : const Color(0xFFD1D5DB);
    final titleColor =
        isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827);
    final subtleColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final inputFill =
        isDark ? const Color(0xFF242526) : const Color(0xFFF3F4F6);
    final borderColor =
        isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB);
    final tileBg = isDark ? const Color(0xFF202124) : Colors.white;
    final placeholderBg =
        isDark ? const Color(0xFF2C2D2E) : const Color(0xFFF3F4F6);

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Material(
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
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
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
                      'Add Songs',
                      style: TextStyle(
                        color: titleColor,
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
                style: TextStyle(color: titleColor),
                onChanged: _onQueryChanged,
                onSubmitted: (v) {
                  if (v.trim().length >= 2) unawaited(_runSearch(v.trim()));
                },
                decoration: InputDecoration(
                  hintText: _activeTab == 0
                      ? 'Search YouTube songs or artists...'
                      : 'Search KatsKlub library...',
                  hintStyle: TextStyle(color: subtleColor),
                  prefixIcon: Icon(Icons.search_rounded, color: subtleColor),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: subtleColor,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            _onQueryChanged('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: inputFill,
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
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFFB91C1C),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: _buildResults(
                  titleColor: titleColor,
                  subtleColor: subtleColor,
                  borderColor: borderColor,
                  tileBg: tileBg,
                  placeholderBg: placeholderBg,
                  isDark: isDark,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildResults({
    required Color titleColor,
    required Color subtleColor,
    required Color borderColor,
    required Color tileBg,
    required Color placeholderBg,
    required bool isDark,
  }) {
    if (_isSearching) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searchController.text.trim().length < 2) {
      return Center(
        child: Text(
          _activeTab == 0
              ? 'Type a song or artist to search YouTube.'
              : 'Type a song or artist to search the library.',
          style: TextStyle(color: subtleColor, fontSize: 13.5),
        ),
      );
    }

    final accentColor =
        isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);

    if (_activeTab == 0) {
      if (_ytResults.isEmpty) {
        return Center(
          child: Text(
            'No YouTube results found.',
            style: TextStyle(color: subtleColor, fontSize: 13.5),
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
            tileColor: tileBg,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 2,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 48,
                height: 48,
                child: item.thumbnail.isEmpty
                    ? ColoredBox(
                        color: placeholderBg,
                        child: Icon(Icons.music_note_rounded, color: subtleColor),
                      )
                    : CachedNetworkImage(
                        imageUrl: item.thumbnail,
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
                color: titleColor,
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
              style: TextStyle(color: subtleColor, fontSize: 12),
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
                      color: isAdded ? const Color(0xFF16A34A) : accentColor,
                    ),
                    onPressed: isAdded ? null : () => _addYouTubeVideo(item),
                  ),
          );
        },
      );
    }

    if (_libResults.isEmpty) {
      return Center(
        child: Text(
          'No library songs found.',
          style: TextStyle(color: subtleColor, fontSize: 13.5),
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
          tileColor: tileBg,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: borderColor),
          ),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 48,
              height: 48,
              child: item.resolvedArtworkUrl.isEmpty
                  ? ColoredBox(
                      color: placeholderBg,
                      child: Icon(Icons.music_note_rounded, color: subtleColor),
                    )
                  : CachedNetworkImage(
                      imageUrl: item.resolvedArtworkUrl,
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
              color: titleColor,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            item.artist.isEmpty ? 'KatsKlub Library' : item.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: subtleColor, fontSize: 12),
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
                    color: isAdded ? const Color(0xFF16A34A) : accentColor,
                  ),
                  onPressed: isAdded ? null : () => _addLibraryTrack(item),
                ),
        );
      },
    );
  }
}
