import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/gift_wall.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/screens/gift_wall_screen.dart';
import 'package:katsklub_flutter/services/gift_service.dart';
import 'package:katsklub_flutter/widgets/gifts/gift_shelf.dart';
import 'package:katsklub_flutter/widgets/gifts/gift_wall_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

const _luna = {'id': '2', 'username': 'luna', 'fullName': 'Luna', 'avatarUrl': ''};

Map<String, dynamic> _wall([List<Map<String, dynamic>>? gifts]) => {
      'hidden': false,
      'starSteps': [1, 10, 50],
      'gifts': gifts ??
          [
            {'giftId': 'gift_rose', 'count': 64, 'topSender': _luna},
            {'giftId': 'gift_boba_old', 'count': 6, 'topSender': null},
            {'giftId': 'gift_super_car', 'count': 1, 'topSender': null},
          ],
    };

Map<String, dynamic> _record(int id, {bool isPrivate = false, Object? person = _luna}) => {
      'id': '$id',
      'giftId': 'gift_rose',
      'giftName': 'Red Rose',
      'quantity': 1,
      'coins': 5,
      'isPrivate': isPrivate,
      'at': DateTime.now().toUtc().toIso8601String(),
      'person': person,
    };

void main() {
  final user = User.fromJson(const {'id': '7', 'username': 'mika', 'fullName': 'Mika'});
  final asked = <Uri>[];

  GiftService service(Map<String, dynamic>? Function(Uri url) answer) =>
      GiftService(
        client: MockClient((request) async {
          asked.add(request.url);
          final body = answer(request.url);
          return body == null
              ? http.Response('{"ok":false}', 500)
              : http.Response(jsonEncode({'ok': true, ...body}), 200);
        }),
      );

  setUp(() {
    asked.clear();
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 't'});
    giftWallImage = (_) => MemoryImage(Uint8List.fromList(_pixel));
  });

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(393, 852),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(393, 852),
        child: MaterialApp(
          key: UniqueKey(),
          theme: ThemeData(brightness: brightness),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: app!,
          ),
          home: child,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget card(GiftService service, {bool own = false}) => Scaffold(
        body: ListView(
          children: [
            GiftWallCard(user: user, isOwnProfile: own, service: service),
          ],
        ),
      );

  test('stars count per gift, retired gifts only count as pieces', () {
    final wall = GiftWall.fromJson(_wall());
    expect(wall.pieces, 71);
    expect(wall.stars, 4);
    expect(wall.maxStars, VoiceRoomGift.availableGifts.length * 3);
    expect([0, 1, 9, 10, 49, 50].map(wall.starsFor), [0, 1, 1, 2, 2, 3]);
    expect(wall.latest(3).map((g) => g.id), ['gift_rose', 'gift_super_car']);
    expect(wall.shelves.take(2).map((g) => g.id), ['gift_super_car', 'gift_rose']);
    expect(wall.shelves.toSet().length, VoiceRoomGift.availableGifts.length);
  });

  testWidgets('card shows the counts and opens the wall without the history for visitors', (tester) async {
    await show(tester, card(service((_) => {'wall': _wall()})));
    expect(find.text('71'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    await tester.tap(find.text('Gift Wall'));
    await tester.pumpAndSettle();
    expect(find.text('71 gifts received'), findsOneWidget);
    expect(find.text('Received'), findsNothing);
    expect(find.text('Sent'), findsNothing);
    expect(asked.any((u) => u.path == '/api/me/gifts'), isFalse);
  });

  testWidgets('visitors see no card when there is nothing to show', (tester) async {
    await show(tester, card(service((_) => {'wall': _wall([])})));
    expect(find.text('Gift Wall'), findsNothing);
    await show(tester, card(service((_) => {'wall': {..._wall(), 'hidden': true}})));
    expect(find.text('Gift Wall'), findsNothing);
    await show(tester, card(service((_) => null)));
    expect(find.text('Gift Wall'), findsNothing);
  });

  testWidgets('the owner sees an empty shelf', (tester) async {
    await show(tester, card(service((_) => {'wall': _wall([])}), own: true));
    expect(find.text('Gifts you receive will stand here'), findsOneWidget);
  });

  testWidgets('a gift opens with its count, next star and top sender', (tester) async {
    await show(tester, GiftWallScreen(user: user, isOwner: false, service: service((_) => {'wall': _wall()})));
    await tester.tap(find.text('Supercar'));
    await tester.pumpAndSettle();
    expect(find.text('Received 1'), findsOneWidget);
    expect(find.text('9 more for the next star'), findsOneWidget);
    expect(find.text('Gave this gift the most'), findsNothing);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Red Rose'));
    await tester.pumpAndSettle();
    expect(find.text('All stars collected'), findsOneWidget);
    expect(find.text('Luna'), findsOneWidget);
  });

  testWidgets('history loads page by page and names old or deleted people', (tester) async {
    final gifts = service((url) {
      if (url.path != '/api/me/gifts') return {'wall': _wall()};
      if (url.queryParameters['before'] == '71') {
        return {'items': [_record(1, person: null)], 'next': null};
      }
      return {
        'items': [for (var i = 100; i > 70; i--) _record(i, isPrivate: i == 100)],
        'total': 31,
        'next': '71',
      };
    });
    await show(tester, GiftWallScreen(user: user, isOwner: true, initialTab: GiftWallScreen.sentTab, service: gifts));
    expect(find.text('31 gifts sent'), findsOneWidget);
    expect(find.text('Only you can see this list'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Red Rose, private'), findsOneWidget);
    await tester.fling(find.byType(ListView), const Offset(0, -3000), 4000);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -3000), 4000);
    await tester.pumpAndSettle();
    expect(find.text('Receiver not recorded'), findsOneWidget);
    expect(asked.where((u) => u.queryParameters['before'] == '71').length, 1);
  });

  testWidgets('an error can be tried again', (tester) async {
    var works = false;
    await show(tester, GiftWallScreen(user: user, isOwner: false, service: service((_) => works ? {'wall': _wall()} : null)));
    expect(find.text('Something went wrong. Please try again'), findsOneWidget);
    works = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('71 gifts received'), findsOneWidget);
  });

  for (final (size, scale) in [(const Size(320, 640), 1.35), (const Size(430, 932), 1.35), (const Size(800, 1200), 1.0)]) {
    testWidgets('fits ${size.width.toInt()} wide with text x$scale', (tester) async {
      final gifts = service((url) => url.path == '/api/me/gifts'
          ? {'items': [_record(1), _record(0, person: null)], 'total': 1234567, 'next': null}
          : {'wall': _wall()});
      for (final brightness in Brightness.values) {
        await show(tester, card(gifts, own: true), size: size, textScale: scale, brightness: brightness);
        await show(tester, card(service((_) => {'wall': _wall([])}), own: true), size: size, textScale: scale);
        await show(tester, GiftWallScreen(key: UniqueKey(), user: user, isOwner: true, service: gifts), size: size, textScale: scale, brightness: brightness);
        await tester.tap(find.text('Supercar'));
        await tester.pumpAndSettle();
        await show(tester, GiftWallScreen(key: UniqueKey(), user: user, isOwner: true, initialTab: 1, service: gifts), size: size, textScale: scale, brightness: brightness);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
