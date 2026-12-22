import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/utils/app_route_observer.dart';
import 'package:katsklub_flutter/widgets/profile_music_badge.dart';

/// Fakes the audioplayers platform side; the song is only "prepared" when the
/// test calls [finishLoading].
class _FakeAudio {
  _FakeAudio() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (call) async {
        calls.add(call.method);
        if (call.method == 'create') {
          final id = (call.arguments as Map)['playerId'] as String;
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$id'),
            MockStreamHandler.inline(
              onListen: (_, events) {
                _events = events;
              },
            ),
          );
        }
        return null;
      },
    );
  }

  final List<String> calls = [];
  MockStreamHandlerEventSink? _events;

  void finishLoading() =>
      _events!.success({'event': 'audio.onPrepared', 'value': true});
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    // Stream cancellations and the global audio scope complete outside the
    // fake-async zone, so give the real event loop a turn as well.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Waits for the platform call itself so a slow machine cannot fail the test.
Future<void> _waitForCall(
  WidgetTester tester,
  _FakeAudio audio,
  String method,
) async {
  for (var i = 0; i < 50 && !audio.calls.contains(method); i++) {
    await _settle(tester);
  }
  expect(audio.calls, contains(method));
}

Future<GlobalKey<NavigatorState>> _pumpBadge(
  WidgetTester tester,
  _FakeAudio audio,
) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(360, 690),
      child: MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [appRouteObserver],
        home: Scaffold(
          body: ProfileMusicBadge(
            user: User.fromJson({
              'id': '1',
              'username': 'alice',
              'profileMusicUrl': 'https://example.test/song.mp3',
              'profileMusicTitle': 'Song',
            }),
          ),
        ),
      ),
    ),
  );
  await _waitForCall(tester, audio, 'setSourceUrl');
  return navigator;
}

/// Lets the disposed player stop its own position ticker before the test ends.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _settle(tester);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _FakeAudio();
    await AudioPlayer.global.ensureInitialized();
  });

  testWidgets('autoplays when the profile is still open', (tester) async {
    final audio = _FakeAudio();
    await _pumpBadge(tester, audio);
    expect(audio.calls, isNot(contains('resume')));

    audio.finishLoading();
    await _waitForCall(tester, audio, 'resume');
    await _unmount(tester);
  });

  testWidgets('stays silent if the user left while the song was loading',
      (tester) async {
    final audio = _FakeAudio();
    final navigator = await _pumpBadge(tester, audio);
    unawaited(navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    ));
    await _settle(tester);

    audio.finishLoading();
    await _settle(tester);
    expect(audio.calls, isNot(contains('resume')));

    navigator.currentState!.pop();
    await _waitForCall(tester, audio, 'resume');
    await _unmount(tester);
  });
}
