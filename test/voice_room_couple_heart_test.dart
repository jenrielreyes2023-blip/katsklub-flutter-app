import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/couple_heart.dart';
import 'package:katsklub_flutter/models/voice_room.dart';
import 'package:katsklub_flutter/widgets/voice_room_couple_heart.dart';

VoiceRoomUser _user(
  int id, {
  int? partnerId,
  int heartPoints = 0,
  int heartLevel = 0,
}) {
  return VoiceRoomUser(
    id: id,
    username: 'u$id',
    fullName: 'User $id',
    avatarUrl: '',
    couplePartnerId: partnerId,
    coupleHeartPoints: heartPoints,
    coupleHeartLevel: heartLevel,
  );
}

VoiceRoom _buildRoom({
  required VoiceRoomUser host,
  required Map<int, VoiceRoomUser> seated,
  String roomMode = 'Normal',
  bool partnerSeatForOwner = true,
  bool normalPartnerSeat = true,
  bool isHostInRoom = true,
}) {
  return VoiceRoom(
    id: 77,
    roomCode: 'room_77',
    title: 'Couple Lounge',
    description: '',
    roomMode: roomMode,
    category: 'Chat',
    theme: 'cosmic_night',
    partnerSeatForOwner: partnerSeatForOwner,
    normalPartnerSeat: normalPartnerSeat,
    coverUrl: '',
    maxSeats: 8,
    occupiedSeatsCount: seated.length,
    isHostInRoom: isHostInRoom,
    host: host,
    seats: List.generate(
      11,
      (i) => VoiceSeat(seatIndex: i, user: seated[i]),
    ),
    hasSeatsSnapshot: true,
  );
}

Widget _seatPlaceholder({
  required double seatWidth,
  required double avatarSize,
  required double labelHeight,
}) {
  return SizedBox(
    width: seatWidth,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: avatarSize,
          height: avatarSize,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFF3A3B42),
          ),
        ),
        SizedBox(height: labelHeight),
      ],
    ),
  );
}

