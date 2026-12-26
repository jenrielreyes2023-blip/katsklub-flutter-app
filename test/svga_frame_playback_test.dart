import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svga/flutter_svga.dart';
// ignore: implementation_imports
import 'package:flutter_svga/src/proto/svga.pb.dart' as pb;
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/utils/svga_decoder.dart';
import 'package:katsklub_flutter/utils/svga_movie_cache.dart';
import 'package:katsklub_flutter/widgets/user_avatar_with_frame.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// A 30 fps, 4 second loop with one moving picture and a repeated shape.
Uint8List _svga() {
  final sprite = pb.SpriteEntity(imageKey: 'dot');
  for (var i = 0; i < 120; i++) {
    sprite.frames.add(pb.FrameEntity(
      alpha: 1,
      layout: pb.Layout(x: 0, y: 0, width: 10, height: 10),
      transform: pb.Transform(a: 1, b: 0, c: 0, d: 1, tx: i.toDouble(), ty: 0),
      shapes: [
        if (i == 0)
          pb.ShapeEntity(
            type: pb.ShapeEntity_ShapeType.RECT,
            rect: pb.ShapeEntity_RectArgs(x: 1, y: 2, width: 3, height: 4),
          )
        else
          pb.ShapeEntity(type: pb.ShapeEntity_ShapeType.KEEP),
      ],
    ));
  }
  final movie = pb.MovieEntity(
    version: '2.0',
    params: pb.MovieParams(
        viewBoxWidth: 400, viewBoxHeight: 400, fps: 30, frames: 120),
    images: {'dot': _png},
    sprites: [sprite],
  );
  return Uint8List.fromList(zlib.encode(movie.writeToBuffer()));
}

void main() {
  testWidgets('the background decoder reads the same as the package',
      (tester) async {
    await tester.runAsync(() async {
      final bytes = _svga();
      final ours = await decodeSvga(bytes);
      final theirs = await SVGAParser.shared.decodeFromBuffer(bytes);
      expect(ours.writeToBuffer(), theirs.writeToBuffer());
      expect(ours.bitmapCache.keys, ['dot']);
      final repeated = ours.sprites.first.frames[119].shapes.first;
      expect(repeated.rect.width, 3);
      // The player compares these by identity, so they must survive the trip.
      expect(repeated.type, same(pb.ShapeEntity_ShapeType.RECT));
    });
  });

  Future<(SVGAAnimationController, ScrollController)> show(
    WidgetTester tester,
    String name, {
    required bool animateWhileScrolling,
  }) async {
    final url = 'https://media.katsklub.co.uk/avatar-frames/$name.svga';
    SvgaMovieCache.put(
        url, (await tester.runAsync(() => decodeSvga(_svga())))!);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(
        home: ListView(controller: scroll, children: [
          UserAvatarWithFrame(
            avatarUrl: '',
            initials: 'K',
            framePath: url,
            animateWhileScrolling: animateWhileScrolling,
          ),
          const SizedBox(height: 4000),
        ]),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 16));
    final image = tester.widget<SVGAImage>(find.byType(SVGAImage));
    final controller = image
        .toDiagnosticsNode()
        .getProperties()
        .firstWhere((p) => p.name == 'controller')
        .value! as SVGAAnimationController;
    return (controller, scroll);
  }

  testWidgets('draws 30 times a second at the right speed on a 120 Hz screen',
      (tester) async {
    final (controller, _) =
        await show(tester, 'speed', animateWhileScrolling: false);
    var draws = 0;
    controller.addListener(() => draws++);
    final first = controller.currentFrame;
    for (var i = 0; i < 240; i++) {
      await tester.pump(const Duration(microseconds: 8333));
    }
    expect(draws, inInclusiveRange(59, 61));
    expect(controller.currentFrame - first, inInclusiveRange(59, 61));
    await tester.pumpWidget(const SizedBox());
  });

  for (final keeps in [true, false]) {
    testWidgets(
        'while scrolling the frame ${keeps ? 'keeps moving' : 'freezes'}',
        (tester) async {
      final (controller, scroll) =
          await show(tester, 'scroll-$keeps', animateWhileScrolling: keeps);
      scroll.animateTo(40,
          duration: const Duration(seconds: 1), curve: Curves.linear);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final before = controller.currentFrame;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final moved = controller.currentFrame - before;
      expect(moved, keeps ? greaterThan(10) : 0);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(controller.currentFrame, greaterThan(before + 10));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a hidden tab stops the frame', (tester) async {
    const url = 'https://media.katsklub.co.uk/avatar-frames/hidden.svga';
    SvgaMovieCache.put(
        url, (await tester.runAsync(() => decodeSvga(_svga())))!);
    Widget page(bool on) => ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            home: TickerMode(
              enabled: on,
              child: const UserAvatarWithFrame(
                  avatarUrl: '', initials: 'K', framePath: url),
            ),
          ),
        );
    await tester.pumpWidget(page(true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    // Nothing left running: a live timer would fail the test at its end.
  });
}
