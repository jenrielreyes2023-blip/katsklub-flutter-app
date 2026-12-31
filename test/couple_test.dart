import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/models/couple.dart';
import 'package:katsklub_flutter/services/couple_service.dart';
import 'package:katsklub_flutter/widgets/couple/couple_home_screen.dart';
import 'package:katsklub_flutter/widgets/couple/couple_ring.dart';
import 'package:katsklub_flutter/widgets/couple/couple_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _luna = {'id': '2', 'username': 'luna', 'fullName': 'Luna Reyes'};
const _mika = {'id': '7', 'username': 'mika', 'fullName': 'Mika Santos'};

Map<String, dynamic> _state({
  Map<String, dynamic>? couple,
  List<Map<String, dynamic>> proposals = const [],
  bool canPropose = false,
}) =>
    {
      'ok': true,
      'person': _luna,
      'ring': {'key': 'diamond', 'name': 'Diamond Ring', 'price': 5000},
      'couple': couple,
      'proposals': proposals,
      'canPropose': canPropose,
    };

String _inDays(int days) =>
    DateTime.now().add(Duration(days: days)).toUtc().toIso8601String();

Map<String, dynamic> _couple({bool isMember = true, bool? breakupByMe}) => {
      'partner': _mika,
      'since': _inDays(-29),
      'isMember': isMember,
      'breakup': breakupByMe == null
          ? null
          : {'byMe': breakupByMe, 'endsAt': _inDays(7)},
    };

