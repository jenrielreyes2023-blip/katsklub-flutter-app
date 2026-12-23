class ApiConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://katsklub.co.uk',
  );

  static String get baseUrl => apiBaseUrl;
  static const String framesPath = '/api/frames';
  static const String bubbleSkinsPath = '/api/bubble-skins';
  static const String effectsPath = '/api/effects';

  static const String loginPath = '/api/auth/login';
  static const String logoutPath = '/api/auth/logout';
  static const String mePath = '/api/me';
  static const String feedPath = '/api/feed';
  static const String storiesPath = '/api/stories';
  static const String notificationsUnreadCountPath =
      '/api/notifications/unread-count';
  static const String playlistsPath = '/api/playlists';
  static const String musicLibrarySearchPath = '/api/music-library/search';
  static const String voiceRoomMusicTracksPath = '/api/voice-rooms/music/tracks';
  static const String youtubeBasePath = '/api/youtube';

  static String youtubeSearchPath(String query) =>
      '/api/youtube/search?q=${Uri.encodeQueryComponent(query)}';
  static String youtubeInfoPath(String videoId) =>
      '/api/youtube/info/${Uri.encodeComponent(videoId)}';
  static String youtubeStreamPath(String videoId) =>
      '/api/youtube/stream/${Uri.encodeComponent(videoId)}';
  static String youtubeAudioPath(String videoId) =>
      '/api/youtube/audio/${Uri.encodeComponent(videoId)}';

  static String playlistPath(int playlistId) => '/api/playlists/$playlistId';

  static String playlistTrackUploadPath(int playlistId) =>
      '/api/playlists/$playlistId/tracks/upload-audio';

  static String playlistTrackFromLibraryPath(int playlistId) =>
      '/api/playlists/$playlistId/tracks/from-library';

  static String playlistTrackPath(int playlistId, int trackId) =>
      '/api/playlists/$playlistId/tracks/$trackId';

  static String playlistReorderPath(int playlistId) =>
      '/api/playlists/$playlistId/tracks/reorder';

  static String userPlaylistsPath(String username) =>
      '/api/users/$username/playlists';

  static Uri uri(String path) {
    return Uri.parse('$apiBaseUrl$path');
  }

  static String _migrateLegacyHost(String url) {
    if (!url.contains('katsklub.top')) return url;
    return url
        .replaceAll('media.katsklub.top', 'media.katsklub.co.uk')
        .replaceAll('cdn.katsklub.top/effects/', 'media.katsklub.co.uk/effects/')
        .replaceAll('cdn.katsklub.top', 'cdn.katsklub.co.uk')
        .replaceAll('https://katsklub.top', 'https://katsklub.co.uk')
        .replaceAll('http://katsklub.top', 'https://katsklub.co.uk');
  }

  static String assetUrl(String value) {
    final url = _migrateLegacyHost(value.trim());
    if (url.isEmpty || url.startsWith('data:')) {
      return url;
    }

    if (url.startsWith('http://') || url.startsWith('https://')) {
      final assetUri = Uri.tryParse(url);
      final apiUri = Uri.tryParse(apiBaseUrl);
      if (assetUri == null || apiUri == null) {
        return url;
      }

      // Fast Direct CDN access: Cloudflare R2 and Bunny CDN have global caching
      // and do not need to be proxied through the Node.js backend.
      final host = assetUri.host.toLowerCase();
      if (host.contains('media.katsklub.co.uk') ||
          host.contains('cdn.katsklub.co.uk') ||
          host.contains('bunnycdn.com') ||
          host.contains('.r2.dev') ||
          host.contains('r2.cloudflarestorage.com')) {
        return url;
      }

      final sameOrigin = assetUri.scheme == apiUri.scheme &&
          assetUri.host == apiUri.host &&
          _normalizedPort(assetUri) == _normalizedPort(apiUri);

      if (sameOrigin) {
        return url;
      }

      final encodedUrl = Uri.encodeQueryComponent(url);
      return '$apiBaseUrl/api/proxy-media?url=$encodedUrl';
    }

    if (url.startsWith('/')) {
      return '$apiBaseUrl$url';
    }

    return '$apiBaseUrl/$url';
  }

  /// Picture for a video sent in a chat, made by the backend.
  static String videoThumbUrl(String videoUrl) =>
      '$apiBaseUrl/api/video-thumb?url='
      '${Uri.encodeQueryComponent(_migrateLegacyHost(videoUrl.trim()))}';

  static int _normalizedPort(Uri uri) {
    if (uri.hasPort) {
      return uri.port;
    }

    return uri.scheme == 'https' ? 443 : 80;
  }

  static String postcardUrl(String fileName) {
    final name = fileName.split('/').last.trim();
    return 'https://raw.githubusercontent.com/jenrielreyes2023-blip/katsklub-flutter-app/main/deploy_postcards/$name';
  }

  /// Public base URL of the R2 bucket (R2_PUBLIC_URL in the backend .env).
  static const String r2PublicUrl =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev';

  /// Legacy bundled avatar frames are served from R2 under legacy-frames/.
  static String legacyFrameUrl(String fileName) {
    final name = fileName.split('/').last.trim();
    return '$r2PublicUrl/legacy-frames/${Uri.encodeComponent(name)}';
  }

  /// Resolves an avatar frame to a Cloudflare R2 CDN URL or local asset path.
  static String frameUrl(String value) {
    final url = _migrateLegacyHost(value.trim());
    if (url.isEmpty || url == 'none') return '';
    if (url.startsWith('assets/frames/')) return legacyFrameUrl(url);
    if (url.startsWith('assets/')) return url;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return Uri.encodeFull(url);
    }
    if (url.startsWith('/')) {
      return 'https://media.katsklub.co.uk${Uri.encodeFull(url)}';
    }
    return 'https://media.katsklub.co.uk/frames/${Uri.encodeComponent(url)}';
  }
}
