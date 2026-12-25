import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/services/tiktok_service.dart';

void main() {
  test('parses TikTok video and forces safe player parameters', () {
    final video = TikTokVideo.fromJson({
      'id': '123',
      'url': 'https://www.tiktok.com/@creator/video/123',
      'embedUrl': 'https://www.tiktok.com/player/v1/123?autoplay=0',
      'author': {'handle': '@creator', 'displayName': 'Creator'},
      'caption': 'Pasko na',
      'views': '1,234',
      'likes': 56,
      'comments': 7,
      'shares': 8,
      'durationSeconds': 30,
      'thumbnailUrl': 'https://example.com/thumb.jpg',
    });

    expect(video.displayHandle, 'creator');
    expect(video.views, 1234);
    expect(video.playerUri.queryParameters['autoplay'], '1');
    expect(video.playerUri.queryParameters['fullscreen_button'], '0');
    expect(video.playerUri.queryParameters['force_muted'], '0');
    expect(video.playerUri.queryParameters['description'], '0');
    expect(video.playerUri.queryParameters['controls'], '0');
    expect(video.playerUri.queryParameters['progress_bar'], '0');
    expect(video.playerUri.queryParameters['timestamp'], '0');
    expect(video.playerUri.queryParameters['music_info'], '0');
  });

  test('parses page cursor and admin status without a key', () {
    final page = TikTokPage.fromJson({
      'videos': [
        {
          'id': '1',
          'author': {'handle': 'one'}
        },
        {
          'id': '',
          'author': {'handle': 'bad'}
        },
      ],
      'nextCursor': 'abc',
      'hasMore': true,
      'source': 'cache',
      'totalCached': 59,
      'allSeen': true,
    });
    expect(page.videos, hasLength(1));
    expect(page.nextCursor, 'abc');
    expect(page.totalCached, 59);
    expect(page.allSeen, isTrue);

    final status = TikTokAdminStatus.fromJson({
      'configured': true,
      'source': 'admin',
      'totalVideos': 59,
      'balance': 1,
      'currency': 'USD',
    });
    expect(status.configured, isTrue);
    expect(status.balance, 1.0);
  });
}
