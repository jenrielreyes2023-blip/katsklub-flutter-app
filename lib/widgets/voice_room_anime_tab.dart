import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../services/anime_service.dart';
import '../services/voice_room_controller.dart';

/// Anime Search & Episode Picker tab for Voice Room Watch Party (Video Mode).
class VoiceRoomAnimeTab extends StatefulWidget {
  const VoiceRoomAnimeTab({
    super.key,
    required this.controller,
    required this.onVideoStarted,
  });

  final VoiceRoomController controller;
  final VoidCallback onVideoStarted;

  @override
  State<VoiceRoomAnimeTab> createState() => _VoiceRoomAnimeTabState();
}

class _VoiceRoomAnimeTabState extends State<VoiceRoomAnimeTab> {
  static const Color _card = Color(0xFF1E2029);
  static const Color _cyan = Color(0xFF1DBBFF);

  // In-memory session cache so reopening the picker keeps the user's
  // anime selection and episode list ready for 1-tap next-episode playback.
  static List<AnimeSearchItem> _memResults = const [];
  static String _memQuery = '';
  static AnimeSearchItem? _memSelectedAnime;
  static List<AnimeEpisodeItem> _memEpisodes = const [];
  static String _memType = 'sub';
  static int? _memLastPlayedEp;
  static String? _memLastPlayedAnimeId;

  final TextEditingController _searchController = TextEditingController();
  final AnimeService _animeService = AnimeService();

  List<AnimeSearchItem> _results = const [];
  bool _loadingList = false;
  String? _listError;

  AnimeSearchItem? _selectedAnime;
  List<AnimeEpisodeItem> _episodes = const [];
  bool _loadingEpisodes = false;
  String? _episodesError;

  String _audioType = 'sub';
  int _selectedRangeIndex = 0;
  int? _resolvingEpNum;
  String? _resolveError;