Map<String, dynamic> _proposal({required bool incoming}) => {
      'id': '31',
      'incoming': incoming,
      'person': _luna,
      'price': 5000,
      'expiresAt': _inDays(3),
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// Answers GET with the last of [states] reached; every POST goes one on.
  late List<http.Request> posts;
  CoupleService server(List<Map<String, dynamic>> states, {String? error}) {
    posts = [];
    return CoupleService(
      client: MockClient((request) async {
        if (request.method == 'GET') {
          final at = error == null ? posts.length : 0;
          return http.Response(jsonEncode(states[at]), 200);
        }
        posts.add(request);
        return error == null
            ? http.Response('{"ok":true}', 200)
            : http.Response(jsonEncode({'ok': false, 'error': error}), 409);
      }),
    );
  }

  Future<void> open(WidgetTester tester, CoupleService service) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(360, 690),
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: CoupleSheet(username: 'luna', service: service),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('proposing sends the price that was shown', (tester) async {
    await open(
      tester,
      server([
        _state(canPropose: true),
        _state(proposals: [_proposal(incoming: false)]),
      ]),
    );
    expect(find.text('Propose to Luna Reyes'), findsOneWidget);
    await tester.tap(find.text('Propose for 5,000'));
    await tester.tap(find.byType(CoupleSheet));
    await tester.pumpAndSettle();
    expect(posts, hasLength(1));
    expect(posts.single.url.path, '/api/couple/propose');
    expect(jsonDecode(posts.single.body), {
      'username': 'luna',
      'ringKey': 'diamond',
      'price': 5000,
    });
    expect(find.text('Waiting for Luna Reyes'), findsOneWidget);
    expect(find.text('Take it back'), findsOneWidget);
  });

  testWidgets('saying yes shows the couple', (tester) async {
    await open(
      tester,
      server([
        _state(proposals: [_proposal(incoming: true)]),
        _state(couple: _couple()),
      ]),
    );
    expect(find.text('Luna Reyes proposed to you'), findsOneWidget);
    await tester.tap(find.text('Say yes'));
    await tester.pumpAndSettle();
    expect(posts.single.url.path, '/api/couple/proposals/31/accept');
    expect(find.text('30 days together'), findsOneWidget);
  });

  testWidgets('an error of the server is shown and nothing changes',
      (tester) async {
    await open(
      tester,
      server(
        [_state(canPropose: true)],
        error: 'You do not have enough KatsCoins',
      ),
    );
    await tester.tap(find.text('Propose for 5,000'));
    await tester.pumpAndSettle();
    expect(find.text('You do not have enough KatsCoins'), findsOneWidget);
    expect(find.text('Propose for 5,000'), findsOneWidget);
  });

  testWidgets('breaking up asks first', (tester) async {
    await open(
      tester,
      server([
        _state(couple: _couple()),
        _state(couple: _couple(breakupByMe: true)),
      ]),
    );
    await tester.tap(find.text('Break up'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(posts, isEmpty);
    await tester.tap(find.text('Break up'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Break up').last);
    await tester.pumpAndSettle();
    expect(jsonDecode(posts.single.body), {'action': 'ask'});
    expect(find.text('Stay together'), findsOneWidget);
  });

  testWidgets('visitors cannot break up a couple', (tester) async {
    await open(tester, server([_state(couple: _couple(isMember: false))]));
    expect(find.text('30 days together'), findsOneWidget);
    expect(find.text('Break up'), findsNothing);
  });

  testWidgets('the small ring says what it is', (tester) async {
    Future<void> ring(Map<String, dynamic> json) => tester.pumpWidget(
          MaterialApp(
            home: CoupleRingButton(
              state: CoupleState.fromJson(json),
              size: 29,
              onTap: () {},
            ),
          ),
        );
    final handle = tester.ensureSemantics();
    await ring(_state(couple: _couple()));
    expect(find.bySemanticsLabel('Couple ring with Mika Santos'), findsOne);
    await ring(_state(proposals: [_proposal(incoming: true)]));
    expect(find.bySemanticsLabel('Proposal from Luna Reyes'), findsOne);
    await ring(_state(canPropose: true));
    expect(find.bySemanticsLabel('Propose with a ring'), findsOne);
    handle.dispose();
  });

  test('who has to answer, and the first day', () {
    CoupleState of(Map<String, dynamic> json) => CoupleState.fromJson(json);
    expect(of(_state(proposals: [_proposal(incoming: true)])).needsAnswer, true);
    expect(of(_state(proposals: [_proposal(incoming: false)])).needsAnswer, false);
    expect(of(_state(couple: _couple(breakupByMe: false))).needsAnswer, true);
    expect(of(_state(couple: _couple(breakupByMe: true))).needsAnswer, false);
    expect(of(_state()).isEmpty, true);
    final couple = of(_state(couple: _couple())).couple!;
    expect(couple.daysAt(couple.since), 1);
  });

  testWidgets('CoupleHomeScreen shows Ring Box, tabs, and More for members',
      (tester) async {
    final seed = CoupleState.fromJson(_state(couple: _couple()));
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(360, 690),
        child: MaterialApp(
          home: CoupleHomeScreen(
            username: 'luna',
            seed: seed,
            service: server([_state(couple: _couple())]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My Home'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Ring Box'), findsOneWidget);
    expect(find.text('Rings: 1'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);

    await tester.tap(find.text('Exclusive Relationship Card'));
    await tester.pumpAndSettle();
    expect(find.text('EXCLUSIVE RELATIONSHIP CARD'), findsOneWidget);

    await tester.tap(find.text('Recent Gifts'));
    await tester.pumpAndSettle();
    expect(find.text('No gifts or blessings yet'), findsOneWidget);
    expect(find.text('Send Blessing'), findsOneWidget);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Set Background'), findsOneWidget);
    expect(find.text('Decorations'), findsOneWidget);
    expect(find.text('Set Gift Permission'), findsOneWidget);
    expect(find.text('Use New Rings'), findsOneWidget);
    expect(find.text('Divorce'), findsOneWidget);
    expect(find.text('Introduction'), findsOneWidget);

    await tester.tap(find.text('Introduction'));
    await tester.pumpAndSettle();
    expect(find.text('About My Home'), findsOneWidget);
    expect(find.text('1. How to get a Home?'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('4. How to increase Love Pts and Blessing Pts?'), findsOneWidget);
  });

  testWidgets('CoupleHomeScreen hides More and Change from visitors',
      (tester) async {
    final seed = CoupleState.fromJson(_state(couple: _couple(isMember: false)));
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(360, 690),
        child: MaterialApp(
          home: CoupleHomeScreen(
            username: 'luna',
            seed: seed,
            service: server([_state(couple: _couple(isMember: false))]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My Home'), findsOneWidget);
    expect(find.text('More'), findsNothing);
    expect(find.text('Change'), findsNothing);
  });

  testWidgets('proposing lets user pick Starlight Ring and sends 5000',
      (tester) async {
    final multiRingState = {
      ..._state(canPropose: true),
      'rings': [
        {'key': 'starlight', 'name': 'Starlight Ring', 'price': 5000},
        {'key': 'swan', 'name': 'Royal Swan Ring', 'price': 10000},
      ],
    };
    await open(
      tester,
      server([
        multiRingState,
        _state(proposals: [
          {..._proposal(incoming: false), 'ringKey': 'starlight', 'price': 5000},
        ]),
      ]),
    );
    expect(find.text('Starlight Ring'), findsOneWidget);
    await tester.tap(find.text('Starlight Ring'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Propose for 5,000'), findsOneWidget);
    await tester.tap(find.text('Propose for 5,000'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(posts, hasLength(1));
    expect(jsonDecode(posts.single.body), {
      'username': 'luna',
      'ringKey': 'starlight',
      'price': 5000,
    });
  });

  testWidgets('CoupleHomeScreen can equip owned Starlight Ring from Ring Box',
      (tester) async {
    final coupleWithBoth = {
      ..._couple(),
      'ringKey': 'diamond',
      'rings': [
        {
          'key': 'diamond',
          'name': 'Ice and Fire Ring',
          'price': 5000,
          'charmPts': 36666,
          'protectionPts': 36666,
          'count': 1,
          'equipped': true,
        },
        {
          'key': 'starlight',
          'name': 'Starlight Ring',
          'price': 5000,
          'charmPts': 1300,
          'protectionPts': 1300,
          'count': 1,
          'equipped': false,
        },
      ],
      'totalRings': 2,
    };
    final coupleEquippedStarlight = {
      ...coupleWithBoth,
      'ringKey': 'starlight',
      'rings': [
        {
          'key': 'diamond',
          'name': 'Ice and Fire Ring',
          'price': 5000,
          'charmPts': 36666,
          'protectionPts': 36666,
          'count': 1,
          'equipped': false,
        },
        {
          'key': 'starlight',
          'name': 'Starlight Ring',
          'price': 5000,
          'charmPts': 1300,
          'protectionPts': 1300,
          'count': 1,
          'equipped': true,
        },
      ],
    };
    final seed = CoupleState.fromJson(_state(couple: coupleWithBoth));
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(360, 690),
        child: MaterialApp(
          home: CoupleHomeScreen(
            username: 'luna',
            seed: seed,
            service: server([
              _state(couple: coupleWithBoth),
              _state(couple: coupleEquippedStarlight),
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1300'), findsOneWidget);
    await tester.tap(find.text('1300'));
    await tester.pumpAndSettle();
    expect(find.text('Starlight Ring'), findsOneWidget);
    expect(find.text('Equip Ring'), findsOneWidget);
    await tester.ensureVisible(find.text('Equip Ring'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Equip Ring'));
    await tester.pumpAndSettle();
    expect(posts, hasLength(1));
    expect(posts.single.method, 'PATCH');
    expect(posts.single.url.path, '/api/couple/settings');
    expect(jsonDecode(posts.single.body), {'equippedRing': 'starlight'});
  });

  testWidgets('Royal Swan Ring can be chosen in shop ring propose sheet and renders animated banner',
      (tester) async {
    final shopRingState = {
      ..._state(canPropose: true),
      'rings': [
        {'key': 'starlight', 'name': 'Starlight Ring', 'price': 5000},
        {'key': 'swan', 'name': 'Royal Swan Ring', 'price': 10000},
      ],
    };
    await open(
      tester,
      server([
        shopRingState,
        _state(proposals: [
          {..._proposal(incoming: false), 'ringKey': 'swan', 'price': 10000},
        ]),
      ]),
    );
    expect(find.text('Royal Swan Ring'), findsOneWidget);
    await tester.tap(find.text('Royal Swan Ring'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Propose for 10,000'), findsOneWidget);
    await tester.tap(find.text('Propose for 10,000'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(posts, hasLength(1));
    expect(jsonDecode(posts.single.body), {
      'username': 'luna',
      'ringKey': 'swan',
      'price': 10000,
    });

    // Render live animated Royal Swan Luxury Banner
    final swanCouple = CoupleState.fromJson(
      _state(couple: {..._couple(), 'ringKey': 'swan'}),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: CoupleRingButton(state: swanCouple, size: 46, onTap: () {}),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Blessing'), findsOneWidget);

    // Verify all new luxury animated rings render their animated banners cleanly
    for (final key in [
      'sakura',
      'butterfly',
      'mermaid',
      'phoenix',
      'aurora',
      'royal_lock',
      'sapphire_fleur',
      'imperial_serpent',
    ]) {
      final state = CoupleState.fromJson(
        _state(couple: {..._couple(), 'ringKey': key}),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: CoupleRingButton(state: state, size: 46, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Blessing'), findsOneWidget);
    }
  });
}
