import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'auth_service.dart';

class AnimeSearchItem {
  final String id;
  final String title;
  final String poster;
  final String subCount;
  final String dubCount;
  final String mediaType;
  final String duration;

  const AnimeSearchItem({
    required this.id,
    required this.title,
    this.poster = '',
    this.subCount = '',
    this.dubCount = '',
    this.mediaType = '',
    this.duration = '',
  });

  factory AnimeSearchItem.fromJson(Map<String, dynamic> json) {
    return AnimeSearchItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Anime').toString(),
      poster: (json['poster'] ?? '').toString(),
      subCount: (json['subCount'] ?? '').toString(),
      dubCount: (json['dubCount'] ?? '').toString(),
      mediaType: (json['mediaType'] ?? '').toString(),
      duration: (json['duration'] ?? '').toString(),
    );
  }
}

class AnimeEpisodeItem {
  final int num;
  final String id;
  final String title;
  final bool isFiller;

  const AnimeEpisodeItem({
    required this.num,
    required this.id,
    required this.title,
    this.isFiller = false,
  });

  factory AnimeEpisodeItem.fromJson(Map<String, dynamic> json) {
    final parsedNum = (json['num'] is int)
        ? json['num'] as int
        : int.tryParse((json['num'] ?? '1').toString()) ?? 1;
    return AnimeEpisodeItem(
      num: parsedNum,
      id: (json['id'] ?? parsedNum).toString(),
      title: (json['title'] ?? 'Episode $parsedNum').toString(),
      isFiller: json['isFiller'] == true,
    );
  }
}

class AnimeSubtitleTrack {
  final String label;
  final String lang;
  final String url;
  final List<String> fallbackUrls;
  final bool isDefault;

  const AnimeSubtitleTrack({
    required this.label,
    required this.lang,
    required this.url,
    this.fallbackUrls = const [],
    this.isDefault = false,
  });

  factory AnimeSubtitleTrack.fromJson(Map<String, dynamic> json) {
    final rawFallbacks = json['fallbackUrls'];
    final fallbacks = rawFallbacks is List
        ? rawFallbacks
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    return AnimeSubtitleTrack(
      label: (json['label'] ?? 'English').toString(),
      lang: (json['lang'] ?? 'en').toString(),
      url: (json['url'] ?? '').toString(),
      fallbackUrls: fallbacks,
      isDefault: json['isDefault'] == true,
    );
  }
}

class AnimeResolvedStream {
  final int episode;
  final String episodeTitle;
  final String type; // 'sub' | 'dub'
  final String server;
  final String embedUrl;
  final String m3u8;
  final List<String> fallbackUrls;
  final Map<String, String> headers;
  final String poster;
  final List<AnimeSubtitleTrack> subtitles;

  const AnimeResolvedStream({
    required this.episode,
    required this.episodeTitle,
    required this.type,
    required this.server,
    required this.embedUrl,
    required this.m3u8,
    this.fallbackUrls = const [],
    this.headers = const {},
    this.poster = '',
    this.subtitles = const [],
  });

  String get primarySubtitleUrl {
    if (subtitles.isEmpty) return '';
    final englishDefault = subtitles.where(
      (s) => s.isDefault && s.url.isNotEmpty,
    );
    if (englishDefault.isNotEmpty) return englishDefault.first.url;
    final english = subtitles.where(
      (s) =>
          s.url.isNotEmpty &&
          (s.lang.toLowerCase().startsWith('en') ||
              s.label.toLowerCase().contains('english')),
    );
    if (english.isNotEmpty) return english.first.url;
    return subtitles.firstWhere(
      (s) => s.url.isNotEmpty,
      orElse: () => subtitles.first,
    ).url;
  }

