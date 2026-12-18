import 'dart:math' as math;
import 'jackaroo_engine.dart';
import 'jackaroo_models.dart';

/// Layered utility AI for 2v2 Jackaroo bot players (partner & opponents).
///
/// Layer 1 (Perceive): Reads board distances, team home progress, and legal moves.
/// Layer 2 (Evaluate): Scores each candidate move via additive utility weights.
/// Layer 3 (Decide): Picks the top move with slight tie-breaking noise.
class JackarooAi {
  const JackarooAi({this.difficulty = JackarooAiDifficulty.smart});

  final JackarooAiDifficulty difficulty;

  JackarooMove? chooseMove(
    JackarooEngine engine,
    int player, {
    math.Random? rng,
  }) {
    final legal = engine.getLegalMoves(player);
    if (legal.isEmpty) return null;
    if (legal.length == 1) return legal.first;

    final myTeam = JackarooEngine.teamOf(player);
    final controlledOwner = engine.controlledOwnerFor(player);
    final controlledTrackCount = engine.marbles
        .where((m) => m.owner == controlledOwner && m.zone == MarbleZone.track)
        .length;

    double bestScore = -1e9;
    JackarooMove bestMove = legal.first;
    final rand = rng ?? math.Random();
    final jitterScale = difficulty == JackarooAiDifficulty.casual ? 18.0 : 4.0;

    for (final mv in legal) {
      double score = _evaluateMove(
        engine: engine,
        move: mv,
        myTeam: myTeam,
        controlledOwner: controlledOwner,
        controlledTrackCount: controlledTrackCount,
      );
      score += (rand.nextDouble() - 0.5) * jitterScale;
      if (score > bestScore) {
        bestScore = score;
        bestMove = mv;
      }
    }

    return bestMove;
  }

