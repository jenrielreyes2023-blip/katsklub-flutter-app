import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:katsklub_flutter/services/remote_audio_cache_manager.dart';

class _CountingHttpClient extends http.BaseClient {
  _CountingHttpClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;
  int requestCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requestCount++;
    return handler(request);
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('katsklub_audio_cache_test_');
  });

  tearDown(() async {
    if (tempRoot.existsSync()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('downloads once on first play and serves local file with zero requests on second play', () async {
    final payload = Uint8List.fromList(List<int>.generate(20 * 1024, (i) => i % 251));
    int totalRequests = 0;

    final manager = RemoteAudioCacheManager(
      cacheDirProvider: () async => tempRoot,
      httpClientFactory: () => _CountingHttpClient((req) async {
        totalRequests++;
        return http.StreamedResponse(
          Stream<List<int>>.value(payload),
          200,
          contentLength: payload.length,
          headers: {'content-type': 'audio/mp4'},
        );
      }),
    );

    const r2Url =
        "https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/music/AD%C3%89LA%20-%20Ain't%20In%20LA%20%5BnyNm-dVBMoo%5D.m4a";

    // First play: downloads from R2
    final firstPath = await manager.getOrDownload(
      trackId: 'yt_nyNm-dVBMoo',
      url: r2Url,
    );
    expect(firstPath, isNotNull);
    expect(File(firstPath!).existsSync(), isTrue);
    expect(File(firstPath).lengthSync(), equals(payload.length));
    expect(totalRequests, equals(1));

    // Second play: hits local disk cache, zero network requests
    final secondPath = await manager.getOrDownload(
      trackId: 'yt_nyNm-dVBMoo',
      url: r2Url,
    );
    expect(secondPath, equals(firstPath));
    expect(totalRequests, equals(1));
  });

  test('legacy COS URLs with changing presigned query params share one stable cache key', () async {
    final payload = Uint8List.fromList(List<int>.filled(16 * 1024, 7));
    int totalRequests = 0;

    final manager = RemoteAudioCacheManager(
      cacheDirProvider: () async => tempRoot,
      httpClientFactory: () => _CountingHttpClient((req) async {
        totalRequests++;
        return http.StreamedResponse(
          Stream<List<int>>.value(payload),
          200,
          contentLength: payload.length,
          headers: {'content-type': 'audio/mp4'},
        );
      }),
    );

    const cosUrl1 =
        'https://katsklub-1474159566.cos.ap-singapore.myqcloud.com/music/General/Britney%20Spears%20-%20Lucky.m4a?X-Amz-Signature=aaa111&X-Amz-Date=20261213T000000Z';
    const cosUrl2 =
        'https://katsklub-1474159566.cos.ap-singapore.myqcloud.com/music/General/Britney%20Spears%20-%20Lucky.m4a?X-Amz-Signature=bbb222&X-Amz-Date=20261214T000000Z';

    final p1 = await manager.getOrDownload(trackId: '', url: cosUrl1);
    final p2 = await manager.getOrDownload(trackId: '', url: cosUrl2);
    expect(p1, isNotNull);
    expect(p2, equals(p1));
    expect(totalRequests, equals(1));
  });

  test('evicts oldest cached files first when exceeding maxCacheBytes', () async {
    final payload = Uint8List.fromList(List<int>.filled(15 * 1024, 42));

    final manager = RemoteAudioCacheManager(
      cacheDirProvider: () async => tempRoot,
      maxCacheBytes: 35 * 1024, // fits 2 files (30KB), 3rd triggers eviction of oldest
      httpClientFactory: () => _CountingHttpClient((req) async {
        return http.StreamedResponse(
          Stream<List<int>>.value(payload),
          200,
          contentLength: payload.length,
          headers: {'content-type': 'audio/mp4'},
        );
      }),
    );

    final p1 = await manager.getOrDownload(
      trackId: 'track_1',
      url: 'https://example.r2.dev/music/song1.m4a',
    );
    await File(p1!).setLastModified(DateTime(2026, 1, 1));

    final p2 = await manager.getOrDownload(
      trackId: 'track_2',
      url: 'https://example.r2.dev/music/song2.m4a',
    );
    await File(p2!).setLastModified(DateTime(2026, 1, 2));

    final p3 = await manager.getOrDownload(
      trackId: 'track_3',
      url: 'https://example.r2.dev/music/song3.m4a',
    );

    expect(p3, isNotNull);
    expect(File(p1).existsSync(), isFalse); // oldest evicted
    expect(File(p2).existsSync(), isTrue);
    expect(File(p3!).existsSync(), isTrue);
  });

  test('returns null cleanly on download failure so caller falls back to streaming', () async {
    final manager = RemoteAudioCacheManager(
      cacheDirProvider: () async => tempRoot,
      httpClientFactory: () => _CountingHttpClient((req) async {
        return http.StreamedResponse(const Stream<List<int>>.empty(), 503);
      }),
    );

    final res = await manager.getOrDownload(
      trackId: 'yt_fail1234567',
      url: 'https://example.r2.dev/music/broken.m4a',
    );
    expect(res, isNull);

    final cacheDir = Directory('${tempRoot.path}/${RemoteAudioCacheManager.cacheSubdirName}');
    if (cacheDir.existsSync()) {
      expect(cacheDir.listSync(), isEmpty);
    }
  });
}