  factory AnimeResolvedStream.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null && v.toString().trim().isNotEmpty) {
          headers[k.toString()] = v.toString();
        }
      });
    }
    final rawFallbacks = json['fallbackUrls'];
    final fallbacks = rawFallbacks is List
        ? rawFallbacks
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final rawSubs = json['subtitles'];
    final subs = rawSubs is List
        ? rawSubs
            .whereType<Map>()
            .map((e) => AnimeSubtitleTrack.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <AnimeSubtitleTrack>[];

    return AnimeResolvedStream(
      episode: (json['episode'] is int)
          ? json['episode'] as int
          : int.tryParse((json['episode'] ?? '1').toString()) ?? 1,
      episodeTitle: (json['episodeTitle'] ?? '').toString(),
      type: (json['type'] ?? 'sub').toString(),
      server: (json['server'] ?? '').toString(),
      embedUrl: (json['embedUrl'] ?? '').toString(),
      m3u8: (json['m3u8'] ?? '').toString(),
      fallbackUrls: fallbacks,
      headers: headers,
      poster: (json['poster'] ?? '').toString(),
      subtitles: subs,
    );
  }
}

class AnimeService {
  static final AnimeService _instance = AnimeService._internal();
  factory AnimeService() => _instance;
  AnimeService._internal();

  Future<Map<String, String>> _authHeaders() async {
    final token = await AuthService().getToken();
    return {
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<List<AnimeSearchItem>> getTrending() async {
    final resp = await http
        .get(ApiConfig.uri('/api/anime/trending'), headers: await _authHeaders())
        .timeout(const Duration(seconds: 18));
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, 'Failed to load trending anime'));
    }
    final data = jsonDecode(resp.body);
    final list = (data is Map ? data['results'] : null) as List? ?? const [];
    return list
        .whereType<Map>()
        .map((e) => AnimeSearchItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<AnimeSearchItem>> searchAnime(String query) async {
    final q = query.trim();
    if (q.isEmpty) return getTrending();
    final resp = await http
        .get(
          ApiConfig.uri('/api/anime/search?q=${Uri.encodeQueryComponent(q)}'),
          headers: await _authHeaders(),
        )
        .timeout(const Duration(seconds: 18));
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, 'Anime search failed'));
    }
    final data = jsonDecode(resp.body);
    final list = (data is Map ? data['results'] : null) as List? ?? const [];
    return list
        .whereType<Map>()
        .map((e) => AnimeSearchItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<AnimeEpisodeItem>> getEpisodes(String animeId) async {
    final resp = await http
        .get(
          ApiConfig.uri('/api/anime/${Uri.encodeComponent(animeId)}/episodes'),
          headers: await _authHeaders(),
        )
        .timeout(const Duration(seconds: 18));
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, 'Failed to load episodes'));
    }
    final data = jsonDecode(resp.body);
    final list = (data is Map ? data['episodes'] : null) as List? ?? const [];
    return list
        .whereType<Map>()
        .map((e) => AnimeEpisodeItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<AnimeResolvedStream> resolveStream(
    String animeId, {
    required int episode,
    String type = 'sub',
    String? server,
  }) async {
    final params = <String, String>{
      'ep': episode.toString(),
      'type': type == 'dub' ? 'dub' : 'sub',
      if (server != null && server.trim().isNotEmpty) 'server': server.trim(),
    };
    final qs = Uri(queryParameters: params).query;
    final resp = await http
        .get(
          ApiConfig.uri('/api/anime/${Uri.encodeComponent(animeId)}/stream?$qs'),
          headers: await _authHeaders(),
        )
        .timeout(const Duration(seconds: 22));
    if (resp.statusCode != 200) {
      throw Exception(_extractError(resp.body, 'Failed to resolve episode stream'));
    }
    final data = jsonDecode(resp.body);
    if (data is! Map) {
      throw Exception('Invalid anime stream response');
    }
    return AnimeResolvedStream.fromJson(Map<String, dynamic>.from(data));
  }

  String _extractError(String body, String fallback) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {}
    return fallback;
  }
}
