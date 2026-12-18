import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/games/jackaroo/jackaroo_ai.dart';
import 'package:katsklub_flutter/games/jackaroo/jackaroo_engine.dart';
import 'package:katsklub_flutter/games/jackaroo/jackaroo_models.dart';

void main() {
  group('JackarooEngine Standard 2v2 Rules', () {
    test('Initial 4-4-5 deal maintains exact 52-card zone invariants', () {
      final engine = JackarooEngine(seed: 12345);
      expect(engine.verifyCardInvariants(), isTrue);
      for (int p = 0; p < 4; p++) {
        expect(engine.hands[p].length, 4);
      }
      expect(engine.drawPile.length, 36);
      expect(engine.discardPile.length, 0);
      expect(engine.marbles.length, 16);
    });

    test('Same seed + deterministic AI replays to exact same state hash', () {
      int runMatch(int seed) {
        final engine = JackarooEngine(seed: seed);
        const ai = JackarooAi(difficulty: JackarooAiDifficulty.smart);
        final aiRng = math.Random(seed + 999);
        for (int turn = 0; turn < 250 && engine.winningTeam == null; turn++) {
          final mv = ai.chooseMove(engine, engine.currentPlayer, rng: aiRng);
          expect(mv, isNotNull);
          engine.applyMove(mv!);
          expect(engine.verifyCardInvariants(), isTrue);
        }
        return engine.computeStateHash();
      }

      expect(runMatch(777), equals(runMatch(777)));
      expect(runMatch(777), isNot(equals(runMatch(778))));
    });

    test('Stress test: 2000+ AI turns keep card invariants & complete games cleanly', () {
      const ai = JackarooAi(difficulty: JackarooAiDifficulty.smart);
      int totalTurns = 0;
      int completedGames = 0;

      for (int seed = 1; seed <= 12; seed++) {
        final engine = JackarooEngine(seed: seed * 101);
        final aiRng = math.Random(seed * 313);
        for (int t = 0; t < 400 && engine.winningTeam == null; t++) {
          final mv = ai.chooseMove(engine, engine.currentPlayer, rng: aiRng);
          expect(mv, isNotNull);
          engine.applyMove(mv!);
          expect(engine.verifyCardInvariants(), isTrue);
          totalTurns++;
        }
        if (engine.winningTeam != null) completedGames++;
      }

      expect(totalTurns, greaterThan(1500));
      expect(completedGames, greaterThan(0));
    });

    test('Ace deploys with base protection, 4-back shortcut reaches behind Home gate, then enters Home', () {
      final engine = JackarooEngine(seed: 1);
      final ace = const JackarooCard(id: 0, suit: JackarooSuit.spades, rank: JackarooRank.ace);
      final four = const JackarooCard(id: 3, suit: JackarooSuit.spades, rank: JackarooRank.four);
      final three = const JackarooCard(id: 2, suit: JackarooSuit.spades, rank: JackarooRank.three);

      // Put ace, four, three into P0's hand cleanly by swapping from zones
      _injectHand(engine, 0, [ace, four, three]);

      // 1) Deploy marble 0 onto startCell(0) = 0 with base protection
      final deploy = engine
          .getLegalMovesForCard(0, ace)
          .firstWhere((m) => m.type == JackarooMoveType.deployFromBase);
      engine.applyMove(deploy);
      expect(engine.marbles[0].zone, MarbleZone.track);
      expect(engine.marbles[0].trackIndex, 0);
      expect(engine.marbles[0].isBaseProtected, isTrue);

      // 2) Play 4 backward from 0 -> 72 (2 steps behind homeGate 74!)
      engine.currentPlayer = 0;
      final back4 = engine
          .getLegalMovesForCard(0, four)
          .firstWhere((m) => m.type == JackarooMoveType.moveBackward);
      engine.applyMove(back4);
      expect(engine.marbles[0].trackIndex, 72);
      expect(engine.marbles[0].isBaseProtected, isFalse);

      // 3) Play 3 forward from 72 -> 73 -> 74(gate) -> home[0]!
      engine.currentPlayer = 0;
      final enterHome = engine
          .getLegalMovesForCard(0, three)
          .firstWhere((m) => m.targetHomeIndex == 0);
      final res = engine.applyMove(enterHome);
      expect(res.enteredHome, isTrue);
      expect(engine.marbles[0].zone, MarbleZone.home);
      expect(engine.marbles[0].homeIndex, 0);
    });

    test('Card 10 forces next player to burn, and Card J refuses protected base marbles', () {
      final engine = JackarooEngine(seed: 2);
      final ten = const JackarooCard(id: 9, suit: JackarooSuit.spades, rank: JackarooRank.ten);
      final jack = const JackarooCard(id: 10, suit: JackarooSuit.spades, rank: JackarooRank.jack);

      _injectHand(engine, 0, [ten, jack]);

      // Place P0 marble at 10 (unprotected) and P1 marble at 19 (base protected)
      engine.marbles[0] = engine.marbles[0].copyWith(
        zone: MarbleZone.track,
        trackIndex: 10,
        isBaseProtected: false,
      );
      engine.marbles[4] = engine.marbles[4].copyWith(
        zone: MarbleZone.track,
        trackIndex: 19,
        isBaseProtected: true,
      );

      // Jack CANNOT swap with protected base marble!
      expect(engine.getLegalMovesForCard(0, jack), isEmpty);

      // Once unprotected, Jack CAN swap!
      engine.marbles[4] = engine.marbles[4].copyWith(isBaseProtected: false);
      final swapMoves = engine.getLegalMovesForCard(0, jack);
      expect(swapMoves.length, 1);
      expect(swapMoves.first.type, JackarooMoveType.swapJack);

      // Playing 10 burn forces P1 to burn on next turn
      final tenBurn = engine
          .getLegalMovesForCard(0, ten)
          .firstWhere((m) => m.type == JackarooMoveType.tenBurnNext);
      engine.applyMove(tenBurn);
      expect(engine.currentPlayer, 1);
      expect(engine.mustBurnCurrentTurn, isTrue);
      final p1Moves = engine.getLegalMoves(1);
      expect(p1Moves.every((m) => m.type == JackarooMoveType.burnCard), isTrue);
    });

    test('King 13 kills every unprotected marble in its path', () {
      final engine = JackarooEngine(seed: 3);
      final king = const JackarooCard(id: 12, suit: JackarooSuit.spades, rank: JackarooRank.king);
      _injectHand(engine, 0, [king]);

      engine.marbles[0] = engine.marbles[0].copyWith(
        zone: MarbleZone.track,
        trackIndex: 5,
        isBaseProtected: false,
      );
      // Put two opponent marbles along 5..18
      engine.marbles[4] = engine.marbles[4].copyWith(
        zone: MarbleZone.track,
        trackIndex: 9,
        isBaseProtected: false,
      );
      engine.marbles[12] = engine.marbles[12].copyWith(
        zone: MarbleZone.track,
        trackIndex: 15,
        isBaseProtected: false,
      );

      final k13 = engine
          .getLegalMovesForCard(0, king)
          .firstWhere((m) => m.type == JackarooMoveType.kingKillMove);
      expect(k13.capturedMarbleIds, containsAll([4, 12]));
      engine.applyMove(k13);
      expect(engine.marbles[0].trackIndex, 18);
      expect(engine.marbles[4].zone, MarbleZone.kennel);
      expect(engine.marbles[12].zone, MarbleZone.kennel);
    });

    test('Card 7 split moves two marbles and Partner Help activates when Home is full', () {
      final engine = JackarooEngine(seed: 4);
      final seven = const JackarooCard(id: 6, suit: JackarooSuit.spades, rank: JackarooRank.seven);
      _injectHand(engine, 0, [seven]);

      engine.marbles[0] = engine.marbles[0].copyWith(zone: MarbleZone.track, trackIndex: 10);
      engine.marbles[1] = engine.marbles[1].copyWith(zone: MarbleZone.track, trackIndex: 25);

      final splits = engine
          .getLegalMovesForCard(0, seven)
          .where((m) => m.type == JackarooMoveType.splitSeven && m.marbleId == 0 && m.secondMarbleId == 1 && m.steps == 3)
          .toList();
      expect(splits.length, 1);
      engine.applyMove(splits.first);
      expect(engine.marbles[0].trackIndex, 13);
      expect(engine.marbles[1].trackIndex, 29);

      // Fill all 4 of P0's marbles in Home -> P0 should now control Partner (Seat 2)
      for (int s = 0; s < 4; s++) {
        engine.marbles[s] = engine.marbles[s].copyWith(
          zone: MarbleZone.home,
          trackIndex: -1,
          homeIndex: s,
        );
      }
      expect(engine.controlledOwnerFor(0), 2);
    });
  });
}

void _injectHand(JackarooEngine engine, int player, List<JackarooCard> targetCards) {
  final targetIds = targetCards.map((c) => c.id).toSet();
  // Return player's current hand to drawPile first
  engine.drawPile.addAll(engine.hands[player]);
  engine.hands[player].clear();

  // Pull exact requested card instances from wherever they live
  for (final id in targetIds) {
    JackarooCard? found;
    for (final zone in [engine.drawPile, engine.discardPile, ...engine.hands]) {
      final idx = zone.indexWhere((c) => c.id == id);
      if (idx != -1) {
        found = zone.removeAt(idx);
        break;
      }
    }
    if (found != null) {
      engine.hands[player].add(found);
    }
  }
}
