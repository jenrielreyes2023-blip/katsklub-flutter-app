import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/screens/messages/message_bubble.dart';
import 'package:katsklub_flutter/services/dynamic_bubble_skin_store.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:katsklub_flutter/models/user.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _skin(String key, String bubble, String text) => {
      'id': 1,
      'key': key,
      'name': key,
      'skinType': 'gradient',
      'bubbleColor': bubble,
      'textColor': text,
    };

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

Color _linkColor(WidgetTester tester) {
  Color? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').startsWith('https://')) {
        found = span.style?.color;
      }
      return true;
    });
  }
  return found!;
}

void main() {
  const pale = Color(0xFFDCCBFB);
  const dark = Color(0xFF821327);

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({'katsklub_auth_token': 'token'});
    await http.runWithClient(
      () => DynamicBubbleSkinStore.refresh(force: true),
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'ok': true,
            'skins': [
              _skin('pale_skin', '#DCCBFB', '#3F2A70'),
              _skin('dark_skin', '#821327', '#FFF6E6'),
            ],
          }),
          200,
        ),
      ),
    );
  });

  Future<void> show(
    WidgetTester tester,
    String skin,
    Brightness brightness, {
    required bool mine,
  }) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(360, 800),
        builder: (_, __) => MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: MessageBubble(
              message: DirectMessage(
                id: 1,
                conversationId: 0,
                body: 'see https://katsklub.co.uk/x',
                createdAt: '2026-12-24T01:00:00.000Z',
                sender: User.fromJson({
                  'id': '20',
                  'username': 'bob',
                  'bubbleTheme': skin,
                }),
                sentByMe: mine,
                replyTo: const MessageReplyRef(
                  id: 9,
                  body: 'quoted words',
                  senderDisplayName: 'Kat',
                  sentByMe: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Let a light to dark theme change finish.
    await tester.pump(const Duration(seconds: 1));
  }

  Color textColor(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style!.color!;

  for (final brightness in Brightness.values) {
    for (final mine in [true, false]) {
      testWidgets('pale skin, ${brightness.name}, mine: $mine', (tester) async {
        await show(tester, 'pale_skin', brightness, mine: mine);
        for (final text in ['Kat', 'quoted words']) {
          final color = Color.alphaBlend(textColor(tester, text), pale);
          expect(_contrast(color, pale), greaterThan(4.5), reason: text);
        }
        expect(_contrast(_linkColor(tester), pale), greaterThan(3));
      });

      testWidgets('dark skin, ${brightness.name}, mine: $mine', (tester) async {
        await show(tester, 'dark_skin', brightness, mine: mine);
        expect(textColor(tester, 'Kat'), Colors.white.withValues(alpha: 0.95));
        expect(
          textColor(tester, 'quoted words'),
          Colors.white.withValues(alpha: 0.82),
        );
        expect(_contrast(_linkColor(tester), dark), greaterThan(3));
      });
    }
  }

  testWidgets('Sagittarius replies are dark, normal replies are unchanged',
      (tester) async {
    await show(tester, 'sagittarius', Brightness.light, mine: true);
    expect(textColor(tester, 'quoted words').computeLuminance(), lessThan(0.3));
    await show(tester, '', Brightness.light, mine: true);
    expect(
      textColor(tester, 'quoted words'),
      Colors.white.withValues(alpha: 0.82),
    );
    await show(tester, '', Brightness.dark, mine: false);
    expect(textColor(tester, 'quoted words'), const Color(0xFFD1D5DB));
  });
}
