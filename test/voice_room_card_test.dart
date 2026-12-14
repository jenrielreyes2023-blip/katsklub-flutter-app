import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/widgets/voice_room_card.dart';

VoiceRoom _fakeRoom({
  String coverUrl = '',
  String avatarUrl = '',
  int audienceCount = 12,
}) {
  return VoiceRoom(
    id: 1,
    roomCode: 'room-test',
    title: 'Tulog na kayo',
    description: '',
    category: 'Chill',
    theme: 'cosmic_night',
    coverUrl: coverUrl,
    maxSeats: 8,
    occupiedSeatsCount: 2,
    audienceCount: audienceCount,
    host: VoiceRoomUser(
      id: 10,
      username: 'orion_varyn',
      fullName: 'Orion Varyn',
      avatarUrl: avatarUrl,
    ),
    seats: const [],
  );
}

Future<void> _pumpCard(
  WidgetTester tester,
  VoiceRoom room, {
  VoidCallback? onTap,
}) {
  // Match the app design size so ScreenUtil scales 1:1 like on a real phone.
  tester.view.physicalSize = const Size(360, 690);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(360, 690),
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (_, __) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: VoiceRoomCard(room: room, onTap: onTap ?? () {}),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('VoiceRoomCard (WePlay horizontal row)', () {
    testWidgets('shows room title, category pill, active count, vibe and host',
        (tester) async {
      await _pumpCard(tester, _fakeRoom());

      expect(find.text('Tulog na kayo'), findsOneWidget);
      expect(find.text('Chill'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Good Vibe'), findsOneWidget);
      expect(find.text('· Orion Varyn'), findsOneWidget);
    });

    testWidgets('fires onTap', (tester) async {
      var tapped = 0;
      await _pumpCard(tester, _fakeRoom(), onTap: () => tapped++);

      await tester.tap(find.byType(VoiceRoomCard));
      expect(tapped, 1);
    });

    testWidgets('is isolated in a RepaintBoundary for smooth scrolling',
        (tester) async {
      await _pumpCard(tester, _fakeRoom());

      expect(
        find.descendant(
          of: find.byType(VoiceRoomCard),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
    });

    testWidgets('uses no ClipRRect (no full-row saveLayer while scrolling)',
        (tester) async {
      await _pumpCard(tester, _fakeRoom());

      expect(
        find.descendant(
          of: find.byType(VoiceRoomCard),
          matching: find.byType(ClipRRect),
        ),
        findsNothing,
      );
    });

    testWidgets('downscales cover image on decode', (tester) async {
      await _pumpCard(
        tester,
        _fakeRoom(
          coverUrl: 'https://localhost:1/cover.webp',
          avatarUrl: 'https://localhost:1/avatar.webp',
        ),
      );

      final images = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .toList();
      expect(images.length, 1);
      expect(
        images.first.memCacheWidth,
        isNotNull,
        reason: 'cover image must be downscaled on decode',
      );
    });
  });
}