  @override
  void initState() {
    super.initState();
    _audioType = _memType;
    _results = _memResults;
    if (_memQuery.isNotEmpty) {
      _searchController.text = _memQuery;
    }
    if (_memSelectedAnime != null) {
      _selectedAnime = _memSelectedAnime;
      _episodes = _memEpisodes;
      if (_memLastPlayedAnimeId == _memSelectedAnime!.id &&
          _memLastPlayedEp != null &&
          _episodes.isNotEmpty) {
        final idx = _episodes.indexWhere((e) => e.num == _memLastPlayedEp);
        if (idx >= 0) {
          _selectedRangeIndex = idx ~/ 100;
        }
      }
    }
    if (_results.isEmpty) {
      _loadAnimeList('');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAnimeList(String query) async {
    final q = query.trim();
    setState(() {
      _loadingList = true;
      _listError = null;
      _selectedAnime = null;
      _memSelectedAnime = null;
    });
    try {
      final items = q.isEmpty
          ? await _animeService.getTrending()
          : await _animeService.searchAnime(q);
      if (!mounted) return;
      _memResults = items;
      _memQuery = q;
      setState(() {
        _results = items;
        _loadingList = false;
        if (items.isEmpty) {
          _listError = 'No anime found for "$q".';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingList = false;
        _listError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _selectAnime(AnimeSearchItem anime) async {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedAnime = anime;
      _memSelectedAnime = anime;
      _episodes = const [];
      _memEpisodes = const [];
      _loadingEpisodes = true;
      _episodesError = null;
      _resolveError = null;
      _selectedRangeIndex = 0;
    });
    try {
      final eps = await _animeService.getEpisodes(anime.id);
      if (!mounted || _selectedAnime?.id != anime.id) return;
      _memEpisodes = eps;
      int rangeIdx = 0;
      if (_memLastPlayedAnimeId == anime.id && _memLastPlayedEp != null) {
        final idx = eps.indexWhere((e) => e.num == _memLastPlayedEp);
        if (idx >= 0) rangeIdx = idx ~/ 100;
      }
      setState(() {
        _episodes = eps;
        _selectedRangeIndex = rangeIdx;
        _loadingEpisodes = false;
        if (eps.isEmpty) {
          _episodesError = 'No episodes available for this title.';
        }
      });
    } catch (e) {
      if (!mounted || _selectedAnime?.id != anime.id) return;
      setState(() {
        _loadingEpisodes = false;
        _episodesError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _playEpisode(AnimeEpisodeItem ep) async {
    final anime = _selectedAnime;
    if (anime == null || _resolvingEpNum != null) return;

    HapticFeedback.lightImpact();
    setState(() {
      _resolvingEpNum = ep.num;
      _resolveError = null;
    });

    try {
      final resolved = await _animeService.resolveStream(
        anime.id,
        episode: ep.num,
        type: _audioType,
      );
      if (!mounted) return;

      final playUrl = resolved.m3u8;
      final embedUrl = resolved.embedUrl;
      if (playUrl.isEmpty && embedUrl.isEmpty) {
        setState(() {
          _resolvingEpNum = null;
          _resolveError = 'No playable stream returned for Episode ${ep.num}.';
        });
        return;
      }

      _memLastPlayedAnimeId = anime.id;
      _memLastPlayedEp = ep.num;

      final typeBadge = resolved.type.toUpperCase();
      final title = '${anime.title} • Ep ${ep.num} ($typeBadge)';
      final thumb = resolved.poster.isNotEmpty ? resolved.poster : anime.poster;

      widget.controller.playRoomVideo(
        sourceType: 'anime',
        url: playUrl,
        title: title,
        thumbnailUrl: thumb,
        subtitleUrl: resolved.primarySubtitleUrl,
        embedUrl: embedUrl,
        fallbackUrls: resolved.fallbackUrls,
        isLive: false,
        headers: resolved.headers,
        allowDirect: true,
      );

      setState(() => _resolvingEpNum = null);
      widget.onVideoStarted();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resolvingEpNum = null;
        _resolveError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedAnime != null) {
      return _buildEpisodePicker(_selectedAnime!);
    }
    return _buildSearchView();
  }

  Widget _buildSearchView() {
    const quickAnime = [
      'One Piece',
      'Naruto',
      'Solo Leveling',
      'Jujutsu Kaisen',
      'Demon Slayer',
      'Attack on Titan',
    ];

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 8.h),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  style: TextStyle(color: Colors.white, fontSize: 12.sp),
                  textInputAction: TextInputAction.search,
                  onSubmitted: _loadAnimeList,
                  decoration: InputDecoration(
                    hintText: 'Search anime (e.g. One Piece, Naruto)...',
                    hintStyle: TextStyle(color: Colors.white38, fontSize: 11.5.sp),
                    filled: true,
                    fillColor: _card,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12.w,
                      vertical: 10.h,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: Colors.white54,
                      size: 18.r,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10.r),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 8.w),
              GestureDetector(
                onTap: () => _loadAnimeList(_searchController.text),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
                  decoration: BoxDecoration(
                    color: _cyan,
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                  child: Text(
                    'Search',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 30.h,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 14.w),
            itemCount: quickAnime.length + 1,
            separatorBuilder: (_, __) => SizedBox(width: 6.w),
            itemBuilder: (_, idx) {
              if (idx == 0) {
                final isTrending = _memQuery.isEmpty;
                return GestureDetector(
                  onTap: () {
                    _searchController.clear();
                    _loadAnimeList('');
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 10.w),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isTrending
                          ? _cyan.withValues(alpha: 0.2)
                          : _card,
                      borderRadius: BorderRadius.circular(15.r),
                      border: Border.all(
                        color: isTrending
                            ? _cyan.withValues(alpha: 0.6)
                            : Colors.white.withValues(alpha: 0.1),
                      ),
                    ),
                    child: Text(
                      'Trending',
                      style: TextStyle(
                        color: isTrending ? _cyan : Colors.white70,
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              }
              final q = quickAnime[idx - 1];
              return GestureDetector(
                onTap: () {
                  _searchController.text = q;
                  _loadAnimeList(q);
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 10.w),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(15.r),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Text(
                    q,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 10.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(height: 8.h),
        Expanded(
          child: _loadingList
              ? const Center(
                  child: CircularProgressIndicator(color: _cyan, strokeWidth: 2.5),
                )
              : _listError != null
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _listError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 11.5.sp,
                              ),
                            ),
                            SizedBox(height: 10.h),
                            GestureDetector(
                              onTap: () => _loadAnimeList(_searchController.text),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 14.w,
                                  vertical: 6.h,
                                ),
                                decoration: BoxDecoration(
                                  color: _cyan.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(14.r),
                                ),
                                child: Text(
                                  'Retry',
                                  style: TextStyle(
                                    color: _cyan,
                                    fontSize: 11.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(14.w, 2.h, 14.w, 16.h),
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => SizedBox(height: 8.h),
                      itemBuilder: (_, i) => _buildAnimeCard(_results[i]),
                    ),
        ),
      ],
    );
  }

  Widget _buildAnimeCard(AnimeSearchItem item) {
    return GestureDetector(
      onTap: () => _selectAnime(item),
      child: Container(
        padding: EdgeInsets.all(8.r),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(11.r),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7.r),
              child: item.poster.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: item.poster,
                      width: 48.w,
                      height: 64.h,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _posterFallback(),
                    )
                  : _posterFallback(),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 5.h),
                  Wrap(
                    spacing: 5.w,
                    runSpacing: 4.h,
                    children: [
                      if (item.subCount.isNotEmpty)
                        _badge('SUB ${item.subCount}', const Color(0xFF10B981)),
                      if (item.dubCount.isNotEmpty)
                        _badge('DUB ${item.dubCount}', const Color(0xFFF59E0B)),
                      if (item.mediaType.isNotEmpty)
                        _badge(item.mediaType, const Color(0xFF38BDF8)),
                      if (item.duration.isNotEmpty)
                        _badge(item.duration, Colors.white54),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: 6.w),
            Icon(
              Icons.chevron_right_rounded,
              color: Colors.white38,
              size: 20.r,
            ),
          ],
        ),
      ),
    );
  }

  Widget _posterFallback() {
    return Container(
      width: 48.w,
      height: 64.h,
      color: Colors.white10,
      alignment: Alignment.center,
      child: Icon(Icons.movie_filter_rounded, color: Colors.white38, size: 22.r),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5.r),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildEpisodePicker(AnimeSearchItem anime) {
    final total = _episodes.length;
    final rangeCount = total > 0 ? ((total - 1) ~/ 100) + 1 : 0;
    final safeRangeIdx =
        rangeCount > 0 ? _selectedRangeIndex.clamp(0, rangeCount - 1) : 0;
    final startIdx = safeRangeIdx * 100;
    final endIdx = (startIdx + 100).clamp(0, total);
    final visibleEps =
        total > 0 ? _episodes.sublist(startIdx, endIdx) : const <AnimeEpisodeItem>[];

    AnimeEpisodeItem? nextEp;
    if (_memLastPlayedAnimeId == anime.id && _memLastPlayedEp != null) {
      final lastIdx = _episodes.indexWhere((e) => e.num == _memLastPlayedEp);
      if (lastIdx >= 0 && lastIdx + 1 < _episodes.length) {
        nextEp = _episodes[lastIdx + 1];
      }
    }

    return Column(
      children: [
        // Anime Header + Back + SUB/DUB toggle
        Container(
          padding: EdgeInsets.fromLTRB(10.w, 10.h, 14.w, 10.h),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedAnime = null;
                    _memSelectedAnime = null;
                    _resolveError = null;
                  });
                },
                child: Padding(
                  padding: EdgeInsets.all(6.r),
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: Colors.white,
                    size: 16.r,
                  ),
                ),
              ),
              SizedBox(width: 4.w),
              if (anime.poster.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6.r),
                  child: CachedNetworkImage(
                    imageUrl: anime.poster,
                    width: 30.w,
                    height: 40.h,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              SizedBox(width: 8.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      anime.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      total > 0 ? '$total episodes' : 'Loading episodes...',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 10.sp,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              // SUB / DUB segmented toggle
              Container(
                padding: EdgeInsets.all(2.r),
                decoration: BoxDecoration(
                  color: _card,
                  borderRadius: BorderRadius.circular(8.r),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _audioPill('SUB', 'sub'),
                    _audioPill('DUB', 'dub'),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Quick Next Episode shortcut if user already played an episode of this anime
        if (nextEp != null)
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 2.h),
            child: GestureDetector(
              onTap: () => _playEpisode(nextEp!),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      _cyan.withValues(alpha: 0.22),
                      const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(9.r),
                  border: Border.all(color: _cyan.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.skip_next_rounded, color: _cyan, size: 18.r),
                    SizedBox(width: 6.w),
                    Expanded(
                      child: Text(
                        'Play Next: Episode ${nextEp.num} (${_audioType.toUpperCase()})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (_resolvingEpNum == nextEp.num)
                      SizedBox(
                        width: 14.r,
                        height: 14.r,
                        child: const CircularProgressIndicator(
                          color: _cyan,
                          strokeWidth: 2,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

        // Resolve error banner
        if (_resolveError != null)
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 0),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 7.h),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8.r),
                border: Border.all(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _resolveError!,
                style: TextStyle(
                  color: const Color(0xFFFCA5A5),
                  fontSize: 10.5.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),

        // Episode range tabs for long series (>100 episodes)
        if (rangeCount > 1)
          SizedBox(
            height: 36.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(14.w, 8.h, 14.w, 0),
              itemCount: rangeCount,
              separatorBuilder: (_, __) => SizedBox(width: 6.w),
              itemBuilder: (_, idx) {
                final s = _episodes[idx * 100].num;
                final e = _episodes[((idx + 1) * 100).clamp(0, total) - 1].num;
                final active = idx == safeRangeIdx;
                return GestureDetector(
                  onTap: () => setState(() => _selectedRangeIndex = idx),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 10.w),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: active ? _cyan.withValues(alpha: 0.22) : _card,
                      borderRadius: BorderRadius.circular(14.r),
                      border: Border.all(
                        color: active
                            ? _cyan.withValues(alpha: 0.6)
                            : Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Text(
                      '$s–$e',
                      style: TextStyle(
                        color: active ? _cyan : Colors.white70,
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

        // Episode Grid
        Expanded(
          child: _loadingEpisodes
              ? const Center(
                  child: CircularProgressIndicator(color: _cyan, strokeWidth: 2.5),
                )
              : _episodesError != null
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20.w),
                        child: Text(
                          _episodesError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 11.5.sp,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 16.h),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        mainAxisSpacing: 8.h,
                        crossAxisSpacing: 8.w,
                        childAspectRatio: 1.45,
                      ),
                      itemCount: visibleEps.length,
                      itemBuilder: (_, i) {
                        final ep = visibleEps[i];
                        final isResolving = _resolvingEpNum == ep.num;
                        final isLastPlayed =
                            _memLastPlayedAnimeId == anime.id &&
                            _memLastPlayedEp == ep.num;
                        return GestureDetector(
                          onTap: () => _playEpisode(ep),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isLastPlayed
                                  ? _cyan.withValues(alpha: 0.24)
                                  : ep.isFiller
                                      ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
                                      : _card,
                              borderRadius: BorderRadius.circular(8.r),
                              border: Border.all(
                                color: isLastPlayed
                                    ? _cyan
                                    : ep.isFiller
                                        ? const Color(0xFFF59E0B).withValues(alpha: 0.4)
                                        : Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                            child: isResolving
                                ? SizedBox(
                                    width: 14.r,
                                    height: 14.r,
                                    child: const CircularProgressIndicator(
                                      color: _cyan,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    '${ep.num}',
                                    style: TextStyle(
                                      color: isLastPlayed
                                          ? _cyan
                                          : ep.isFiller
                                              ? const Color(0xFFFBBF24)
                                              : Colors.white,
                                      fontSize: 11.5.sp,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _audioPill(String label, String value) {
    final active = _audioType == value;
    return GestureDetector(
      onTap: () {
        if (_audioType == value) return;
        HapticFeedback.selectionClick();
        setState(() {
          _audioType = value;
          _memType = value;
          _resolveError = null;
        });
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
        decoration: BoxDecoration(
          color: active ? _cyan : Colors.transparent,
          borderRadius: BorderRadius.circular(6.r),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : Colors.white60,
            fontSize: 9.5.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
