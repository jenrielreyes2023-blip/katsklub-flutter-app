import 'package:flutter/material.dart';

/// Suit of a standard 52-card Jackaroo deck.
enum JackarooSuit { spades, hearts, diamonds, clubs }

/// Rank of a standard 52-card Jackaroo deck.
enum JackarooRank {
  ace,
  two,
  three,
  four,
  five,
  six,
  seven,
  eight,
  nine,
  ten,
  jack,
  queen,
  king,
}

/// Immutable playing card instance with a unique [id] (0..51).
/// Every card lives in exactly one zone at all times.
class JackarooCard {
  const JackarooCard({
    required this.id,
    required this.suit,
    required this.rank,
  });

  final int id;
  final JackarooSuit suit;
  final JackarooRank rank;

  String get rankLabel {
    switch (rank) {
      case JackarooRank.ace:
        return 'A';
      case JackarooRank.two:
        return '2';
      case JackarooRank.three:
        return '3';
      case JackarooRank.four:
        return '4';
      case JackarooRank.five:
        return '5';
      case JackarooRank.six:
        return '6';
      case JackarooRank.seven:
        return '7';
      case JackarooRank.eight:
        return '8';
      case JackarooRank.nine:
        return '9';
      case JackarooRank.ten:
        return '10';
      case JackarooRank.jack:
        return 'J';
      case JackarooRank.queen:
        return 'Q';
      case JackarooRank.king:
        return 'K';
    }
  }

  String get suitSymbol {
    switch (suit) {
      case JackarooSuit.spades:
        return '♠';
      case JackarooSuit.hearts:
        return '♥';
      case JackarooSuit.diamonds:
        return '♦';
      case JackarooSuit.clubs:
        return '♣';
    }
  }

  bool get isRed =>
      suit == JackarooSuit.hearts || suit == JackarooSuit.diamonds;

  String get shortRuleHint {
    switch (rank) {
      case JackarooRank.ace:
        return 'Base Out / +1 / +11';
      case JackarooRank.four:
        return 'Move 4 Back';
      case JackarooRank.five:
        return 'Any Marble +5';
      case JackarooRank.seven:
        return 'Move 7 or Split';
      case JackarooRank.ten:
        return '+10 or Burn Next';
      case JackarooRank.jack:
        return 'Swap Marbles';
      case JackarooRank.queen:
        return 'Move 12';
      case JackarooRank.king:
        return 'Base Out / 13 Kill';
      default:
        return 'Move ${baseForwardSteps ?? 0}';
    }
  }

  int? get baseForwardSteps {
    switch (rank) {
      case JackarooRank.two:
        return 2;
      case JackarooRank.three:
        return 3;
      case JackarooRank.six:
        return 6;
      case JackarooRank.eight:
        return 8;
      case JackarooRank.nine:
        return 9;
      case JackarooRank.ten:
        return 10;
      case JackarooRank.queen:
        return 12;
      case JackarooRank.king:
        return 13;
      default:
        return null;
    }
  }

  @override
  String toString() => '$rankLabel$suitSymbol(#$id)';
}

/// Location zone of a marble on the board.
enum MarbleZone { kennel, track, home }

/// A single marble belonging to one of the 4 players.
class JackarooMarble {
  const JackarooMarble({
    required this.id,
    required this.owner,
    required this.slotIndex,
    required this.zone,
    this.trackIndex = -1,
    this.homeIndex = -1,
    this.isBaseProtected = false,
  });

  /// Unique marble ID: `owner * 4 + slotIndex` (0..15).
  final int id;

  /// Player index 0..3.
  final int owner;

  /// 0..3 slot inside player's kennel.
  final int slotIndex;

  final MarbleZone zone;

  /// 0..75 when [zone] == [MarbleZone.track], else -1.
  final int trackIndex;

  /// 0..3 when [zone] == [MarbleZone.home], else -1.
  final int homeIndex;

  /// True only while sitting on the owner's start cell immediately after
  /// deploying from kennel. Protected marbles cannot be killed, swapped,
  /// moved by opponents, or passed over.
  final bool isBaseProtected;

  JackarooMarble copyWith({
    MarbleZone? zone,
    int? trackIndex,
    int? homeIndex,
    bool? isBaseProtected,
  }) {
    return JackarooMarble(
      id: id,
      owner: owner,
      slotIndex: slotIndex,
      zone: zone ?? this.zone,
      trackIndex: trackIndex ?? this.trackIndex,
      homeIndex: homeIndex ?? this.homeIndex,
      isBaseProtected: isBaseProtected ?? this.isBaseProtected,
    );
  }
}

