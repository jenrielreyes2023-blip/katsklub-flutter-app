import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/voice_room_video_state.dart';
import '../services/auth_service.dart';
import '../services/voice_room_controller.dart';
import '../services/youtube_service.dart';
import 'smooth_bottom_sheet.dart';
import 'voice_room_anime_tab.dart';

/// Host & Admin picker sheet for Video Mode (Watch Party).
/// Supports:
/// - Tab 1: YouTube Search & YouTube URL / Live link
/// - Tab 2: Anime Search, Episodes & Sub/Dub Watch Party
/// - Tab 3: Open M3U Playlist URL / Local .m3u file / Direct .m3u8 & .mp4 streams
/// - Tab 4: Xtream Codes API Login (Server URL, Username, Password, Live TV / Movies)
class VoiceRoomVideoPickerSheet extends StatefulWidget {
  static Future<void> show(
    BuildContext context,
    VoiceRoomController controller,
  ) {
    return SmoothBottomSheetRoute.show<void>(
      context,
      barrierColor: const Color(0x8A000000),
      builder: (_) => VoiceRoomVideoPickerSheet(controller: controller),
    );
  }

  const VoiceRoomVideoPickerSheet({
    super.key,
    required this.controller,
  });

  final VoiceRoomController controller;

  @override
  State<VoiceRoomVideoPickerSheet> createState() =>
      _VoiceRoomVideoPickerSheetState();
}

