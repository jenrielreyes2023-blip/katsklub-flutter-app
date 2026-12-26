import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/games/uno/uno_engine.dart';
import 'package:katsklub_flutter/games/uno/uno_models.dart';

bool _verifyZoneInvariant(UnoEngine e) {
  final seen = <int>{};
  int total = 0;
  void scan(List<UnoCard> list) {
    for (final c in list) {
      total++;
      seen.add(c.id);
    }
  }

  scan(e.drawPile);
  for (final h in e.hands) {
    scan(h);
  }
  scan(e.limbo);
  scan(e.discardPile);
  return total == UnoEngine.deckSize && seen.length == UnoEngine.deckSize;
}

void main() {
  test('10,000 random legal turns maintain 108-card single-zone invariant', () {
    for (final mode in [2, 4]) {
      int seed = mode * 1000 + 7;
      var engine = UnoEngine(maxPlayers: mode, seed: seed);
      expect(_verifyZoneInvariant(engine), isTrue);

      for (int turn = 0; turn < 5000; turn++) {
        if (engine.winnerSeat != null) {
          seed += 19;
          engine = UnoEngine(maxPlayers: mode, seed: seed);
          expect(_verifyZoneInvariant(engine), isTrue);
        }

        final p = engine.currentPlayer;
        if (engine.unoVulnerableSeat != null &&
            engine.unoVulnerableSeat != p &&
            turn % 3 == 0) {
          final catchRes = engine.catchUno(p);
          expect(catchRes.ok, isTrue);
          expect(_verifyZoneInvariant(engine), isTrue);
        }

        final plan = engine.chooseAiAction(p, smart: true);
        expect(plan, isNotNull);
        if (plan!.action == 'play') {
          if (plan.shouldCallUno) engine.callUno(p);
          final res = engine.playCard(
            p,
            plan.cardId!,
            chosenColor: plan.chosenColor,
          );
          expect(res.ok, isTrue, reason: res.error);
        } else if (plan.action == 'draw') {
          final res = engine.drawFromDeck(p);
          expect(res.ok, isTrue, reason: res.error);
        } else {
          final res = engine.passTurn(p);
          expect(res.ok, isTrue, reason: res.error);
        }
        expect(_verifyZoneInvariant(engine), isTrue);
      }
    }
  });

  test('Same seed replays deterministically', () {
    List<int> run(int seed) {
      final e = UnoEngine(maxPlayers: 4, seed: seed);
      for (int i = 0; i < 35 && e.winnerSeat == null; i++) {
        final p = e.currentPlayer;
        final plan = e.chooseAiAction(p)!;
        if (plan.action == 'play') {
          if (plan.shouldCallUno) e.callUno(p);
          e.playCard(p, plan.cardId!, chosenColor: plan.chosenColor);
        } else if (plan.action == 'draw') {
          e.drawFromDeck(p);
        } else {
          e.passTurn(p);
        }
      }
      return [
        e.currentPlayer,
        e.direction,
        e.activeColor.index,
        ...e.discardPile.map((c) => c.id),
      ];
    }

    expect(run(77777), equals(run(77777)));
  });
}