  double _evaluateMove({
    required JackarooEngine engine,
    required JackarooMove move,
    required int myTeam,
    required int controlledOwner,
    required int controlledTrackCount,
  }) {
    double score = 0;

    // 1. Burn card evaluation (pick least valuable card to discard)
    if (move.type == JackarooMoveType.burnCard) {
      return -_cardKeepValue(move.card);
    }

    // 2. Capture rewards / penalties (never kill teammate!)
    for (final capId in move.capturedMarbleIds) {
      final victim = engine.marbles[capId];
      if (JackarooEngine.teamOf(victim.owner) == myTeam) {
        score -= 220; // Strongly avoid capturing own partner or self
      } else {
        // Huge reward for killing opponents close to their Home!
        final victimDist = engine.distanceToHomeGate(victim);
        final progressBonus = (JackarooEngine.trackLength - victimDist) * 0.9;
        score += 85 + progressBonus;
      }
    }

    // 3. Move-type specific tactics
    switch (move.type) {
      case JackarooMoveType.deployFromBase:
        // Getting marbles out early is critical; prefer Ace over King if both deploy
        score += controlledTrackCount == 0
            ? 125
            : (controlledTrackCount == 1 ? 80 : 45);
        if (move.card.rank == JackarooRank.king) {
          score -= 8; // Slightly prefer keeping King for 13 kill-through
        }
        break;

      case JackarooMoveType.moveBackward:
        final m = engine.marbles[move.marbleId!];
        final start = JackarooEngine.startCell(m.owner);
        // Classic Jackaroo shortcut: 4-back right from base puts marble 2 steps behind Home gate!
        if (m.trackIndex == start ||
            (m.trackIndex - start + JackarooEngine.trackLength) %
                    JackarooEngine.trackLength <=
                3) {
          score += 135;
        } else {
          score -= 12; // Generally avoid going backwards when mid-track
        }
        break;

      case JackarooMoveType.moveForward:
      case JackarooMoveType.kingKillMove:
        final m = engine.marbles[move.marbleId!];
        final isMyTeamMarble = JackarooEngine.teamOf(m.owner) == myTeam;

        if (move.targetHomeIndex != null) {
          // Entering or advancing deep into safe Home lane!
          score += 130 + (move.targetHomeIndex! * 22);
          // Check if this wins the match!
          final teamHomeCount = engine.countHomeMarblesForTeam(myTeam);
          if (m.zone != MarbleZone.home &&
              teamHomeCount + 1 == JackarooEngine.marblesPerPlayer * 2) {
            score += 5000;
          }
        } else if (isMyTeamMarble && move.targetTrackIndex != null) {
          final beforeDist = engine.distanceToHomeGate(m);
          final afterDist = (JackarooEngine.homeGateCell(m.owner) -
                  move.targetTrackIndex! +
                  JackarooEngine.trackLength) %
              JackarooEngine.trackLength;
          final progress = beforeDist - afterDist;
          score += progress * 1.6;
          // Avoid overshooting home gate if we were very close
          if (beforeDist <= 10 && afterDist > 55) {
            score -= 65;
          }
          // Bonus for moving a marble off startCell so another can deploy
          if (m.isBaseProtected && controlledTrackCount < 3) {
            score += 18;
          }
        } else if (!isMyTeamMarble && move.targetTrackIndex != null) {
          // Card 5 used on an opponent marble!
          final beforeDist = engine.distanceToHomeGate(m);
          final afterDist = (JackarooEngine.homeGateCell(m.owner) -
                  move.targetTrackIndex! +
                  JackarooEngine.trackLength) %
              JackarooEngine.trackLength;
          // Pushing an opponent PAST their home gate is a killer tactical play!
          if (beforeDist <= 4 && afterDist > 50) {
            score += 110;
          } else {
            // Otherwise helping an opponent move forward is bad unless it causes a capture
            score -= 25;
          }
        }
        break;

      case JackarooMoveType.splitSeven:
        score += 15; // Split-7 is flexible
        if (move.targetHomeIndex != null) {
          score += 125 + move.targetHomeIndex! * 20;
        }
        if (move.secondTargetHomeIndex != null) {
          score += 125 + move.secondTargetHomeIndex! * 20;
        }
        final mA = engine.marbles[move.marbleId!];
        final mB = engine.marbles[move.secondMarbleId!];
        if (move.targetTrackIndex != null) {
          final bA = engine.distanceToHomeGate(mA);
          final aA = (JackarooEngine.homeGateCell(mA.owner) -
                  move.targetTrackIndex! +
                  JackarooEngine.trackLength) %
              JackarooEngine.trackLength;
          score += (bA - aA) * 1.4;
        }
        if (move.secondTargetTrackIndex != null) {
          final bB = engine.distanceToHomeGate(mB);
          final aB = (JackarooEngine.homeGateCell(mB.owner) -
                  move.secondTargetTrackIndex! +
                  JackarooEngine.trackLength) %
              JackarooEngine.trackLength;
          score += (bB - aB) * 1.4;
        }
        break;

      case JackarooMoveType.swapJack:
        final myM = engine.marbles[move.marbleId!];
        final otherM = engine.marbles[move.secondMarbleId!];
        final myBefore = engine.distanceToHomeGate(myM);
        final myAfter = (JackarooEngine.homeGateCell(myM.owner) -
                otherM.trackIndex +
                JackarooEngine.trackLength) %
            JackarooEngine.trackLength;
        final gain = myBefore - myAfter;

        if (JackarooEngine.teamOf(otherM.owner) == myTeam) {
          // Swapping with partner only if net team progress is positive
          final partnerBefore = engine.distanceToHomeGate(otherM);
          final partnerAfter = (JackarooEngine.homeGateCell(otherM.owner) -
                  myM.trackIndex +
                  JackarooEngine.trackLength) %
              JackarooEngine.trackLength;
          score += (gain + (partnerBefore - partnerAfter)) * 1.2 - 10;
        } else {
          // Swapping with opponent: great if we jump forward AND push them back!
          final oppBefore = engine.distanceToHomeGate(otherM);
          final oppAfter = (JackarooEngine.homeGateCell(otherM.owner) -
                  myM.trackIndex +
                  JackarooEngine.trackLength) %
              JackarooEngine.trackLength;
          final oppLoss = oppAfter - oppBefore;
          score += gain * 1.7 + oppLoss * 1.3;
        }
        break;

      case JackarooMoveType.tenBurnNext:
        // Useful disruption, especially if next player is an opponent
        final nextPlayer = (move.playerIndex + 1) % JackarooEngine.playerCount;
        final isNextOpponent = JackarooEngine.teamOf(nextPlayer) != myTeam;
        score += isNextOpponent ? 32 : -40;
        break;

      case JackarooMoveType.burnCard:
        break;
    }

    return score;
  }

  /// Higher value = card we prefer to KEEP rather than burn.
  double _cardKeepValue(JackarooCard card) {
    switch (card.rank) {
      case JackarooRank.king:
        return 100;
      case JackarooRank.ace:
        return 95;
      case JackarooRank.jack:
        return 85;
      case JackarooRank.four:
        return 80;
      case JackarooRank.seven:
        return 75;
      case JackarooRank.ten:
        return 65;
      case JackarooRank.five:
        return 55;
      case JackarooRank.queen:
        return 50;
      case JackarooRank.nine:
        return 35;
      case JackarooRank.eight:
        return 30;
      case JackarooRank.six:
        return 25;
      case JackarooRank.three:
        return 20;
      case JackarooRank.two:
        return 15;
    }
  }
}

enum JackarooAiDifficulty { casual, smart }
