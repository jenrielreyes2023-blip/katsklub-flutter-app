import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:katsklub_flutter/widgets/remote_themed_icon.dart';
import 'package:katsklub_flutter/widgets/scroll_aware_animated_banner.dart';
import 'package:katsklub_flutter/widgets/user_avatar_with_frame.dart';

class _FakeCompleter extends ImageStreamCompleter {
  _FakeCompleter(ui.Image image) {
    setImage(ImageInfo(image: image));
  }

  bool get listening => hasListeners;
}

void main() {
  const url = 'https://example.com/banner-animated.webp';

  testWidgets('cached banner mounted mid-scroll shows a frame but stays frozen',
      (tester) async {
    final image =
        (await tester.runAsync(() => createTestImage(width: 32, height: 6)))!;
    final completer = _FakeCompleter(image);
    final provider =
        ResizeImage.resizeIfNeeded(null, 72, const CachedNetworkImageProvider(url));
    late Object key;
    unawaited(provider
        .obtainKey(ImageConfiguration.empty)
        .then<void>((value) => key = value));
    imageCache.putIfAbsent(key, () => completer);
    addTearDown(imageCache.clear);

    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ListView.builder(
        controller: controller,
        scrollCacheExtent: const ScrollCacheExtent.pixels(0),
        itemCount: 40,
        itemBuilder: (_, index) => SizedBox(
          height: 200,
          child: index == 5
              ? const ScrollAwareAnimatedBanner(
                  imageUrl: url,
                  memCacheHeight: 72,
                )
              : null,
        ),
      ),
    ));
    expect(completer.listening, isFalse);

    unawaited(controller.animateTo(
      800,
      duration: const Duration(seconds: 2),
      curve: Curves.linear,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.position.isScrollingNotifier.value, isTrue);
    expect(find.byType(RawImage), findsOneWidget);
    expect(completer.listening, isFalse,
        reason: 'must not keep animating while the feed scrolls');

    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(completer.listening, isTrue, reason: 'resumes once scrolling stops');
  });

  testWidgets('animated avatar frames use the scroll-aware image',
      (tester) async {
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => const MaterialApp(
        home: Center(
          child: UserAvatarWithFrame(
            avatarUrl: '',
            radius: 20,
            framePath: 'https://example.com/avatar-decorations/052.webp?v=2',
          ),
        ),
      ),
    ));
    expect(find.byType(ScrollAwareAnimatedBanner), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('image inside a horizontal rail freezes when the feed scrolls',
      (tester) async {
    final image =
        (await tester.runAsync(() => createTestImage(width: 32, height: 6)))!;
    final completer = _FakeCompleter(image);
    late Object key;
    unawaited(
        ResizeImage.resizeIfNeeded(null, 72, const CachedNetworkImageProvider(url))
            .obtainKey(ImageConfiguration.empty)
            .then<void>((value) => key = value));
    imageCache.putIfAbsent(key, () => completer);
    addTearDown(imageCache.clear);
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(MaterialApp(
      home: ListView(controller: controller, children: [
        SizedBox(
          height: 90,
          child: ListView(scrollDirection: Axis.horizontal, children: const [
            SizedBox(
              width: 60,
              child: ScrollAwareAnimatedBanner(
                imageUrl: url,
                memCacheHeight: 72,
              ),
            ),
          ]),
        ),
        for (var i = 0; i < 30; i++) const SizedBox(height: 200),
      ]),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    expect(completer.listening, isTrue);

    unawaited(controller.animateTo(60,
        duration: const Duration(seconds: 1), curve: Curves.linear));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(completer.listening, isFalse);

    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));
    expect(completer.listening, isTrue);
  });

  testWidgets('header snow stops while muted and then resumes', (tester) async {
    Widget build(bool enabled) => MaterialApp(
          home: TickerMode(
            enabled: enabled,
            child: const HeaderAmbientEffectOverlay(
              effect: 'snow',
              accentColor: Colors.green,
            ),
          ),
        );
    await tester.pumpWidget(build(true));
    await tester.pump(const Duration(seconds: 1));
    final state = tester.state(find.byType(HeaderAmbientEffectOverlay));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpWidget(build(false));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(build(true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    expect(tester.state(find.byType(HeaderAmbientEffectOverlay)), same(state));
  });
}