/// Profile metadata for each of the 4 seats around the Jackaroo table.
class JackarooSeatProfile {
  const JackarooSeatProfile({
    required this.seatIndex,
    required this.name,
    required this.isHuman,
    required this.color,
    required this.accentColor,
    this.avatarUrl = '',
    this.avatarFrame,
  });

  final int seatIndex;
  final String name;
  final bool isHuman;
  final Color color;
  final Color accentColor;
  final String avatarUrl;
  final String? avatarFrame;

  /// Team 0 = Seats 0 & 2 (South & North). Team 1 = Seats 1 & 3 (West & East).
  int get teamIndex => seatIndex % 2;
}

/// Types of legal moves in Standard Jackaroo 2v2.
enum JackarooMoveType {
  deployFromBase, // A or K: bring marble out to startCell
  moveForward,    // A(+1/+11), 2, 3, 5(any), 6, 7, 8, 9, 10, Q(12)
  moveBackward,   // 4: move backward 4 steps
  kingKillMove,   // K: move 13 steps killing all unprotected marbles in path
  splitSeven,     // 7: split 7 steps across two marbles (stepsA + stepsB = 7)
  swapJack,       // J: swap own/controlled track marble with another unprotected track marble
  tenBurnNext,    // 10: discard 10 to force next player to burn a card
  burnCard,       // No legal move: discard a card to pass turn
}

/// A validated, concrete move ready to execute on [JackarooEngine].
class JackarooMove {
  const JackarooMove({
    required this.type,
    required this.playerIndex,
    required this.card,
    this.marbleId,
    this.secondMarbleId,
    this.steps = 0,
    this.secondSteps = 0,
    this.targetTrackIndex,
    this.targetHomeIndex,
    this.secondTargetTrackIndex,
    this.secondTargetHomeIndex,
    this.capturedMarbleIds = const [],
    this.pathTrackIndices = const [],
    this.secondPathTrackIndices = const [],
  });

  final JackarooMoveType type;
  final int playerIndex;
  final JackarooCard card;

  /// Primary marble affected (null for [tenBurnNext] / [burnCard]).
  final int? marbleId;

  /// Second marble for [splitSeven] or [swapJack].
  final int? secondMarbleId;

  final int steps;
  final int secondSteps;

  final int? targetTrackIndex;
  final int? targetHomeIndex;
  final int? secondTargetTrackIndex;
  final int? secondTargetHomeIndex;

  final List<int> capturedMarbleIds;
  final List<int> pathTrackIndices;
  final List<int> secondPathTrackIndices;

  String get description {
    switch (type) {
      case JackarooMoveType.deployFromBase:
        return '${card.rankLabel}${card.suitSymbol} • Bring marble out';
      case JackarooMoveType.moveForward:
        return '${card.rankLabel}${card.suitSymbol} • Move +$steps';
      case JackarooMoveType.moveBackward:
        return '4${card.suitSymbol} • Move 4 back';
      case JackarooMoveType.kingKillMove:
        return 'K${card.suitSymbol} • 13 Kill-Through';
      case JackarooMoveType.splitSeven:
        return '7${card.suitSymbol} • Split $steps + $secondSteps';
      case JackarooMoveType.swapJack:
        return 'J${card.suitSymbol} • Swap marbles';
      case JackarooMoveType.tenBurnNext:
        return '10${card.suitSymbol} • Force next player to burn';
      case JackarooMoveType.burnCard:
        return 'Burn ${card.rankLabel}${card.suitSymbol}';
    }
  }
}

/// Visual/audio event emitted after executing a move (drives game-feel & SFX).
enum JackarooEventKind {
  deploy,
  move,
  capture,
  enterHome,
  swap,
  burnNext,
  burnSelf,
  newDeal,
  victory,
}

class JackarooMoveResult {
  const JackarooMoveResult({
    required this.move,
    required this.events,
    required this.capturedMarbleIds,
    required this.enteredHome,
    required this.dealtNewRound,
    required this.winningTeam,
  });

  final JackarooMove move;
  final List<JackarooEventKind> events;
  final List<int> capturedMarbleIds;
  final bool enteredHome;
  final bool dealtNewRound;
  final int? winningTeam;
}
