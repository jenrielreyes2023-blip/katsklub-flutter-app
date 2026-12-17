class VoiceRoomVideoState {
  final bool isActive;
  final String sourceType; // 'youtube' | 'anime' | 'hls' | 'mp4' | 'm3u_channel'
  final String url;
  final String title;
  final String thumbnailUrl;
  final String youtubeId;
  final String subtitleUrl;
  final String embedUrl;
  final List<String> fallbackUrls;
  final bool isLive;
  final bool isPlaying;
  final int positionMs;
  final int durationMs;
  final DateTime? syncedAt;
  final Map<String, String> headers;
  final int? startedByUserId;
  final String startedByName;
  final bool startedByStaff;

  const VoiceRoomVideoState({
    this.isActive = false,
    this.sourceType = '',
    this.url = '',
    this.title = '',
    this.thumbnailUrl = '',
    this.youtubeId = '',
    this.subtitleUrl = '',
    this.embedUrl = '',
    this.fallbackUrls = const [],
    this.isLive = false,
    this.isPlaying = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.syncedAt,
    this.headers = const {},
    this.startedByUserId,
    this.startedByName = '',
    this.startedByStaff = false,
  });

  static const VoiceRoomVideoState empty = VoiceRoomVideoState();

  bool get isYoutube => sourceType == 'youtube' && youtubeId.isNotEmpty;
  bool get isAnime => sourceType == 'anime';

  /// Unique key identifying the currently loaded media stream.
  String get mediaKey => isYoutube
      ? 'yt:$youtubeId'
      : '$sourceType:${url.isNotEmpty ? url : embedUrl}';

  /// Estimated live playback position accounting for elapsed time since server sync.
  int get livePositionMs {
    if (!isActive || isLive) return 0;
    int pos = positionMs;
    if (isPlaying && syncedAt != null) {
      final elapsed = DateTime.now().difference(syncedAt!).inMilliseconds;
      if (elapsed > 0) pos += elapsed;
      if (durationMs > 0 && pos > durationMs) pos = durationMs;
    }
    return pos < 0 ? 0 : pos;
  }

  factory VoiceRoomVideoState.fromJson(Map<String, dynamic> json) {
    final isActive = json['isActive'] == true;
    if (!isActive) return VoiceRoomVideoState.empty;

    final rawHeaders = json['headers'];
    final parsedHeaders = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null && v.toString().trim().isNotEmpty) {
          parsedHeaders[k.toString()] = v.toString();
        }
      });
    }

    final rawFallbacks = json['fallbackUrls'];
    final parsedFallbacks = rawFallbacks is List
        ? rawFallbacks
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    return VoiceRoomVideoState(
      isActive: true,
      sourceType: (json['sourceType'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      thumbnailUrl: (json['thumbnailUrl'] ?? '').toString(),
      youtubeId: (json['youtubeId'] ?? '').toString(),
      subtitleUrl: (json['subtitleUrl'] ?? '').toString(),
      embedUrl: (json['embedUrl'] ?? '').toString(),
      fallbackUrls: parsedFallbacks,
      isLive: json['isLive'] == true,
      isPlaying: json['isPlaying'] == true,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      syncedAt: DateTime.now(),
      headers: parsedHeaders,
      startedByUserId: (json['startedByUserId'] as num?)?.toInt(),
      startedByName: (json['startedByName'] ?? '').toString(),
      startedByStaff: json['startedByStaff'] == true,
    );
  }
}

class M3uChannelItem {
  final String name;
  final String url;
  final String logo;
  final String group;
  final String sourceType;
  final bool isLive;
  final Map<String, String> headers;
  final bool allowDirect;

  const M3uChannelItem({
    required this.name,
    required this.url,
    this.logo = '',
    this.group = 'General',
    this.sourceType = 'm3u_channel',
    this.isLive = true,
    this.headers = const {},
    this.allowDirect = false,
  });

  factory M3uChannelItem.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    final parsedHeaders = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null && v.toString().trim().isNotEmpty) {
          parsedHeaders[k.toString()] = v.toString();
        }
      });
    }
    return M3uChannelItem(
      name: (json['name'] ?? 'Live Channel').toString(),
      url: (json['url'] ?? '').toString(),
      logo: (json['logo'] ?? '').toString(),
      group: (json['group'] ?? 'General').toString(),
      sourceType: (json['sourceType'] ?? 'm3u_channel').toString(),
      isLive: json['isLive'] != false,
      headers: parsedHeaders,
      allowDirect: json['allowDirect'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        'logo': logo,
        'group': group,
        'sourceType': sourceType,
        'isLive': isLive,
        'headers': headers,
        'allowDirect': allowDirect,
      };
}
