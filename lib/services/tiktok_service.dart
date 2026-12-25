import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

class TikTokVideo {
  const TikTokVideo({
    required this.id,
    required this.url,
    required this.embedUrl,
    required this.authorHandle,
    required this.authorName,
    required this.caption,
    required this.views,
    required this.likes,
    required this.comments,
    required this.shares,
    required this.durationSeconds,
    required this.postedAt,
    required this.thumbnailUrl,
    required this.sourceQuery,
    required this.topic,
  });

  final String id;
  final String url;
  final String embedUrl;
  final String authorHandle;
  final String authorName;
  final String caption;
  final int views;
  final int likes;
  final int comments;
  final int shares;
  final int durationSeconds;
  final DateTime? postedAt;
  final String thumbnailUrl;
  final String sourceQuery;
  final String topic;

  String get displayHandle {
    final handle = authorHandle.trim().replaceFirst(RegExp(r'^@'), '');
    return handle.isEmpty ? 'tiktok' : handle;
  }

  Uri get playerUri {
    final base = embedUrl.trim().isNotEmpty
        ? embedUrl.trim()
        : 'https://www.tiktok.com/player/v1/$id';
    final uri = Uri.parse(base);
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      'embed_from': 'oembed',
      'controls': '0',
      'progress_bar': '0',
      'play_button': '0',
      'volume_control': '0',
      'fullscreen_button': '0',
      'timestamp': '0',
      'loop': '1',
      'autoplay': '1',
      'music_info': '0',
      'description': '0',
      'closed_caption': '0',
      'rel': '0',
      'force_muted': '0',
    });
  }

  factory TikTokVideo.fromJson(Map<String, dynamic> json) {
    final author = json['author'];
    final authorMap = author is Map
        ? author.map((key, value) => MapEntry(key.toString(), value))
        : const <String, dynamic>{};
    return TikTokVideo(
      id: _readString(json['id'] ?? json['videoId'] ?? json['video_id']),
      url: _readString(json['url']),
      embedUrl: _readString(json['embedUrl'] ?? json['embed_url']),
      authorHandle: _readString(
        authorMap['handle'] ?? authorMap['username'] ?? json['authorHandle'],
      ),
      authorName: _readString(
        authorMap['displayName'] ?? authorMap['name'] ?? json['authorName'],
      ),
      caption: _readString(json['caption'] ?? json['text']),
      views: _readInt(json['views']),
      likes: _readInt(json['likes']),
      comments: _readInt(json['comments']),
      shares: _readInt(json['shares']),
      durationSeconds:
          _readInt(json['durationSeconds'] ?? json['duration_seconds']),
      postedAt: DateTime.tryParse(_readString(json['postedAt'])),
      thumbnailUrl: _readString(json['thumbnailUrl'] ?? json['thumbnail_url']),
      sourceQuery: _readString(json['sourceQuery'] ?? json['source_query']),
      topic: _readString(json['topic']),
    );
  }

  static String _readString(dynamic value) => value?.toString().trim() ?? '';

  static int _readInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value?.toString().replaceAll(',', '') ?? '') ?? 0;
  }
}

class TikTokPage {
  const TikTokPage({
    required this.videos,
    required this.nextCursor,
    required this.hasMore,
    required this.source,
    required this.totalCached,
    this.allSeen = false,
  });

  final List<TikTokVideo> videos;
  final String? nextCursor;
  final bool hasMore;
  final String source;
  final int totalCached;
  final bool allSeen;

  factory TikTokPage.fromJson(Map<String, dynamic> json) {
    final rawVideos = json['videos'];
    final videos = <TikTokVideo>[];
    if (rawVideos is List) {
      for (final item in rawVideos) {
        if (item is Map) {
          final video = TikTokVideo.fromJson(
            item.map((key, value) => MapEntry(key.toString(), value)),
          );
          if (video.id.isNotEmpty) videos.add(video);
        }
      }
    }
    final cursor = json['nextCursor']?.toString().trim();
    return TikTokPage(
      videos: videos,
      nextCursor: cursor == null || cursor.isEmpty ? null : cursor,
      hasMore: json['hasMore'] == true,
      source: json['source']?.toString() ?? 'cache',
      totalCached: TikTokVideo._readInt(
        json['totalCached'] ?? json['totalVideos'],
      ),
      allSeen: json['allSeen'] == true,
    );
  }
}

class TikTokAdminStatus {
  const TikTokAdminStatus({
    required this.configured,
    required this.source,
    required this.totalVideos,
    required this.lastFetchedAt,
    required this.message,
    required this.balance,
    required this.currency,
  });

  final bool configured;
  final String source;
  final int totalVideos;
  final DateTime? lastFetchedAt;
  final String message;
  final double? balance;
  final String currency;

