import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/screens/my_inventory_screen.dart';
import 'package:katsklub_flutter/widgets/inventory/badge_reward_chat_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 't'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
  });

  MockClient mockInventory({required bool equipped}) {
    var currentEquipped = equipped;
    return MockClient((req) async {
      if (req.method == 'PATCH' && req.url.path == '/api/me/badges/equip') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        currentEquipped = body['equipped'] == true;
        return http.Response(
          jsonEncode({'ok': true, 'badges': []}),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'ok': true,
          'badges': [
            {
              'key': 'ach_sweetheart',
              'title': 'Sweetheart',
              'description': 'Send or receive a couple gift this week',
              'days': 7,
              'expiresAt': DateTime.now()
                  .add(const Duration(days: 6))
                  .toUtc()
                  .toIso8601String(),
              'equipped': currentEquipped,
              'imageUrl': '',
            },
          ],
          'items': [
            {
              'id': 1,
              'itemType': 'postcard_theme',
              'itemKey': 'sunset_wave',
              'itemName': 'Sunset Wave',
              'itemPreview': '',
              'description': 'Warm sunset profile postcard',
              'isPermanent': false,
              'expiresAt': DateTime.now()
                  .add(const Duration(days: 19))
                  .toUtc()
                  .toIso8601String(),
            },
          ],
          'relationship': [
            {
              'key': 'diamond',
              'name': 'Blessing Ring',
              'price': 5000,
              'count': 2,
              'equipped': true,
              'partnerUsername': 'luna',
              'partnerName': 'Luna Reyes',
            },
          ],
          'equipped': {
            'avatarFrame': null,
            'postcardTheme': 'sunset_wave',
            'profileEffect': null,
            'bubbleTheme': null,
          },
        }),
        200,
      );
    });
  }

  testWidgets('MyInventoryScreen renders Relationship and Decorations sections',
      (tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(360, 690),
        child: MaterialApp(
          home: MyInventoryScreen(httpClient: mockInventory(equipped: true)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('My Inventory'), findsOneWidget);
    expect(find.text('Relationship'), findsOneWidget);
    expect(find.text('Blessing Ring'), findsOneWidget);
    expect(find.text('Decorations'), findsOneWidget);
    expect(find.text('Sweetheart'), findsOneWidget);
    expect(find.text('Sunset Wave'), findsOneWidget);
  });

  testWidgets('BadgeRewardChatCard shows badge info and Decorate it now button',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: BadgeRewardChatCard(
              metadata: {
                'type': 'badge_reward',
                'badgeKey': 'ach_sweetheart',
                'title': 'Sweetheart',
                'description': 'Send or receive a couple gift this week',
                'days': 7,
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Achievement Unlocked'), findsOneWidget);
    expect(find.text('Sweetheart'), findsOneWidget);
    expect(find.text('Valid 7 days'), findsOneWidget);
    expect(find.text('Decorate it now'), findsOneWidget);
  });
}