class _VoiceRoomVideoPickerSheetState extends State<VoiceRoomVideoPickerSheet>
    with SingleTickerProviderStateMixin {
  static const Color _bg = Color(0xFF14151B);
  static const Color _card = Color(0xFF1E2029);
  static const Color _cyan = Color(0xFF1DBBFF);
  static const String _recentM3uKey = 'voice_room_recent_m3u_urls_v1';
  static const String _savedM3uCacheKey = 'voice_room_saved_m3u_cache_v1';
  static const String _xtreamCredsKey = 'voice_room_xtream_creds_v1';
  static const String _xtreamSavedCacheKey = 'voice_room_xtream_cache_v1';

  // In-memory session cache so closing & reopening the sheet keeps the
  // loaded channel list, selected group, and active tab instantaneously.
  static List<M3uChannelItem> _memChannels = const [];
  static List<String> _memGroups = const ['All'];
  static String _memSelectedGroup = 'All';
  static String _memActiveUrl = '';
  static int _memSkippedDrmCount = 0;
  static int _memLastTabIndex = 0;

  static List<M3uChannelItem> _memXtreamChannels = const [];
  static List<String> _memXtreamGroups = const ['All'];
  static String _memXtreamSelectedGroup = 'All';
  static List<_XtreamCategory> _memXtreamCategories = const [];
  static String _memXtreamSelectedCategoryId = '';
  static int _memXtreamTotalInCategory = 0;
  static bool _memXtreamHasMore = false;
  static bool _memXtreamIsVod = false;
  static bool _memXtreamDirectMode = false;
  static int? _memXtreamMaxConnections;
  static int? _memXtreamActiveCons;
  static String _memXtreamHostLabel = '';

  late final TabController _tabController;

  // YouTube tab state
  final TextEditingController _ytInputController = TextEditingController();
  List<YouTubeVideoItem> _ytResults = const [];
  bool _ytLoading = false;
  String? _ytError;

  // M3U / Stream tab state
  final TextEditingController _m3uUrlController = TextEditingController();
  final TextEditingController _channelSearchController = TextEditingController();
  List<M3uChannelItem> _channels = const [];
  List<String> _groups = const ['All'];
  String _selectedGroup = 'All';
  String _activeM3uUrl = '';
  String _channelQuery = '';
  int _skippedDrmCount = 0;
  bool _m3uLoading = false;
  String? _m3uError;
  List<String> _recentM3uUrls = const [];

  // Xtream Codes API tab state
  final TextEditingController _xtreamServerController = TextEditingController();
  final TextEditingController _xtreamUserController = TextEditingController();
  final TextEditingController _xtreamPassController = TextEditingController();
  final TextEditingController _xtreamCategoryController = TextEditingController();
  final TextEditingController _xtreamSearchController = TextEditingController();
  List<M3uChannelItem> _xtreamChannels = const [];
  List<String> _xtreamGroups = const ['All'];
  String _xtreamSelectedGroup = 'All';
  List<_XtreamCategory> _xtreamCategories = const [];
  String _xtreamSelectedCategoryId = '';
  int _xtreamTotalInCategory = 0;
  bool _xtreamHasMore = false;
  bool _xtreamLoadingMore = false;
  List<M3uChannelItem>? _xtreamSearchResults;
  bool _xtreamSearchingServer = false;
  int _xtreamSearchTotalMatches = 0;
  int _xtreamSearchTotalCatalog = 0;
  Timer? _xtreamSearchDebounce;
  int _xtreamRequestSeq = 0;
  String _xtreamQuery = '';
  String _xtreamHostLabel = '';
  bool _xtreamIsVod = false;
  bool _xtreamDirectMode = false;
  int? _xtreamMaxConnections;
  int? _xtreamActiveCons;
  bool _xtreamObscurePass = true;
  bool _xtreamShowForm = true;
  bool _xtreamLoading = false;
  String? _xtreamError;

  bool get _canUseAdvancedStreams => widget.controller.isRoomAdminOrOwner;

  @override
  void initState() {
    super.initState();
    final tabCount = _canUseAdvancedStreams ? 4 : 2;
    _tabController = TabController(
      length: tabCount,
      vsync: this,
      initialIndex: _memLastTabIndex.clamp(0, tabCount - 1),
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        _memLastTabIndex = _tabController.index;
      }
    });

    if (_canUseAdvancedStreams) {
      // Restore in-memory channel list immediately (0ms) when reopening the sheet
      if (_memChannels.isNotEmpty) {
        _channels = _memChannels;
        _groups = _memGroups;
        _selectedGroup = _memSelectedGroup;
        _activeM3uUrl = _memActiveUrl;
        _skippedDrmCount = _memSkippedDrmCount;
        if (_memActiveUrl.isNotEmpty) {
          _m3uUrlController.text = _memActiveUrl;
        }
      }

      if (_memXtreamChannels.isNotEmpty || _memXtreamCategories.isNotEmpty) {
        _xtreamChannels = _memXtreamChannels;
        _xtreamGroups = _memXtreamGroups;
        _xtreamSelectedGroup = _memXtreamSelectedGroup;
        _xtreamCategories = _memXtreamCategories;
        _xtreamSelectedCategoryId = _memXtreamSelectedCategoryId;
        _xtreamTotalInCategory = _memXtreamTotalInCategory;
        _xtreamHasMore = _memXtreamHasMore;
        _xtreamIsVod = _memXtreamIsVod;
        _xtreamDirectMode = _memXtreamDirectMode;
        _xtreamMaxConnections = _memXtreamMaxConnections;
        _xtreamActiveCons = _memXtreamActiveCons;
        _xtreamHostLabel = _memXtreamHostLabel;
        _xtreamShowForm = false;
      }

      _loadRecentAndSavedM3u();
      _loadSavedXtream();
    }
    _searchYouTube('OPM live acoustic');
  }

  @override
  void dispose() {
    _tabController.dispose();
    _ytInputController.dispose();
    _m3uUrlController.dispose();
    _channelSearchController.dispose();
    _xtreamServerController.dispose();
    _xtreamUserController.dispose();
    _xtreamPassController.dispose();
    _xtreamCategoryController.dispose();
    _xtreamSearchController.dispose();
    _xtreamSearchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadRecentAndSavedM3u() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedRecent = prefs.getStringList(_recentM3uKey) ?? const [];
      if (mounted) setState(() => _recentM3uUrls = savedRecent);

      // If in-memory cache is empty (e.g. cold app restart), restore last saved playlist
      if (_channels.isEmpty) {
        final rawCache = prefs.getString(_savedM3uCacheKey);
        if (rawCache != null && rawCache.isNotEmpty) {
          final decoded = jsonDecode(rawCache);
          if (decoded is Map) {
            final savedUrl = (decoded['url'] ?? '').toString();
            final rawCh = (decoded['channels'] as List?) ?? const [];
            final parsedChannels = rawCh
                .whereType<Map>()
                .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
                .where((c) => c.url.isNotEmpty)
                .toList();
            final parsedGroups = ((decoded['groups'] as List?) ?? const ['All'])
                .map((g) => g.toString())
                .toList();
            final savedGroup = (decoded['selectedGroup'] ?? 'All').toString();
            final savedSkipped = (decoded['skippedDrmCount'] as num?)?.toInt() ?? 0;
            final savedAt = (decoded['savedAt'] as num?)?.toInt() ?? 0;

            if (parsedChannels.isNotEmpty && mounted) {
              final effectiveGroups = parsedGroups.isNotEmpty ? parsedGroups : const ['All'];
              final effectiveGroup = effectiveGroups.contains(savedGroup) ? savedGroup : 'All';
              _updateMemCache(
                channels: parsedChannels,
                groups: effectiveGroups,
                selectedGroup: effectiveGroup,
                activeUrl: savedUrl,
                skippedDrmCount: savedSkipped,
              );
              setState(() {
                _channels = parsedChannels;
                _groups = effectiveGroups;
                _selectedGroup = effectiveGroup;
                _activeM3uUrl = savedUrl;
                _skippedDrmCount = savedSkipped;
                if (savedUrl.isNotEmpty) _m3uUrlController.text = savedUrl;
              });

              // Silently refresh relayed playlist URLs if cache is older than 2 hours
              final isStale = DateTime.now().millisecondsSinceEpoch - savedAt > 2 * 60 * 60 * 1000;
              final usesRelay = parsedChannels.first.url.contains('/video/relay/');
              if (savedUrl.isNotEmpty && (isStale || usesRelay)) {
                _loadM3u(url: savedUrl, silentRefresh: true);
              }
            }
          }
        }
      }
    } catch (_) {}
  }

  void _updateMemCache({
    required List<M3uChannelItem> channels,
    required List<String> groups,
    required String selectedGroup,
    required String activeUrl,
    required int skippedDrmCount,
  }) {
    _memChannels = channels;
    _memGroups = groups;
    _memSelectedGroup = selectedGroup;
    _memActiveUrl = activeUrl;
    _memSkippedDrmCount = skippedDrmCount;
  }

  Future<void> _persistSavedM3uCache({
    required String url,
    required List<M3uChannelItem> channels,
    required List<String> groups,
    required String selectedGroup,
    required int skippedDrmCount,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'url': url,
        'channels': channels.map((c) => c.toJson()).toList(),
        'groups': groups,
        'selectedGroup': selectedGroup,
        'skippedDrmCount': skippedDrmCount,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await prefs.setString(_savedM3uCacheKey, payload);
    } catch (_) {}
  }

  Future<void> _saveRecentM3uUrl(String url) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = List<String>.from(_recentM3uUrls)
        ..removeWhere((u) => u == url)
        ..insert(0, url);
      final trimmed = list.take(8).toList();
      await prefs.setStringList(_recentM3uKey, trimmed);
      if (mounted) setState(() => _recentM3uUrls = trimmed);
    } catch (_) {}
  }

  String _formatPlaylistChipLabel(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return rawUrl;
    String host = uri.host;
    if (host.startsWith('line.')) host = host.substring(5);
    if (host.startsWith('www.')) host = host.substring(4);
    final hostShort = host.split('.').first;
    final mode = (uri.queryParameters['mode'] ?? '').trim().toLowerCase();
    final isVod = mode == 'vod' || mode == 'movies' || uri.queryParameters['vod'] == '1';
    final cat = (uri.queryParameters['category'] ??
            uri.queryParameters['cat'] ??
            uri.queryParameters['q'] ??
            '')
        .trim();

    final parts = <String>[hostShort.isNotEmpty ? hostShort : host];
    if (isVod) parts.add('VOD');
    if (cat.isNotEmpty) {
      parts.add(cat.toUpperCase());
    } else if (uri.path.toLowerCase().endsWith('/get.php') ||
        uri.path.toLowerCase().endsWith('/player_api.php')) {
      parts.add('Default');
    }
    return parts.join(' • ');
  }

  Future<void> _searchYouTube(String rawInput) async {
    final q = rawInput.trim();
    if (q.isEmpty) return;

    // Direct pasted YouTube URL / Video ID shortcut -> play immediately!
    final directId = YouTubeService.extractVideoId(q);
    if (directId != null && (q.contains('http') || q.contains('youtu'))) {
      final isLiveUrl = q.toLowerCase().contains('/live/');
      _playYouTubeItem(
        YouTubeVideoItem(
          id: directId,
          title: 'YouTube Video',
          duration: isLiveUrl ? 'LIVE' : '',
          thumbnail: 'https://i.ytimg.com/vi/$directId/hqdefault.jpg',
          author: 'YouTube',
        ),
      );
      return;
    }

    setState(() {
      _ytLoading = true;
      _ytError = null;
    });

    try {
      final items = await YouTubeService().searchVideos(q);
      if (!mounted) return;
      setState(() {
        _ytResults = items;
        _ytLoading = false;
        if (items.isEmpty) _ytError = 'No YouTube videos found for "$q".';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ytLoading = false;
        _ytError = 'Search failed. Please try again.';
      });
    }
  }

  int _parseDurationLabelToMs(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty || cleaned.toLowerCase().contains('live')) return 0;
    final parts = cleaned.split(':').map((e) => int.tryParse(e.trim())).toList();
    if (parts.any((p) => p == null)) return 0;
    if (parts.length == 2) {
      return ((parts[0]! * 60) + parts[1]!) * 1000;
    }
    if (parts.length == 3) {
      return ((parts[0]! * 3600) + (parts[1]! * 60) + parts[2]!) * 1000;
    }
    return 0;
  }

  void _playYouTubeItem(YouTubeVideoItem item) {
    HapticFeedback.lightImpact();
    final isLive = item.duration.toLowerCase().contains('live');
    final durationMs = isLive ? 0 : _parseDurationLabelToMs(item.duration);
    widget.controller.playRoomVideo(
      sourceType: 'youtube',
      youtubeId: item.id,
      title: item.title,
      thumbnailUrl: item.thumbnail,
      isLive: isLive,
      durationMs: durationMs,
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _loadM3u({
    String? url,
    String? content,
    bool silentRefresh = false,
  }) async {
    if (!silentRefresh) {
      setState(() {
        _m3uLoading = true;
        _m3uError = null;
        _skippedDrmCount = 0;
      });
    }

    try {
      final token = await AuthService().getToken();
      final res = await http
          .post(
            ApiConfig.uri('/api/voice-rooms/video/parse-m3u'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              if (url != null && url.isNotEmpty) 'url': url,
              if (content != null && content.isNotEmpty) 'content': content,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final data = jsonDecode(res.body);
      if (!mounted) return;

      if (res.statusCode != 200 || data['ok'] != true) {
        if (!silentRefresh) {
          setState(() {
            _m3uLoading = false;
            _m3uError = (data['error'] ?? 'Could not load playlist').toString();
          });
        }
        return;
      }

      final rawChannels = (data['channels'] as List?) ?? const [];
      final parsedChannels = rawChannels
          .whereType<Map>()
          .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.url.isNotEmpty)
          .toList();

      final rawGroups = (data['groups'] as List?) ?? const ['All'];
      final parsedGroups = rawGroups.map((g) => g.toString()).toList();
      final skipped = (data['skippedDrmCount'] as num?)?.toInt() ?? 0;

      if (url != null && url.isNotEmpty) {
        _saveRecentM3uUrl(url);
      }

      // If it was a single direct .m3u8 / .mp4 stream, play it right away!
      if (!silentRefresh && data['isDirectStream'] == true && parsedChannels.length == 1) {
        _playM3uChannel(parsedChannels.first);
        return;
      }

      final effectiveGroups = parsedGroups.isNotEmpty ? parsedGroups : const ['All'];
      final nextSelectedGroup =
          (silentRefresh && effectiveGroups.contains(_selectedGroup))
              ? _selectedGroup
              : 'All';
      final nextActiveUrl = (url != null && url.isNotEmpty)
          ? url
          : (content != null ? '' : _activeM3uUrl);

      _updateMemCache(
        channels: parsedChannels,
        groups: effectiveGroups,
        selectedGroup: nextSelectedGroup,
        activeUrl: nextActiveUrl,
        skippedDrmCount: skipped,
      );
      _persistSavedM3uCache(
        url: nextActiveUrl,
        channels: parsedChannels,
        groups: effectiveGroups,
        selectedGroup: nextSelectedGroup,
        skippedDrmCount: skipped,
      );

      setState(() {
        _channels = parsedChannels;
        _groups = effectiveGroups;
        _selectedGroup = nextSelectedGroup;
        _activeM3uUrl = nextActiveUrl;
        _skippedDrmCount = skipped;
        _m3uLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (!silentRefresh) {
        setState(() {
          _m3uLoading = false;
          _m3uError = 'Failed to fetch stream/playlist. Check the URL.';
        });
      }
    }
  }

  Future<void> _pickLocalM3uFile() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['m3u', 'm3u8', 'txt'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null) return;
      final content = await File(path).readAsString();
      await _loadM3u(content: content);
    } catch (e) {
      if (mounted) {
        setState(() => _m3uError = 'Could not read selected file.');
      }
    }
  }

  void _playM3uChannel(M3uChannelItem ch) {
    HapticFeedback.lightImpact();
    widget.controller.playRoomVideo(
      sourceType: ch.sourceType,
      url: ch.url,
      title: ch.name,
      thumbnailUrl: ch.logo,
      isLive: ch.isLive,
      headers: ch.headers,
      allowDirect: ch.allowDirect,
    );
    if (mounted) Navigator.of(context).pop();
  }

  List<M3uChannelItem> get _filteredXtreamChannels {
    if (_xtreamSearchResults != null) {
      return _xtreamSearchResults!;
    }
    Iterable<M3uChannelItem> list = _xtreamChannels;
    if (_xtreamCategories.isEmpty && _xtreamSelectedGroup != 'All') {
      list = list.where((c) => c.group == _xtreamSelectedGroup);
    }
    final q = _xtreamQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where(
        (c) =>
            c.name.toLowerCase().contains(q) ||
            c.group.toLowerCase().contains(q),
      );
    }
    return list.toList();
  }

  Future<void> _loadSavedXtream() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawCreds = prefs.getString(_xtreamCredsKey);
      if (rawCreds != null && rawCreds.isNotEmpty) {
        final decoded = jsonDecode(rawCreds);
        if (decoded is Map && mounted) {
          final srv = (decoded['server'] ?? '').toString();
          final usr = (decoded['username'] ?? '').toString();
          final pwd = (decoded['password'] ?? '').toString();
          final cat = (decoded['category'] ?? '').toString();
          final isVod = decoded['isVod'] == true;
          final directMode = decoded['directMode'] == true;
          if (_xtreamServerController.text.isEmpty) _xtreamServerController.text = srv;
          if (_xtreamUserController.text.isEmpty) _xtreamUserController.text = usr;
          if (_xtreamPassController.text.isEmpty) _xtreamPassController.text = pwd;
          if (_xtreamCategoryController.text.isEmpty) _xtreamCategoryController.text = cat;
          if (_xtreamChannels.isEmpty) {
            setState(() {
              _xtreamIsVod = isVod;
              _xtreamDirectMode = directMode;
            });
          }
        }
      }

      if (_xtreamChannels.isEmpty) {
        final rawCache = prefs.getString(_xtreamSavedCacheKey);
        if (rawCache != null && rawCache.isNotEmpty) {
          final decoded = jsonDecode(rawCache);
          if (decoded is Map) {
            final rawCh = (decoded['channels'] as List?) ?? const [];
            final parsedChannels = rawCh
                .whereType<Map>()
                .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
                .where((c) => c.url.isNotEmpty)
                .toList();
            final parsedGroups = ((decoded['groups'] as List?) ?? const ['All'])
                .map((g) => g.toString())
                .toList();
            final savedGroup = (decoded['selectedGroup'] ?? 'All').toString();
            final savedHost = (decoded['hostLabel'] ?? '').toString();
            final savedVod = decoded['isVod'] == true;
            final savedDirect = decoded['directMode'] == true;
            final savedMaxCons = (decoded['maxConnections'] as num?)?.toInt();
            final savedActiveCons = (decoded['activeCons'] as num?)?.toInt();

            if (parsedChannels.isNotEmpty && mounted) {
              final effectiveGroups =
                  parsedGroups.isNotEmpty ? parsedGroups : const ['All'];
              final effectiveGroup =
                  effectiveGroups.contains(savedGroup) ? savedGroup : 'All';
              _updateXtreamMemCache(
                channels: parsedChannels,
                groups: effectiveGroups,
                selectedGroup: effectiveGroup,
                isVod: savedVod,
                directMode: savedDirect,
                maxConnections: savedMaxCons,
                activeCons: savedActiveCons,
                hostLabel: savedHost,
              );
              setState(() {
                _xtreamChannels = parsedChannels;
                _xtreamGroups = effectiveGroups;
                _xtreamSelectedGroup = effectiveGroup;
                _xtreamIsVod = savedVod;
                _xtreamDirectMode = savedDirect;
                _xtreamMaxConnections = savedMaxCons;
                _xtreamActiveCons = savedActiveCons;
                _xtreamHostLabel = savedHost;
                _xtreamShowForm = false;
              });

              // Refresh relay tokens silently in the background if we have saved creds
              if (_xtreamServerController.text.trim().isNotEmpty &&
                  _xtreamUserController.text.trim().isNotEmpty &&
                  _xtreamPassController.text.trim().isNotEmpty) {
                _connectXtream(silentRefresh: true);
              }
            }
          }
        }
      }
    } catch (_) {}
  }

  void _updateXtreamMemCache({
    required List<M3uChannelItem> channels,
    required List<String> groups,
    required String selectedGroup,
    List<_XtreamCategory>? categories,
    String? selectedCategoryId,
    int? totalInCategory,
    bool? hasMore,
    required bool isVod,
    required bool directMode,
    int? maxConnections,
    int? activeCons,
    required String hostLabel,
  }) {
    _memXtreamChannels = channels;
    _memXtreamGroups = groups;
    _memXtreamSelectedGroup = selectedGroup;
    if (categories != null) _memXtreamCategories = categories;
    if (selectedCategoryId != null) _memXtreamSelectedCategoryId = selectedCategoryId;
    if (totalInCategory != null) _memXtreamTotalInCategory = totalInCategory;
    if (hasMore != null) _memXtreamHasMore = hasMore;
    _memXtreamIsVod = isVod;
    _memXtreamDirectMode = directMode;
    _memXtreamMaxConnections = maxConnections;
    _memXtreamActiveCons = activeCons;
    _memXtreamHostLabel = hostLabel;
  }

  /// Auto-splits if user pastes a full `player_api.php` or `get.php` URL
  /// into the Server URL field.
  void _handleXtreamServerInputChanged(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.contains('username=') || !trimmed.contains('password=')) return;
    final candidate = RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)
        ? trimmed
        : 'http://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty) return;
    final u = (uri.queryParameters['username'] ?? '').trim();
    final p = (uri.queryParameters['password'] ?? '').trim();
    if (u.isEmpty || p.isEmpty) return;

    final cleanOrigin =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    final cat = (uri.queryParameters['category'] ??
            uri.queryParameters['cat'] ??
            uri.queryParameters['q'] ??
            '')
        .trim();
    final mode = (uri.queryParameters['mode'] ?? '').trim().toLowerCase();
    final isVod =
        mode == 'vod' || mode == 'movies' || uri.queryParameters['vod'] == '1';

    _xtreamServerController.text = cleanOrigin;
    _xtreamServerController.selection =
        TextSelection.collapsed(offset: cleanOrigin.length);
    _xtreamUserController.text = u;
    _xtreamPassController.text = p;
    if (cat.isNotEmpty) _xtreamCategoryController.text = cat;
    setState(() => _xtreamIsVod = isVod);
  }

  Uri? _buildXtreamRequestUri({required bool isVod}) {
    var server = _xtreamServerController.text.trim();
    final username = _xtreamUserController.text.trim();
    final password = _xtreamPassController.text.trim();
    final category = _xtreamCategoryController.text.trim();

    if (server.isEmpty || username.isEmpty || password.isEmpty) return null;
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(server)) {
      server = 'http://$server';
    }
    final parsed = Uri.tryParse(server);
    if (parsed == null || parsed.host.isEmpty) return null;

    final queryParams = <String, String>{
      'username': username,
      'password': password,
      if (isVod) 'mode': 'vod',
      if (category.isNotEmpty) 'category': category,
    };

    return Uri(
      scheme: parsed.scheme,
      host: parsed.host,
      port: parsed.hasPort ? parsed.port : null,
      path: '/player_api.php',
      queryParameters: queryParams,
    );
  }

  Future<void> _connectXtream({
    bool? overrideVod,
    bool? overrideDirect,
    bool silentRefresh = false,
  }) async {
    final targetVod = overrideVod ?? _xtreamIsVod;
    final targetDirect = overrideDirect ?? _xtreamDirectMode;
    final requestUri = _buildXtreamRequestUri(isVod: targetVod);
    if (requestUri == null) {
      if (!silentRefresh) {
        setState(() {
          _xtreamError = 'Please enter Server URL, Username, and Password.';
        });
      }
      return;
    }

    FocusScope.of(context).unfocus();
    if (!silentRefresh) {
      HapticFeedback.lightImpact();
      setState(() {
        _xtreamIsVod = targetVod;
        _xtreamDirectMode = targetDirect;
        _xtreamLoading = true;
        _xtreamError = null;
      });
    }

    try {
      final token = await AuthService().getToken();
      final res = await http
          .post(
            ApiConfig.uri('/api/voice-rooms/video/parse-m3u'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'url': requestUri.toString(),
              'direct': targetDirect,
            }),
          )
          .timeout(const Duration(seconds: 25));

      final data = jsonDecode(res.body);
      if (!mounted) return;

      if (res.statusCode != 200 || data['ok'] != true) {
        if (!silentRefresh) {
          setState(() {
            _xtreamLoading = false;
            _xtreamError =
                (data['error'] ?? 'Could not connect to Xtream server.')
                    .toString();
          });
        }
        return;
      }

      final rawChannels = (data['channels'] as List?) ?? const [];
      final parsedChannels = rawChannels
          .whereType<Map>()
          .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.url.isNotEmpty)
          .toList();
      final rawCategories = (data['categories'] as List?) ?? const [];
      final parsedCategories = rawCategories
          .whereType<Map>()
          .map((m) => _XtreamCategory.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.id.isNotEmpty && c.name.isNotEmpty)
          .toList();
      final activeCatId = (data['activeCategoryId'] ?? '').toString();
      final activeCatName = (data['activeCategoryName'] ?? '').toString();
      final totalInCat =
          (data['totalInCategory'] as num?)?.toInt() ?? parsedChannels.length;
      final hasMoreInCat = data['hasMore'] == true;

      final rawGroups = (data['groups'] as List?) ?? const ['All'];
      final parsedGroups = rawGroups.map((g) => g.toString()).toList();
      final effectiveGroups =
          parsedGroups.isNotEmpty ? parsedGroups : const ['All'];
      final nextSelectedGroup = activeCatName.isNotEmpty
          ? activeCatName
          : ((silentRefresh && effectiveGroups.contains(_xtreamSelectedGroup))
              ? _xtreamSelectedGroup
              : effectiveGroups.first);
      final hostLabel = requestUri.host;
      final accountInfo = data['accountInfo'] is Map
          ? Map<String, dynamic>.from(data['accountInfo'])
          : null;
      final parsedMaxCons = (accountInfo?['maxConnections'] as num?)?.toInt() ??
          _xtreamMaxConnections;
      final parsedActiveCons = (accountInfo?['activeCons'] as num?)?.toInt() ??
          _xtreamActiveCons;

      _updateXtreamMemCache(
        channels: parsedChannels,
        groups: effectiveGroups,
        selectedGroup: nextSelectedGroup,
        categories: parsedCategories,
        selectedCategoryId: activeCatId,
        totalInCategory: totalInCat,
        hasMore: hasMoreInCat,
        isVod: targetVod,
        directMode: targetDirect,
        maxConnections: parsedMaxCons,
        activeCons: parsedActiveCons,
        hostLabel: hostLabel,
      );

      // Persist credentials + channel cache
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _xtreamCredsKey,
          jsonEncode({
            'server': _xtreamServerController.text.trim(),
            'username': _xtreamUserController.text.trim(),
            'password': _xtreamPassController.text.trim(),
            'category': _xtreamCategoryController.text.trim(),
            'isVod': targetVod,
            'directMode': targetDirect,
          }),
        );
        await prefs.setString(
          _xtreamSavedCacheKey,
          jsonEncode({
            'hostLabel': hostLabel,
            'isVod': targetVod,
            'directMode': targetDirect,
            'maxConnections': parsedMaxCons,
            'activeCons': parsedActiveCons,
            'channels': parsedChannels.map((c) => c.toJson()).toList(),
            'groups': effectiveGroups,
            'selectedGroup': nextSelectedGroup,
            'savedAt': DateTime.now().millisecondsSinceEpoch,
          }),
        );
      } catch (_) {}

      setState(() {
        _xtreamChannels = parsedChannels;
        _xtreamGroups = effectiveGroups;
        _xtreamSelectedGroup = nextSelectedGroup;
        _xtreamCategories = parsedCategories;
        _xtreamSelectedCategoryId = activeCatId;
        _xtreamTotalInCategory = totalInCat;
        _xtreamHasMore = hasMoreInCat;
        _xtreamSearchResults = null;
        _xtreamSearchingServer = false;
        _xtreamQuery = '';
        _xtreamSearchController.clear();
        _xtreamIsVod = targetVod;
        _xtreamDirectMode = targetDirect;
        _xtreamMaxConnections = parsedMaxCons;
        _xtreamActiveCons = parsedActiveCons;
        _xtreamHostLabel = hostLabel;
        _xtreamShowForm = false;
        _xtreamLoading = false;
        _xtreamError = null;
      });
    } catch (_) {
      if (!mounted) return;
      if (!silentRefresh) {
        setState(() {
          _xtreamLoading = false;
          _xtreamError =
              'Connection failed or timed out. Check your Server URL & credentials.';
        });
      }
    }
  }

  Future<void> _selectXtreamCategory(_XtreamCategory cat) async {
    final requestUri = _buildXtreamRequestUri(isVod: _xtreamIsVod);
    if (requestUri == null) return;
    final seq = ++_xtreamRequestSeq;
    _xtreamSearchDebounce?.cancel();
    HapticFeedback.selectionClick();

    setState(() {
      _xtreamSelectedCategoryId = cat.id;
      _xtreamSelectedGroup = cat.name;
      _xtreamSearchResults = null;
      _xtreamSearchingServer = false;
      _xtreamQuery = '';
      _xtreamSearchController.clear();
      _xtreamLoading = true;
      _xtreamLoadingMore = false;
      _xtreamError = null;
    });

    try {
      final token = await AuthService().getToken();
      final res = await http
          .post(
            ApiConfig.uri('/api/voice-rooms/video/xtream/category'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'url': requestUri.toString(),
              'direct': _xtreamDirectMode,
              'categoryId': cat.id,
              'categoryName': cat.name,
              'offset': 0,
              'limit': 150,
            }),
          )
          .timeout(const Duration(seconds: 18));

      final data = jsonDecode(res.body);
      if (!mounted || seq != _xtreamRequestSeq) return;

      if (res.statusCode != 200 || data['ok'] != true) {
        setState(() {
          _xtreamLoading = false;
          _xtreamError =
              (data['error'] ?? 'Could not load category.').toString();
        });
        return;
      }

      final rawChannels = (data['channels'] as List?) ?? const [];
      final parsedChannels = rawChannels
          .whereType<Map>()
          .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.url.isNotEmpty)
          .toList();
      final total = (data['total'] as num?)?.toInt() ?? parsedChannels.length;
      final hasMore = data['hasMore'] == true;

      _updateXtreamMemCache(
        channels: parsedChannels,
        groups: [cat.name],
        selectedGroup: cat.name,
        categories: _xtreamCategories,
        selectedCategoryId: cat.id,
        totalInCategory: total,
        hasMore: hasMore,
        isVod: _xtreamIsVod,
        directMode: _xtreamDirectMode,
        maxConnections: _xtreamMaxConnections,
        activeCons: _xtreamActiveCons,
        hostLabel: _xtreamHostLabel,
      );

      setState(() {
        _xtreamChannels = parsedChannels;
        _xtreamTotalInCategory = total;
        _xtreamHasMore = hasMore;
        _xtreamLoading = false;
        _xtreamError = null;
      });
    } catch (_) {
      if (!mounted || seq != _xtreamRequestSeq) return;
      setState(() {
        _xtreamLoading = false;
        _xtreamError = 'Failed to load category. Tap again to retry.';
      });
    }
  }

  Future<void> _loadMoreXtreamCategory() async {
    if (_xtreamLoadingMore || !_xtreamHasMore || _xtreamSelectedCategoryId.isEmpty) {
      return;
    }
    final requestUri = _buildXtreamRequestUri(isVod: _xtreamIsVod);
    if (requestUri == null) return;
    final seq = _xtreamRequestSeq;
    final catId = _xtreamSelectedCategoryId;
    final catName = _xtreamSelectedGroup;
    final offset = _xtreamChannels.length;

    setState(() => _xtreamLoadingMore = true);
    try {
      final token = await AuthService().getToken();
      final res = await http
          .post(
            ApiConfig.uri('/api/voice-rooms/video/xtream/category'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'url': requestUri.toString(),
              'direct': _xtreamDirectMode,
              'categoryId': catId,
              'categoryName': catName,
              'offset': offset,
              'limit': 150,
            }),
          )
          .timeout(const Duration(seconds: 18));

      final data = jsonDecode(res.body);
      if (!mounted || seq != _xtreamRequestSeq) return;
      if (res.statusCode == 200 && data['ok'] == true) {
        final rawChannels = (data['channels'] as List?) ?? const [];
        final more = rawChannels
            .whereType<Map>()
            .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
            .where((c) => c.url.isNotEmpty)
            .toList();
        final merged = [..._xtreamChannels, ...more];
        final total = (data['total'] as num?)?.toInt() ?? merged.length;
        final hasMore = data['hasMore'] == true;
        _memXtreamChannels = merged;
        _memXtreamTotalInCategory = total;
        _memXtreamHasMore = hasMore;
        setState(() {
          _xtreamChannels = merged;
          _xtreamTotalInCategory = total;
          _xtreamHasMore = hasMore;
          _xtreamLoadingMore = false;
        });
      } else {
        setState(() => _xtreamLoadingMore = false);
      }
    } catch (_) {
      if (mounted && seq == _xtreamRequestSeq) {
        setState(() => _xtreamLoadingMore = false);
      }
    }
  }

  void _onXtreamSearchChanged(String raw) {
    final trimmed = raw.trim();
    _xtreamSearchDebounce?.cancel();
    if (trimmed.isEmpty) {
      _xtreamRequestSeq++;
      setState(() {
        _xtreamQuery = '';
        _xtreamSearchResults = null;
        _xtreamSearchingServer = false;
        _xtreamError = null;
      });
      return;
    }
    setState(() => _xtreamQuery = raw);
    if (trimmed.length >= 2) {
      _xtreamSearchDebounce = Timer(const Duration(milliseconds: 450), () {
        if (mounted) _searchXtreamServer(trimmed);
      });
    }
  }

  Future<void> _searchXtreamServer(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return;
    final requestUri = _buildXtreamRequestUri(isVod: _xtreamIsVod);
    if (requestUri == null) return;
    final seq = ++_xtreamRequestSeq;

    setState(() {
      _xtreamSearchingServer = true;
      _xtreamError = null;
    });

    try {
      final token = await AuthService().getToken();
      final res = await http
          .post(
            ApiConfig.uri('/api/voice-rooms/video/xtream/search'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'url': requestUri.toString(),
              'direct': _xtreamDirectMode,
              'query': trimmed,
              'limit': 120,
            }),
          )
          .timeout(const Duration(seconds: 28));

      final data = jsonDecode(res.body);
      if (!mounted || seq != _xtreamRequestSeq) return;
      if (res.statusCode != 200 || data['ok'] != true) {
        setState(() {
          _xtreamSearchingServer = false;
          _xtreamError =
              (data['error'] ?? 'Server search failed.').toString();
        });
        return;
      }

      final rawChannels = (data['channels'] as List?) ?? const [];
      final parsed = rawChannels
          .whereType<Map>()
          .map((m) => M3uChannelItem.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.url.isNotEmpty)
          .toList();

      setState(() {
        _xtreamSearchResults = parsed;
        _xtreamSearchTotalMatches =
            (data['totalMatches'] as num?)?.toInt() ?? parsed.length;
        _xtreamSearchTotalCatalog =
            (data['totalCatalog'] as num?)?.toInt() ?? parsed.length;
        _xtreamSearchingServer = false;
        _xtreamError = null;
      });
    } catch (_) {
      if (!mounted || seq != _xtreamRequestSeq) return;
      setState(() {
        _xtreamSearchingServer = false;
        _xtreamError = 'Search timed out. Try a more specific title.';
      });
    }
  }

  Future<void> _openXtreamCategoriesSheet() async {
    if (_xtreamCategories.isEmpty) return;
    HapticFeedback.lightImpact();
    final filterCtrl = TextEditingController();
    String catQuery = '';

    final picked = await showModalBottomSheet<_XtreamCategory>(
      context: context,
      backgroundColor: _bg,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18.r)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = catQuery.trim().toLowerCase();
          final visible = q.isEmpty
              ? _xtreamCategories
              : _xtreamCategories
                  .where((c) => c.name.toLowerCase().contains(q))
                  .toList();
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.68,
            child: Column(
              children: [
                SizedBox(height: 10.h),
                Container(
                  width: 36.w,
                  height: 4.h,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 8.h),
                  child: Row(
                    children: [
                      Icon(Icons.category_rounded, color: _cyan, size: 17.r),
                      SizedBox(width: 7.w),
                      Text(
                        'All ${_xtreamIsVod ? 'Movie' : 'Live TV'} Categories (${_xtreamCategories.length})',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(14.w, 0, 14.w, 8.h),
                  child: TextField(
                    controller: filterCtrl,
                    autofocus: false,
                    onChanged: (v) => setSheetState(() => catQuery = v),
                    style: TextStyle(color: Colors.white, fontSize: 11.5.sp),
                    decoration: InputDecoration(
                      hintText: 'Search category (e.g. PH, Netflix, Anime, NBA)...',
                      hintStyle:
                          TextStyle(color: Colors.white38, fontSize: 11.sp),
                      filled: true,
                      fillColor: _card,
                      isDense: true,
                      prefixIcon: Icon(Icons.search_rounded,
                          color: Colors.white54, size: 16.r),
                      contentPadding: EdgeInsets.symmetric(
                          horizontal: 10.w, vertical: 9.h),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10.r),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: EdgeInsets.fromLTRB(14.w, 2.h, 14.w, 16.h),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => SizedBox(height: 5.h),
                    itemBuilder: (_, idx) {
                      final cat = visible[idx];
                      final isSelected = cat.id == _xtreamSelectedCategoryId;
                      return GestureDetector(
                        onTap: () => Navigator.of(ctx).pop(cat),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 10.h,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? _cyan.withValues(alpha: 0.18)
                                : _card,
                            borderRadius: BorderRadius.circular(10.r),
                            border: Border.all(
                              color: isSelected ? _cyan : Colors.white10,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cat.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSelected ? _cyan : Colors.white,
                                    fontSize: 11.5.sp,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (isSelected)
                                Icon(Icons.check_rounded,
                                    color: _cyan, size: 16.r),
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
      ),
    );
    filterCtrl.dispose();
    if (picked != null && mounted) {
      _selectXtreamCategory(picked);
    }
  }

  List<M3uChannelItem> get _filteredChannels {
    Iterable<M3uChannelItem> list = _channels;
    if (_selectedGroup != 'All') {
      list = list.where((c) => c.group == _selectedGroup);
    }
    final q = _channelQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where(
        (c) =>
            c.name.toLowerCase().contains(q) ||
            c.group.toLowerCase().contains(q),
      );
    }
    return list.toList();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.74,
      padding: EdgeInsets.only(bottom: bottomInset > 0 ? bottomInset : bottomSafe),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      child: Column(
        children: [
          SizedBox(height: 8.h),
          Container(
            width: 36.w,
            height: 4.h,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2.r),
            ),
          ),
          SizedBox(height: 10.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16.w),
            child: Row(
              children: [
                Icon(Icons.live_tv_rounded, color: _cyan, size: 18.r),
                SizedBox(width: 8.w),
                Text(
                  'Play Video / Stream',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                if (widget.controller.videoState.isActive &&
                    widget.controller.canControlCurrentVideo)
                  GestureDetector(
                    onTap: () {
                      widget.controller.stopRoomVideo();
                      Navigator.of(context).pop();
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      child: Text(
                        'Stop Video',
                        style: TextStyle(
                          color: const Color(0xFFF87171),
                          fontSize: 10.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: 8.h),
          TabBar(
            controller: _tabController,
            indicatorColor: _cyan,
            indicatorWeight: 2.5,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white54,
            labelStyle: TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w700),
            labelPadding: EdgeInsets.symmetric(horizontal: 6.w),
            tabs: _canUseAdvancedStreams
                ? const [
                    Tab(text: 'YouTube'),
                    Tab(text: 'Anime'),
                    Tab(text: 'M3U / HLS'),
                    Tab(text: 'Xtream API'),
                  ]
                : const [
                    Tab(text: 'YouTube'),
                    Tab(text: 'Anime'),
                  ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: _canUseAdvancedStreams
                  ? [
                      _buildYouTubeTab(),
                      VoiceRoomAnimeTab(
                        controller: widget.controller,
                        onVideoStarted: () {
                          if (mounted) Navigator.of(context).pop();
                        },
                      ),
                      _buildM3uTab(),
                      _buildXtreamTab(),
                    ]
                  : [
                      _buildYouTubeTab(),
                      VoiceRoomAnimeTab(
                        controller: widget.controller,
                        onVideoStarted: () {
                          if (mounted) Navigator.of(context).pop();
                        },
                      ),
                    ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildYouTubeTab() {
    const quickQueries = [
      'NBA highlights',
      'PBA live',
      'OPM live',
      'Anime OST',
      'Lofi hip hop live',
    ];

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 8.h),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ytInputController,
                  style: TextStyle(color: Colors.white, fontSize: 12.sp),
                  textInputAction: TextInputAction.search,
                  onSubmitted: _searchYouTube,
                  decoration: InputDecoration(
                    hintText: 'Search YouTube or paste video/live link...',
                    hintStyle: TextStyle(color: Colors.white38, fontSize: 11.5.sp),
                    filled: true,
                    fillColor: _card,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
                    prefixIcon: Icon(Icons.search_rounded, color: Colors.white54, size: 18.r),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.r),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 8.w),
              GestureDetector(
                onTap: () => _searchYouTube(_ytInputController.text),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 11.h),
                  decoration: BoxDecoration(
                    color: _cyan,
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Text(
                    'Go',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 28.h,
          child: ListView.separated(
            padding: EdgeInsets.symmetric(horizontal: 14.w),
            scrollDirection: Axis.horizontal,
            itemCount: quickQueries.length,
            separatorBuilder: (_, __) => SizedBox(width: 6.w),
            itemBuilder: (_, idx) {
              final label = quickQueries[idx];
              return GestureDetector(
                onTap: () {
                  _ytInputController.text = label;
                  _searchYouTube(label);
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(14.r),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(color: Colors.white70, fontSize: 10.sp),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(height: 8.h),
        Expanded(
          child: _ytLoading
              ? const Center(child: CircularProgressIndicator(color: _cyan))
              : _ytError != null
                  ? Center(
                      child: Text(
                        _ytError!,
                        style: TextStyle(color: Colors.white60, fontSize: 11.5.sp),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(14.w, 4.h, 14.w, 16.h),
                      itemCount: _ytResults.length,
                      separatorBuilder: (_, __) => SizedBox(height: 8.h),
                      itemBuilder: (_, i) {
                        final item = _ytResults[i];
                        return GestureDetector(
                          onTap: () => _playYouTubeItem(item),
                          child: Container(
                            padding: EdgeInsets.all(8.r),
                            decoration: BoxDecoration(
                              color: _card,
                              borderRadius: BorderRadius.circular(12.r),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8.r),
                                  child: Stack(
                                    children: [
                                      CachedNetworkImage(
                                        imageUrl: item.thumbnail,
                                        width: 92.w,
                                        height: 54.h,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) => Container(
                                          width: 92.w,
                                          height: 54.h,
                                          color: Colors.black26,
                                          child: const Icon(Icons.play_circle_outline, color: Colors.white38),
                                        ),
                                      ),
                                      if (item.duration.isNotEmpty)
                                        Positioned(
                                          right: 4,
                                          bottom: 4,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.78),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              item.duration,
                                              style: TextStyle(color: Colors.white, fontSize: 8.5.sp),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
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
                                          fontSize: 11.5.sp,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      SizedBox(height: 4.h),
                                      Text(
                                        item.author,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: Colors.white54, fontSize: 9.5.sp),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(Icons.play_circle_fill_rounded, color: _cyan, size: 24.r),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildM3uTab() {
    final filtered = _filteredChannels;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 6.h),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _m3uUrlController,
                  style: TextStyle(color: Colors.white, fontSize: 11.5.sp),
                  textInputAction: TextInputAction.go,
                  onSubmitted: (v) => _loadM3u(url: v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Paste .m3u playlist or .m3u8 / .mp4 URL...',
                    hintStyle: TextStyle(color: Colors.white38, fontSize: 11.sp),
                    filled: true,
                    fillColor: _card,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12.r),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 6.w),
              GestureDetector(
                onTap: _pickLocalM3uFile,
                child: Container(
                  padding: EdgeInsets.all(10.r),
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Icon(Icons.folder_open_rounded, color: Colors.white70, size: 18.r),
                ),
              ),
              SizedBox(width: 6.w),
              GestureDetector(
                onTap: () => _loadM3u(url: _m3uUrlController.text.trim()),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 11.h),
                  decoration: BoxDecoration(
                    color: _cyan,
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Text(
                    'Load',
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

        if (_recentM3uUrls.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: 4.h),
            child: SizedBox(
              height: 28.h,
              child: ListView.separated(
                padding: EdgeInsets.symmetric(horizontal: 14.w),
                scrollDirection: Axis.horizontal,
                itemCount: _recentM3uUrls.length,
                separatorBuilder: (_, __) => SizedBox(width: 6.w),
                itemBuilder: (_, idx) {
                  final u = _recentM3uUrls[idx];
                  final label = _formatPlaylistChipLabel(u);
                  final isCurrent = _activeM3uUrl == u && _channels.isNotEmpty;
                  return GestureDetector(
                    onTap: () {
                      _m3uUrlController.text = u;
                      _loadM3u(url: u);
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                      decoration: BoxDecoration(
                        color: isCurrent ? _cyan.withValues(alpha: 0.22) : _card,
                        borderRadius: BorderRadius.circular(14.r),
                        border: Border.all(
                          color: isCurrent ? _cyan : Colors.white12,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isCurrent ? Icons.check_circle_rounded : Icons.history_rounded,
                            color: _cyan,
                            size: 12.r,
                          ),
                          SizedBox(width: 4.w),
                          Text(
                            label,
                            style: TextStyle(
                              color: isCurrent ? _cyan : Colors.white70,
                              fontSize: 10.sp,
                              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

        if (_skippedDrmCount > 0)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 4.h),
            child: Text(
              'Note: $_skippedDrmCount DRM/MPD channel(s) were skipped (unsupported).',
              style: TextStyle(color: const Color(0xFFFBBF24), fontSize: 9.5.sp),
            ),
          ),

        if (_channels.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 4.h, 14.w, 6.h),
            child: TextField(
              controller: _channelSearchController,
              onChanged: (v) => setState(() => _channelQuery = v),
              style: TextStyle(color: Colors.white, fontSize: 11.5.sp),
              decoration: InputDecoration(
                hintText: 'Filter ${_channels.length} channels...',
                hintStyle: TextStyle(color: Colors.white38, fontSize: 11.sp),
                filled: true,
                fillColor: _card,
                isDense: true,
                prefixIcon: Icon(Icons.filter_list_rounded, color: Colors.white54, size: 16.r),
                contentPadding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10.r),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_groups.length > 1)
            SizedBox(
              height: 28.h,
              child: ListView.separated(
                padding: EdgeInsets.symmetric(horizontal: 14.w),
                scrollDirection: Axis.horizontal,
                itemCount: _groups.length,
                separatorBuilder: (_, __) => SizedBox(width: 6.w),
                itemBuilder: (_, idx) {
                  final g = _groups[idx];
                  final selected = g == _selectedGroup;
                  return GestureDetector(
                    onTap: () {
                      _memSelectedGroup = g;
                      setState(() => _selectedGroup = g);
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                      decoration: BoxDecoration(
                        color: selected ? _cyan.withValues(alpha: 0.22) : _card,
                        borderRadius: BorderRadius.circular(14.r),
                        border: Border.all(
                          color: selected ? _cyan : Colors.white12,
                        ),
                      ),
                      child: Text(
                        g,
                        style: TextStyle(
                          color: selected ? _cyan : Colors.white70,
                          fontSize: 10.sp,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          SizedBox(height: 6.h),
        ],

        Expanded(
          child: _m3uLoading
              ? const Center(child: CircularProgressIndicator(color: _cyan))
              : _m3uError != null
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24.w),
                        child: Text(
                          _m3uError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: const Color(0xFFF87171), fontSize: 11.5.sp),
                        ),
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 28.w),
                            child: Text(
                              'Paste an unencrypted .m3u playlist URL, direct .m3u8 / .mp4 stream link, or pick a local .m3u file.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white54, fontSize: 11.sp, height: 1.4),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(14.w, 4.h, 14.w, 16.h),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => SizedBox(height: 6.h),
                          itemBuilder: (_, i) => _buildChannelTile(filtered[i]),
                        ),
        ),
      ],
    );
  }

  Widget _buildXtreamTab() {
    final filtered = _filteredXtreamChannels;
    final showLoginForm = _xtreamShowForm ||
        (_xtreamChannels.isEmpty && _xtreamCategories.isEmpty);

    if (showLoginForm) {
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(14.w, 12.h, 14.w, 18.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.dns_rounded, color: _cyan, size: 15.r),
                SizedBox(width: 6.w),
                Text(
                  'Xtream Codes Login',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (_xtreamChannels.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _xtreamShowForm = false),
                    child: Text(
                      'Back to Channels',
                      style: TextStyle(
                        color: _cyan,
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 10.h),
            _buildXtreamInput(
              controller: _xtreamServerController,
              hint: 'Server URL (e.g. http://host:8080)',
              icon: Icons.link_rounded,
              keyboardType: TextInputType.url,
              onChanged: _handleXtreamServerInputChanged,
            ),
            SizedBox(height: 8.h),
            Row(
              children: [
                Expanded(
                  child: _buildXtreamInput(
                    controller: _xtreamUserController,
                    hint: 'Username',
                    icon: Icons.person_outline_rounded,
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: _buildXtreamInput(
                    controller: _xtreamPassController,
                    hint: 'Password',
                    icon: Icons.lock_outline_rounded,
                    obscureText: _xtreamObscurePass,
                    suffixIcon: GestureDetector(
                      onTap: () => setState(
                        () => _xtreamObscurePass = !_xtreamObscurePass,
                      ),
                      child: Icon(
                        _xtreamObscurePass
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        color: Colors.white38,
                        size: 16.r,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            _buildXtreamInput(
              controller: _xtreamCategoryController,
              hint: 'Category filter (optional, e.g. PH, NBA, HBO)',
              icon: Icons.category_outlined,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _connectXtream(),
            ),
            SizedBox(height: 10.h),
            // Live TV / Movies (VOD) mode toggle
            Container(
              padding: EdgeInsets.all(3.r),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(11.r),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _buildXtreamModePill(
                      label: 'Live TV',
                      icon: Icons.live_tv_rounded,
                      selected: !_xtreamIsVod,
                      onTap: () => setState(() => _xtreamIsVod = false),
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: _buildXtreamModePill(
                      label: 'Movies (VOD)',
                      icon: Icons.movie_outlined,
                      selected: _xtreamIsVod,
                      onTap: () => setState(() => _xtreamIsVod = true),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 8.h),
            // Delivery mode toggle: VPS Relay vs Direct (0 VPS BW)
            Container(
              padding: EdgeInsets.all(3.r),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(11.r),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _buildXtreamModePill(
                      label: 'VPS Relay',
                      icon: Icons.shield_outlined,
                      selected: !_xtreamDirectMode,
                      onTap: () => setState(() => _xtreamDirectMode = false),
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: _buildXtreamModePill(
                      label: 'Direct (0 BW)',
                      icon: Icons.bolt_rounded,
                      selected: _xtreamDirectMode,
                      accentColor: const Color(0xFF22C55E),
                      onTap: () => setState(() => _xtreamDirectMode = true),
                    ),
                  ),
                ],
              ),
            ),
            if (_xtreamError != null) ...[
              SizedBox(height: 8.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 7.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9.r),
                  border: Border.all(
                    color: const Color(0xFFF87171).withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _xtreamError!,
                  style: TextStyle(
                    color: const Color(0xFFF87171),
                    fontSize: 10.5.sp,
                  ),
                ),
              ),
            ],
            SizedBox(height: 12.h),
            GestureDetector(
              onTap: _xtreamLoading ? null : () => _connectXtream(),
              child: Container(
                height: 40.h,
                decoration: BoxDecoration(
                  color: _xtreamLoading ? _cyan.withValues(alpha: 0.6) : _cyan,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                alignment: Alignment.center,
                child: _xtreamLoading
                    ? SizedBox(
                        width: 18.r,
                        height: 18.r,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _xtreamIsVod
                            ? 'Connect & Load Movies'
                            : 'Connect & Load Live TV',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
            SizedBox(height: 10.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _xtreamDirectMode ? Icons.bolt_rounded : Icons.shield_outlined,
                  color: _xtreamDirectMode
                      ? const Color(0xFFFBBF24)
                      : Colors.white38,
                  size: 13.r,
                ),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    _xtreamDirectMode
                        ? 'Direct mode uses 0 VPS bandwidth. Best for solo watching or multi-connection plans — stream URL is sent directly to viewers.'
                        : 'VPS Relay hides your credentials and shares 1 upstream connection for everyone watching Live TV.',
                    style: TextStyle(
                      color: _xtreamDirectMode
                          ? const Color(0xFFFDE68A)
                          : Colors.white38,
                      fontSize: 9.5.sp,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Connected state: compact header + Live/VOD quick switch + search + groups + channels
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(14.w, 10.h, 14.w, 6.h),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 7.h),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(11.r),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7.r,
                      height: 7.r,
                      decoration: BoxDecoration(
                        color: _xtreamDirectMode
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF22C55E),
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 6.w),
                    Expanded(
                      child: Text(
                        _xtreamHostLabel.isNotEmpty
                            ? _xtreamHostLabel
                            : 'Xtream IPTV',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.5.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_xtreamMaxConnections != null) ...[
                      SizedBox(width: 6.w),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6.w,
                          vertical: 2.5.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(7.r),
                        ),
                        child: Text(
                          '${_xtreamActiveCons ?? 0}/$_xtreamMaxConnections conn',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    SizedBox(width: 6.w),
                    GestureDetector(
                      onTap: () => setState(() {
                        _xtreamShowForm = true;
                        _xtreamError = null;
                      }),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 7.w,
                          vertical: 3.5.h,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8.r),
                        ),
                        child: Text(
                          'Edit',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 9.5.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 6.h),
                Row(
                  children: [
                    // Quick Live TV / Movies switch
                    _buildCompactSwitchChip(
                      label: 'Live',
                      selected: !_xtreamIsVod,
                      onTap: () {
                        if (_xtreamIsVod && !_xtreamLoading) {
                          _connectXtream(overrideVod: false);
                        }
                      },
                    ),
                    SizedBox(width: 4.w),
                    _buildCompactSwitchChip(
                      label: 'Movies',
                      selected: _xtreamIsVod,
                      onTap: () {
                        if (!_xtreamIsVod && !_xtreamLoading) {
                          _connectXtream(overrideVod: true);
                        }
                      },
                    ),
                    const Spacer(),
                    // Quick VPS Relay / Direct (0 BW) switch
                    _buildCompactSwitchChip(
                      label: 'Relay',
                      selected: !_xtreamDirectMode,
                      onTap: () {
                        if (_xtreamDirectMode && !_xtreamLoading) {
                          _connectXtream(overrideDirect: false);
                        }
                      },
                    ),
                    SizedBox(width: 4.w),
                    _buildCompactSwitchChip(
                      label: 'Direct',
                      selected: _xtreamDirectMode,
                      accentColor: const Color(0xFF22C55E),
                      onTap: () {
                        if (!_xtreamDirectMode && !_xtreamLoading) {
                          _connectXtream(overrideDirect: true);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(14.w, 2.h, 14.w, 6.h),
          child: TextField(
            controller: _xtreamSearchController,
            textInputAction: TextInputAction.search,
            onChanged: _onXtreamSearchChanged,
            onSubmitted: (v) {
              _xtreamSearchDebounce?.cancel();
              if (v.trim().length >= 2) {
                _searchXtreamServer(v.trim());
              }
            },
            style: TextStyle(color: Colors.white, fontSize: 11.5.sp),
            decoration: InputDecoration(
              hintText:
                  'Search all ${_xtreamIsVod ? 'movies' : 'channels'} on server...',
              hintStyle: TextStyle(color: Colors.white38, fontSize: 11.sp),
              filled: true,
              fillColor: _card,
              isDense: true,
              prefixIcon: _xtreamSearchingServer
                  ? Padding(
                      padding: EdgeInsets.all(10.r),
                      child: SizedBox(
                        width: 14.r,
                        height: 14.r,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _cyan,
                        ),
                      ),
                    )
                  : Icon(
                      Icons.search_rounded,
                      color: Colors.white54,
                      size: 16.r,
                    ),
              suffixIcon: _xtreamQuery.isNotEmpty
                  ? GestureDetector(
                      onTap: () {
                        _xtreamSearchController.clear();
                        _onXtreamSearchChanged('');
                      },
                      child: Icon(
                        Icons.close_rounded,
                        color: Colors.white54,
                        size: 16.r,
                      ),
                    )
                  : null,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10.r),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (_xtreamCategories.isNotEmpty)
          SizedBox(
            height: 28.h,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: 14.w),
              scrollDirection: Axis.horizontal,
              itemCount: 1 + _xtreamCategories.length,
              separatorBuilder: (_, __) => SizedBox(width: 6.w),
              itemBuilder: (_, idx) {
                if (idx == 0) {
                  return GestureDetector(
                    onTap: _openXtreamCategoriesSheet,
                    child: Container(
                      padding:
                          EdgeInsets.symmetric(horizontal: 9.w, vertical: 5.h),
                      decoration: BoxDecoration(
                        color: _cyan.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(14.r),
                        border: Border.all(
                          color: _cyan.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.grid_view_rounded,
                              color: _cyan, size: 11.5.r),
                          SizedBox(width: 4.w),
                          Text(
                            'All (${_xtreamCategories.length})',
                            style: TextStyle(
                              color: _cyan,
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final cat = _xtreamCategories[idx - 1];
                final selected = _xtreamSearchResults == null &&
                    cat.id == _xtreamSelectedCategoryId;
                return GestureDetector(
                  onTap: () => _selectXtreamCategory(cat),
                  child: Container(
                    padding:
                        EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                    decoration: BoxDecoration(
                      color: selected ? _cyan.withValues(alpha: 0.22) : _card,
                      borderRadius: BorderRadius.circular(14.r),
                      border: Border.all(
                        color: selected ? _cyan : Colors.white12,
                      ),
                    ),
                    child: Text(
                      cat.name,
                      style: TextStyle(
                        color: selected ? _cyan : Colors.white70,
                        fontSize: 10.sp,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              },
            ),
          )
        else if (_xtreamGroups.length > 1)
          SizedBox(
            height: 28.h,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: 14.w),
              scrollDirection: Axis.horizontal,
              itemCount: _xtreamGroups.length,
              separatorBuilder: (_, __) => SizedBox(width: 6.w),
              itemBuilder: (_, idx) {
                final g = _xtreamGroups[idx];
                final selected = g == _xtreamSelectedGroup;
                return GestureDetector(
                  onTap: () {
                    _memXtreamSelectedGroup = g;
                    setState(() => _xtreamSelectedGroup = g);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                    decoration: BoxDecoration(
                      color: selected ? _cyan.withValues(alpha: 0.22) : _card,
                      borderRadius: BorderRadius.circular(14.r),
                      border: Border.all(
                        color: selected ? _cyan : Colors.white12,
                      ),
                    ),
                    child: Text(
                      g,
                      style: TextStyle(
                        color: selected ? _cyan : Colors.white70,
                        fontSize: 10.sp,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        if (_xtreamSearchResults != null)
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 5.h, 14.w, 1.h),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Found $_xtreamSearchTotalMatches match${_xtreamSearchTotalMatches == 1 ? '' : 'es'} across $_xtreamSearchTotalCatalog ${_xtreamIsVod ? 'movies' : 'channels'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _cyan,
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    _xtreamSearchController.clear();
                    _onXtreamSearchChanged('');
                  },
                  child: Text(
                    'Clear',
                    style: TextStyle(
                      color: Colors.white60,
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (_xtreamCategories.isNotEmpty && _xtreamTotalInCategory > 0)
          Padding(
            padding: EdgeInsets.fromLTRB(14.w, 5.h, 14.w, 1.h),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Showing ${_xtreamChannels.length} of $_xtreamTotalInCategory in $_xtreamSelectedGroup',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white54,
                  fontSize: 9.5.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        SizedBox(height: 5.h),
        Expanded(
          child: (_xtreamLoading || (_xtreamSearchingServer && _xtreamSearchResults == null))
              ? const Center(child: CircularProgressIndicator(color: _cyan))
              : _xtreamError != null
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24.w),
                        child: Text(
                          _xtreamError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: const Color(0xFFF87171),
                            fontSize: 11.5.sp,
                          ),
                        ),
                      ),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Text(
                            'No matching ${_xtreamIsVod ? 'movies' : 'channels'} found.',
                            style: TextStyle(
                              color: Colors.white54,
                              fontSize: 11.sp,
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(14.w, 4.h, 14.w, 16.h),
                          itemCount: filtered.length +
                              (_xtreamSearchResults == null && _xtreamHasMore
                                  ? 1
                                  : 0),
                          separatorBuilder: (_, __) => SizedBox(height: 6.h),
                          itemBuilder: (_, i) {
                            if (i == filtered.length) {
                              return GestureDetector(
                                onTap: _xtreamLoadingMore
                                    ? null
                                    : _loadMoreXtreamCategory,
                                child: Container(
                                  height: 36.h,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _card,
                                    borderRadius: BorderRadius.circular(10.r),
                                    border: Border.all(
                                      color: _cyan.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: _xtreamLoadingMore
                                      ? SizedBox(
                                          width: 16.r,
                                          height: 16.r,
                                          child: const CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: _cyan,
                                          ),
                                        )
                                      : Text(
                                          'Load more (${_xtreamChannels.length} / $_xtreamTotalInCategory)',
                                          style: TextStyle(
                                            color: _cyan,
                                            fontSize: 11.sp,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                ),
                              );
                            }
                            return _buildChannelTile(filtered[i]);
                          },
                        ),
        ),
      ],
    );
  }

  Widget _buildXtreamInput({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscureText = false,
    TextInputType? keyboardType,
    TextInputAction textInputAction = TextInputAction.next,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
    Widget? suffixIcon,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: TextStyle(color: Colors.white, fontSize: 11.5.sp),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Colors.white38, fontSize: 10.5.sp),
        filled: true,
        fillColor: _card,
        isDense: true,
        prefixIcon: Icon(icon, color: Colors.white54, size: 16.r),
        suffixIcon: suffixIcon != null
            ? Padding(
                padding: EdgeInsets.only(right: 10.w),
                child: suffixIcon,
              )
            : null,
        suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        contentPadding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 10.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11.r),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildXtreamModePill({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
    Color accentColor = _cyan,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 7.h),
        decoration: BoxDecoration(
          color: selected ? accentColor.withValues(alpha: 0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(8.r),
          border: Border.all(
            color: selected ? accentColor : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: selected ? accentColor : Colors.white54, size: 14.r),
            SizedBox(width: 5.w),
            Text(
              label,
              style: TextStyle(
                color: selected ? accentColor : Colors.white70,
                fontSize: 11.sp,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactSwitchChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Color accentColor = _cyan,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
        decoration: BoxDecoration(
          color: selected ? accentColor.withValues(alpha: 0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(8.r),
          border: Border.all(
            color: selected ? accentColor : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? accentColor : Colors.white60,
            fontSize: 9.5.sp,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildChannelTile(M3uChannelItem ch) {
    return GestureDetector(
      onTap: () => _playM3uChannel(ch),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 8.h),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(11.r),
        ),
        child: Row(
          children: [
            Container(
              width: 36.r,
              height: 36.r,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(8.r),
              ),
              clipBehavior: Clip.antiAlias,
              child: ch.logo.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: ch.logo,
                      fit: BoxFit.contain,
                      errorWidget: (_, __, ___) => Icon(
                        Icons.tv_rounded,
                        color: Colors.white38,
                        size: 18.r,
                      ),
                    )
                  : Icon(Icons.tv_rounded, color: Colors.white38, size: 18.r),
            ),
            SizedBox(width: 10.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    ch.group,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white54, fontSize: 9.5.sp),
                  ),
                ],
              ),
            ),
            Icon(Icons.play_arrow_rounded, color: _cyan, size: 22.r),
          ],
        ),
      ),
    );
  }
}

class _XtreamCategory {
  const _XtreamCategory({
    required this.id,
    required this.name,
  });

  final String id;
  final String name;

  factory _XtreamCategory.fromJson(Map<String, dynamic> json) {
    return _XtreamCategory(
      id: (json['id'] ?? json['category_id'] ?? '').toString().trim(),
      name: (json['name'] ?? json['category_name'] ?? '').toString().trim(),
    );
  }
}