  factory TikTokAdminStatus.fromJson(Map<String, dynamic> json) {
    final rawBalance = json['balance'];
    return TikTokAdminStatus(
      configured: json['configured'] == true,
      source: json['source']?.toString() ?? '',
      totalVideos: TikTokVideo._readInt(
        json['totalVideos'] ?? json['totalCached'],
      ),
      lastFetchedAt: DateTime.tryParse(json['lastFetchedAt']?.toString() ?? ''),
      message: json['message']?.toString() ?? '',
      balance: rawBalance is num
          ? rawBalance.toDouble()
          : double.tryParse(rawBalance?.toString() ?? ''),
      currency: json['currency']?.toString() ?? 'USD',
    );
  }
}

class TikTokServiceException implements Exception {
  const TikTokServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class TikTokService {
  TikTokService({AuthService? authService, http.Client? client})
      : _authService = authService ?? AuthService(),
        _client = client;

  final AuthService _authService;
  final http.Client? _client;

  Future<TikTokPage> loadFeed({
    String topic = 'trending',
    String? cursor,
    int limit = 10,
  }) async {
    final data = await _request(
      '/api/tiktok/feed',
      query: {
        'topic': topic,
        'limit': limit.clamp(1, 20).toString(),
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return TikTokPage.fromJson(data);
  }

  Future<TikTokPage> search({
    required String query,
    String? cursor,
    int limit = 20,
  }) async {
    final data = await _request(
      '/api/tiktok/search',
      query: {
        'q': query.trim(),
        'limit': limit.clamp(1, 20).toString(),
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return TikTokPage.fromJson(data);
  }

  Future<int> markSeen(String videoId) async {
    final data = await _request(
      '/api/tiktok/seen',
      method: 'POST',
      body: {'videoId': videoId},
    );
    return TikTokVideo._readInt(data['seenCount']);
  }

  Future<void> markUnavailable(String videoId) async {
    await _request(
      '/api/tiktok/unavailable',
      method: 'POST',
      body: {'videoId': videoId},
    );
  }

  Future<int> resetSeen() async {
    final data = await _request('/api/tiktok/seen', method: 'DELETE');
    return TikTokVideo._readInt(data['reset']);
  }

  Future<TikTokAdminStatus> adminStatus({String? token}) async {
    final data = await _request('/api/admin/tiktok/config', token: token);
    return TikTokAdminStatus.fromJson(data);
  }

  Future<TikTokAdminStatus> saveAdminKey(String apiKey, {String? token}) async {
    final data = await _request(
      '/api/admin/tiktok/config',
      method: 'POST',
      token: token,
      body: {'apiKey': apiKey.trim()},
    );
    return TikTokAdminStatus.fromJson(data);
  }

  Future<TikTokAdminStatus> testAdminKey({String? token}) async {
    final data = await _request(
      '/api/admin/tiktok/test',
      method: 'POST',
      token: token,
      body: const {},
    );
    return TikTokAdminStatus.fromJson(data);
  }

  Future<TikTokAdminStatus> refreshAdmin({String? token}) async {
    final data = await _request(
      '/api/admin/tiktok/refresh',
      method: 'POST',
      token: token,
      body: const {'topic': 'trending'},
    );
    return TikTokAdminStatus.fromJson(data);
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    String method = 'GET',
    Map<String, String>? query,
    Map<String, dynamic>? body,
    String? token,
  }) async {
    final authToken = token?.trim().isNotEmpty == true
        ? token!.trim()
        : await _authService.getToken();
    if (authToken == null || authToken.isEmpty) {
      throw const TikTokServiceException('Please sign in again.');
    }

    final uri = Uri.parse('${ApiConfig.apiBaseUrl}$path')
        .replace(queryParameters: query);
    final headers = {
      'Accept': 'application/json',
      'Authorization': 'Bearer $authToken',
      if (body != null) 'Content-Type': 'application/json',
    };

    late final http.Response response;
    try {
      final client = _client;
      if (method == 'DELETE') {
        response = client == null
            ? await http.delete(uri, headers: headers).timeout(
                  const Duration(seconds: 45),
                )
            : await client.delete(uri, headers: headers).timeout(
                  const Duration(seconds: 45),
                );
      } else if (method == 'POST') {
        response = client == null
            ? await http
                .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
                .timeout(const Duration(seconds: 45))
            : await client
                .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
                .timeout(const Duration(seconds: 45));
      } else {
        response = client == null
            ? await http.get(uri, headers: headers).timeout(
                  const Duration(seconds: 45),
                )
            : await client.get(uri, headers: headers).timeout(
                  const Duration(seconds: 45),
                );
      }
    } catch (_) {
      throw const TikTokServiceException(
        'Could not reach Katsklub. Check your connection and try again.',
      );
    }

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        data = decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {}

    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['ok'] == false) {
      final error = data['error']?.toString().trim();
      throw TikTokServiceException(
        error == null || error.isEmpty
            ? 'TikTok request failed (${response.statusCode}).'
            : error,
      );
    }
    return data;
  }
}