void main() {
  group('Couple Heart thresholds and model parsing', () {
    test('coupleHeartLevelForPoints matches every boundary', () {
      const cases = [
        (-5, 1),
        (0, 1),
        (999, 1),
        (1000, 2),
        (4999, 2),
        (5000, 3),
        (14999, 3),
        (15000, 4),
        (49999, 4),
        (50000, 5),
        (149999, 5),
        (150000, 6),
        (999999, 6),
      ];
      for (final (pts, expected) in cases) {
        expect(coupleHeartLevelForPoints(pts), expected, reason: 'pts=$pts');
      }
    });

    test('old VoiceRoomUser payloads without couple fields parse safely', () {
      final legacy = VoiceRoomUser.fromJson({
        'id': 42,
        'username': 'legacy',
        'fullName': 'Legacy User',
        'avatarUrl': '',
      });
      expect(legacy.couplePartnerId, isNull);
      expect(legacy.coupleHeartPoints, 0);
      expect(legacy.coupleHeartLevel, 0);

      final copied = legacy.copyWith(fullName: 'Renamed');
      expect(copied.couplePartnerId, isNull);
      expect(copied.coupleHeartPoints, 0);
      expect(copied.coupleHeartLevel, 0);
    });

    test('VoiceRoomUser.fromJson and copyWith preserve couple fields', () {
      final u = VoiceRoomUser.fromJson({
        'id': 10,
        'username': 'a',
        'fullName': 'A',
        'avatarUrl': '',
        'couplePartnerId': 20,
        'coupleHeartPoints': 18500,
        'coupleHeartLevel': 4,
      });
      expect(u.couplePartnerId, 20);
      expect(u.coupleHeartPoints, 18500);
      expect(u.coupleHeartLevel, 4);

      final preserved = u.copyWith(charmPoints: 900);
      expect(preserved.couplePartnerId, 20);
      expect(preserved.coupleHeartPoints, 18500);
      expect(preserved.coupleHeartLevel, 4);

      final cleared = u.copyWith(clearCouple: true);
      expect(cleared.couplePartnerId, isNull);
      expect(cleared.coupleHeartPoints, 0);
      expect(cleared.coupleHeartLevel, 0);
    });
  });

  group('Pair detection for Normal and Video modes', () {
    test('normal mode detects host+8 and all 4 guest pairs simultaneously', () {
      final room = _buildRoom(
        host: _user(1, partnerId: 2, heartPoints: 150000, heartLevel: 6),
        seated: {
          8: _user(2, partnerId: 1, heartPoints: 150000, heartLevel: 6),
          0: _user(10, partnerId: 11, heartPoints: 0, heartLevel: 1),
          1: _user(11, partnerId: 10, heartPoints: 0, heartLevel: 1),
          2: _user(20, partnerId: 21, heartPoints: 1500, heartLevel: 2),
          3: _user(21, partnerId: 20, heartPoints: 1500, heartLevel: 2),
          4: _user(30, partnerId: 31, heartPoints: 6000, heartLevel: 3),
          5: _user(31, partnerId: 30, heartPoints: 6000, heartLevel: 3),
          6: _user(40, partnerId: 41, heartPoints: 55000, heartLevel: 5),
          7: _user(41, partnerId: 40, heartPoints: 55000, heartLevel: 5),
        },
        partnerSeatForOwner: true,
      );

      final pairs = resolveRoomCoupleHeartPairs(room);
      expect(pairs.keys, containsAll([
        'normal_host_8',
        'normal_0_1',
        'normal_2_3',
        'normal_4_5',
        'normal_6_7',
      ]));
      expect(pairs['normal_host_8']!.level, 6);
      expect(pairs['normal_0_1']!.level, 1);
      expect(pairs['normal_2_3']!.level, 2);
      expect(pairs['normal_4_5']!.level, 3);
      expect(pairs['normal_6_7']!.level, 5);
    });

    test('left/right partner order produces the same match', () {
      final leftFirst = resolveCoupleHeartPair(
        slotId: 'normal_0_1',
        left: _user(10, partnerId: 20, heartPoints: 16000, heartLevel: 4),
        right: _user(20, partnerId: 10, heartPoints: 16000, heartLevel: 4),
      );
      final rightFirst = resolveCoupleHeartPair(
        slotId: 'normal_0_1',
        left: _user(20, partnerId: 10, heartPoints: 16000, heartLevel: 4),
        right: _user(10, partnerId: 20, heartPoints: 16000, heartLevel: 4),
      );
      expect(leftFirst, isNotNull);
      expect(rightFirst, isNotNull);
      expect(leftFirst!.pairKey, rightFirst!.pairKey);
      expect(leftFirst.level, 4);
      expect(rightFirst.level, 4);
    });

    test('non-paired adjacent seats (1+2, 5+6) and non-mutual links do not match', () {
      final room = _buildRoom(
        host: _user(1),
        seated: {
          1: _user(10, partnerId: 11, heartPoints: 5000, heartLevel: 3),
          2: _user(11, partnerId: 10, heartPoints: 5000, heartLevel: 3),
          4: _user(20, partnerId: 21, heartPoints: 5000, heartLevel: 3),
          5: _user(21, partnerId: null),
        },
      );
      expect(resolveRoomCoupleHeartPairs(room), isEmpty);
    });

    test('host away/OUT, empty seat, and disabled owner partner seat suppress heart', () {
      final awayRoom = _buildRoom(
        host: _user(1, partnerId: 2, heartPoints: 5000, heartLevel: 3),
        seated: {
          8: _user(2, partnerId: 1, heartPoints: 5000, heartLevel: 3),
          0: _user(10, partnerId: 11, heartPoints: 5000, heartLevel: 3),
        },
        isHostInRoom: false,
      );
      expect(resolveRoomCoupleHeartPairs(awayRoom), isEmpty);

      final ownerSeatOff = _buildRoom(
        host: _user(1, partnerId: 2, heartPoints: 5000, heartLevel: 3),
        seated: {
          8: _user(2, partnerId: 1, heartPoints: 5000, heartLevel: 3),
        },
        partnerSeatForOwner: false,
        isHostInRoom: true,
      );
      expect(resolveRoomCoupleHeartPairs(ownerSeatOff), isEmpty);
    });

    test('video mode detects all 6 pairs (host+0, 1+2, 3+4, 5+6, 7+8, 9+10)', () {
      final room = _buildRoom(
        roomMode: 'Video',
        host: _user(1, partnerId: 2, heartPoints: 1000, heartLevel: 2),
        seated: {
          0: _user(2, partnerId: 1, heartPoints: 1000, heartLevel: 2),
          1: _user(3, partnerId: 4, heartPoints: 5000, heartLevel: 3),
          2: _user(4, partnerId: 3, heartPoints: 5000, heartLevel: 3),
          3: _user(5, partnerId: 6, heartPoints: 15000, heartLevel: 4),
          4: _user(6, partnerId: 5, heartPoints: 15000, heartLevel: 4),
          5: _user(7, partnerId: 8, heartPoints: 50000, heartLevel: 5),
          6: _user(8, partnerId: 7, heartPoints: 50000, heartLevel: 5),
          7: _user(9, partnerId: 10, heartPoints: 150000, heartLevel: 6),
          8: _user(10, partnerId: 9, heartPoints: 150000, heartLevel: 6),
          9: _user(11, partnerId: 12, heartPoints: 100, heartLevel: 1),
          10: _user(12, partnerId: 11, heartPoints: 100, heartLevel: 1),
        },
      );
      final pairs = resolveRoomCoupleHeartPairs(room);
      expect(pairs.length, 6);
      expect(pairs['video_host_0']!.level, 2);
      expect(pairs['video_1_2']!.level, 3);
      expect(pairs['video_3_4']!.level, 4);
      expect(pairs['video_5_6']!.level, 5);
      expect(pairs['video_7_8']!.level, 6);
      expect(pairs['video_9_10']!.level, 1);
    });
  });

  group('Live room couple update reducer (points upgrade, breakup, seat move)', () {
    test('updates host and seated users live, clears on breakup, and ignores other rooms', () {
      var room = _buildRoom(
        host: _user(1, partnerId: 2, heartPoints: 1200, heartLevel: 2),
        seated: {
          8: _user(2, partnerId: 1, heartPoints: 1200, heartLevel: 2),
          0: _user(10, partnerId: 11, heartPoints: 500, heartLevel: 1),
          1: _user(11, partnerId: 10, heartPoints: 500, heartLevel: 1),
        },
      );

      // Wrong room ID is ignored.
      expect(
        applyCoupleUpdatesToRoom(room, {
          'roomId': '999',
          'users': [
            {'userId': 10, 'couplePartnerId': null, 'coupleHeartPoints': 0, 'coupleHeartLevel': 0},
          ],
        }),
        isNull,
      );

      // Live points increase evolves Level 1 -> Level 5 immediately.
      room = applyCoupleUpdatesToRoom(room, {
        'roomId': '77',
        'users': [
          {'userId': 10, 'couplePartnerId': 11, 'coupleHeartPoints': 52000, 'coupleHeartLevel': 5},
          {'userId': 11, 'couplePartnerId': 10, 'coupleHeartPoints': 52000, 'coupleHeartLevel': 5},
        ],
      })!;
      var pairs = resolveRoomCoupleHeartPairs(room);
      expect(pairs['normal_0_1']!.level, 5);
      expect(pairs['normal_0_1']!.points, 52000);
      expect(pairs['normal_host_8']!.level, 2);

      // Breakup clears partner -> guest couple heart disappears immediately.
      room = applyCoupleUpdatesToRoom(room, {
        'roomId': '77',
        'users': [
          {'userId': 10, 'couplePartnerId': null, 'coupleHeartPoints': 0, 'coupleHeartLevel': 0},
          {'userId': 11, 'couplePartnerId': null, 'coupleHeartPoints': 0, 'coupleHeartLevel': 0},
        ],
      })!;
      pairs = resolveRoomCoupleHeartPairs(room);
      expect(pairs.containsKey('normal_0_1'), isFalse);
      expect(pairs.containsKey('normal_host_8'), isTrue);

      // Partner moves off seat 8 -> host/partner heart disappears immediately.
      final movedSeats = List<VoiceSeat>.from(room.seats);
      movedSeats[8] = movedSeats[8].copyWith(clearUser: true);
      movedSeats[3] = movedSeats[3].copyWith(
        user: _user(2, partnerId: 1, heartPoints: 1200, heartLevel: 2),
      );
      room = room.copyWith(seats: movedSeats);
      expect(resolveRoomCoupleHeartPairs(room), isEmpty);
    });
  });

  group('Entrance tracker lifecycle', () {
    test('plays once on adjacency, does not replay on refresh/upgrade, replays after separating', () {
      final tracker = CoupleHeartEntranceTracker();
      final t0 = DateTime(2027, 1, 2, 10, 0, 0);
      const pairL1 = CoupleHeartPair(
        slotId: 'normal_0_1',
        pairKey: '10_20',
        points: 100,
        level: 1,
      );
      const pairL3 = CoupleHeartPair(
        slotId: 'normal_0_1',
        pairKey: '10_20',
        points: 5000,
        level: 3,
      );

      tracker.syncActivePairs({'normal_0_1': pairL1}, now: t0);
      expect(tracker.progressFor(pairL1, now: t0), 0.0);
      expect(
        tracker.progressFor(pairL1, now: t0.add(const Duration(milliseconds: 750))),
        closeTo(0.5, 0.01),
      );

      // Re-sync after 2s with evolved level -> stays completed (1.0), never replays.
      final t2 = t0.add(const Duration(seconds: 2));
      tracker.syncActivePairs({'normal_0_1': pairL3}, now: t2);
      expect(tracker.progressFor(pairL3, now: t2), 1.0);

      // Separate (one partner leaves), then become adjacent again -> replays from 0.0.
      final t3 = t0.add(const Duration(seconds: 3));
      tracker.syncActivePairs(const {}, now: t3);
      final t4 = t0.add(const Duration(seconds: 4));
      tracker.syncActivePairs({'normal_0_1': pairL3}, now: t4);
      expect(tracker.progressFor(pairL3, now: t4), 0.0);
    });
  });

  group('Floating heart & curved ribbon tail geometry', () {
    test('heart floats above center, left tail curves down, right tail curves up, and tails stay short of avatars', () {
      const slotSpecs = [
        // (name, size, compact, isHostPair, avatarLeftEdgeX, avatarRightEdgeX)
        ('normal', Size(35, 42), false, false, -4.0, 39.0),
        ('host', Size(26, 52), false, true, -11.0, 37.0),
        ('video', Size(32, 29), true, false, -2.5, 34.5),
      ];

      for (final (name, size, compact, isHostPair, avatarLeftX, avatarRightX) in slotSpecs) {
        double? prevSpan;
        for (int level = 1; level <= 6; level++) {
          final layout = computeCoupleHeartLayout(
            size,
            level: level,
            compact: compact,
            isHostPair: isHostPair,
          );

          // Floats slightly above vertical midpoint.
          expect(
            layout.center.dy,
            lessThan(size.height / 2),
            reason: '$name L$level should float above center',
          );
          // Left ribbon curves downward; right ribbon curves upward.
          expect(
            layout.leftTip.dy,
            greaterThan(layout.center.dy),
            reason: '$name L$level left tail must curve downward',
          );
          expect(
            layout.rightTip.dy,
            lessThan(layout.center.dy),
            reason: '$name L$level right tail must curve upward',
          );
          // Ribbons must NOT reach either avatar edge (at least 4dp clearance).
          expect(
            layout.leftTip.dx,
            greaterThan(avatarLeftX + 4.0),
            reason: '$name L$level left tail must stay well short of left avatar',
          );
          expect(
            layout.rightTip.dx,
            lessThan(avatarRightX - 4.0),
            reason: '$name L$level right tail must stay well short of right avatar',
          );
          // Ribbon tips stay clear of bottom seat labels.
          expect(
            layout.leftTip.dy,
            lessThan(size.height),
            reason: '$name L$level left tail must stay above seat labels',
          );
          if (prevSpan != null) {
            expect(layout.tailHalfSpan, greaterThanOrEqualTo(prevSpan));
          }
          prevSpan = layout.tailHalfSpan;
        }
      }
    });
  });

  group('Widget clock sharing, Reduce Motion, tap pass-through, and responsive layout widths', () {
    testWidgets('all 6 levels render during entrance, steady, and speaking without blocking seat taps',
        (tester) async {
      final tracker = CoupleHeartEntranceTracker();
      int leftTaps = 0;
      int rightTaps = 0;

      for (int level = 1; level <= 6; level++) {
        final pair = CoupleHeartPair(
          slotId: 'normal_0_1',
          pairKey: '100_${200 + level}',
          points: kCoupleHeartThresholds[level - 1].minPoints,
          level: level,
        );
        tracker.syncActivePairs({'normal_0_1': pair});

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 135,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      GestureDetector(
                        key: const ValueKey('left_seat'),
                        onTap: () => leftTaps++,
                        child: _seatPlaceholder(seatWidth: 50, avatarSize: 42, labelHeight: 19),
                      ),
                      SizedBox(
                        width: 35,
                        height: 42,
                        child: IgnorePointer(
                          child: VoiceRoomCoupleHeartConnector(
                            pair: pair,
                            entranceTracker: tracker,
                            speakingEnergy: level.isEven ? 0.85 : 0.0,
                          ),
                        ),
                      ),
                      GestureDetector(
                        key: const ValueKey('right_seat'),
                        onTap: () => rightTaps++,
                        child: _seatPlaceholder(seatWidth: 50, avatarSize: 42, labelHeight: 19),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump(const Duration(milliseconds: 1000));
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.byKey(const ValueKey('left_seat')));
      await tester.tap(find.byKey(const ValueKey('right_seat')));
      expect(leftTaps, 1);
      expect(rightTaps, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(CoupleHeartClock.instance.refCount, 0);
    });

    testWidgets('multiple connectors share one CoupleHeartClock and respect Reduce Motion',
        (tester) async {
      final tracker = CoupleHeartEntranceTracker();
      const pairA = CoupleHeartPair(
        slotId: 'normal_0_1',
        pairKey: '1_2',
        points: 5000,
        level: 3,
      );
      const pairB = CoupleHeartPair(
        slotId: 'normal_2_3',
        pairKey: '3_4',
        points: 150000,
        level: 6,
      );
      tracker.syncActivePairs({'normal_0_1': pairA, 'normal_2_3': pairB});

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 35,
                  height: 42,
                  child: VoiceRoomCoupleHeartConnector(
                    pair: pairA,
                    entranceTracker: tracker,
                  ),
                ),
                SizedBox(
                  width: 35,
                  height: 42,
                  child: VoiceRoomCoupleHeartConnector(
                    pair: pairB,
                    entranceTracker: tracker,
                    speakingEnergy: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(CoupleHeartClock.instance.refCount, 2);
      expect(CoupleHeartClock.instance.isTicking, isTrue);

      // Pausing all connectors stops the shared ticker cleanly.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 35,
                  height: 42,
                  child: VoiceRoomCoupleHeartConnector(
                    pair: pairA,
                    entranceTracker: tracker,
                    isPaused: true,
                  ),
                ),
                SizedBox(
                  width: 35,
                  height: 42,
                  child: VoiceRoomCoupleHeartConnector(
                    pair: pairB,
                    entranceTracker: tracker,
                    isPaused: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      expect(CoupleHeartClock.instance.refCount, 0);
      expect(CoupleHeartClock.instance.isTicking, isFalse);

      // Reduce Motion renders static heart without retaining the clock.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(reduceMotion: true),
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 35,
                height: 42,
                child: VoiceRoomCoupleHeartConnector(
                  pair: pairB,
                  entranceTracker: tracker,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(CoupleHeartClock.instance.refCount, 0);
      expect(CoupleHeartClock.instance.isTicking, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final width in const [360.0, 390.0, 412.0]) {
      testWidgets('no overflow for normal and compact video seat pairs at ${width.toInt()}dp',
          (tester) async {
        tester.view.devicePixelRatio = 2.0;
        tester.view.physicalSize = Size(width * 2.0, 800 * 2.0);
        addTearDown(tester.view.reset);

        final tracker = CoupleHeartEntranceTracker();
        final pairs = {
          'normal_host_8': const CoupleHeartPair(slotId: 'normal_host_8', pairKey: '1_2', points: 150000, level: 6),
          'normal_0_1': const CoupleHeartPair(slotId: 'normal_0_1', pairKey: '3_4', points: 0, level: 1),
          'normal_2_3': const CoupleHeartPair(slotId: 'normal_2_3', pairKey: '5_6', points: 15000, level: 4),
          'video_host_0': const CoupleHeartPair(slotId: 'video_host_0', pairKey: '1_2', points: 150000, level: 6),
          'video_1_2': const CoupleHeartPair(slotId: 'video_1_2', pairKey: '3_4', points: 5000, level: 3),
          'video_3_4': const CoupleHeartPair(slotId: 'video_3_4', pairKey: '5_6', points: 50000, level: 5),
        };
        tracker.syncActivePairs(pairs);

        Widget guestCluster(CoupleHeartPair p) {
          return SizedBox(
            width: 135.w,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _seatPlaceholder(seatWidth: 50.w, avatarSize: 42.w, labelHeight: 19.h),
                SizedBox(
                  width: 35.w,
                  height: 42.w,
                  child: VoiceRoomCoupleHeartConnector(pair: p, entranceTracker: tracker),
                ),
                _seatPlaceholder(seatWidth: 50.w, avatarSize: 42.w, labelHeight: 19.h),
              ],
            ),
          );
        }

        Widget videoPair(CoupleHeartPair p) {
          return SizedBox(
            width: 100.w,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _seatPlaceholder(seatWidth: 34.w, avatarSize: 29.w, labelHeight: 16.h),
                SizedBox(
                  width: 32.w,
                  height: 29.w,
                  child: VoiceRoomCoupleHeartConnector(
                    pair: p,
                    entranceTracker: tracker,
                    compact: true,
                  ),
                ),
                _seatPlaceholder(seatWidth: 34.w, avatarSize: 29.w, labelHeight: 16.h),
              ],
            ),
          );
        }

        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(360, 780),
            builder: (_, __) => MaterialApp(
              home: Scaffold(
                backgroundColor: const Color(0xFF2A2B30),
                body: SafeArea(
                  child: Column(
                    children: [
                      // Normal host + owner partner seat (174.w = 74.w + 26.w + 74.w)
                      Center(
                        child: SizedBox(
                          width: 174.w,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _seatPlaceholder(seatWidth: 74.w, avatarSize: 52.w, labelHeight: 20.h),
                              SizedBox(
                                width: 26.w,
                                height: 52.w,
                                child: VoiceRoomCoupleHeartConnector(
                                  pair: pairs['normal_host_8']!,
                                  entranceTracker: tracker,
                                  isHostPair: true,
                                ),
                              ),
                              _seatPlaceholder(seatWidth: 74.w, avatarSize: 52.w, labelHeight: 20.h),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: 14.h),
                      // Normal guest row (2 * 135.w + 35.w inside 10.w padding)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10.w),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            guestCluster(pairs['normal_0_1']!),
                            SizedBox(width: 35.w),
                            guestCluster(pairs['normal_2_3']!),
                          ],
                        ),
                      ),
                      SizedBox(height: 16.h),
                      // Video 3-pair row (3 * 100.w inside 10.w padding)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10.w),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            videoPair(pairs['video_host_0']!),
                            videoPair(pairs['video_1_2']!),
                            videoPair(pairs['video_3_4']!),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(VoiceRoomCoupleHeartConnector), findsNWidgets(6));
        expect(CoupleHeartClock.instance.refCount, 6);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(CoupleHeartClock.instance.refCount, 0);
      });
    }
  });
}
