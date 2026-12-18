import 'dart:math' as math;
import 'jackaroo_models.dart';

/// Deterministic Standard 2v2 Jackaroo rules engine.
///
/// Pure Dart (zero Flutter UI dependencies) so it can be unit-tested headlessly
/// across thousands of games and reused for Phase 2 multiplayer sync.
class JackarooEngine {
  static const int playerCount = 4;
  static const int marblesPerPlayer = 4;
  static const int trackLength = 76;
  static const int quadrantSize = 19;
  static const int homeLength = 4;
  static const int deckSize = 52;

  /// Standard Jackaroo 4-4-5 dealing cycle per 52-card deck:
  /// 4*4 = 16, 4*4 = 16, 4*5 = 20 -> total 52 cards.
  static const List<int> dealPattern = [4, 4, 5];

  JackarooEngine({int? seed})
      : seed = seed ?? DateTime.now().millisecondsSinceEpoch,
        _rng = math.Random(seed ?? DateTime.now().millisecondsSinceEpoch) {
    reset();
  }

  final int seed;
  math.Random _rng;

  // Disjoint card zones (invariant: union is always exact 0..51)
  final List<JackarooCard> drawPile = [];
  final List<List<JackarooCard>> hands = List.generate(playerCount, (_) => []);
  final List<JackarooCard> limbo = [];
  final List<JackarooCard> discardPile = [];

  // Board state: 16 marbles (id 0..15)
  final List<JackarooMarble> marbles = [];

  int currentPlayer = 0;
  int roundStarter = 0;
  int dealStepIndex = 0; // 0 -> 4 cards, 1 -> 4 cards, 2 -> 5 cards
  int turnNumber = 0;
  bool mustBurnCurrentTurn = false;
  int? winningTeam;
  JackarooCard? lastPlayedCard;
  int? lastPlayedBy;

  /// Base entry track cell for [player] (0..3).
  static int startCell(int player) => (player * quadrantSize) % trackLength;

  /// Track cell immediately before turning into [player]'s safe Home lane.
  static int homeGateCell(int player) =>
      (startCell(player) - 2 + trackLength) % trackLength;

  /// Opposite seat is always the partner in 2v2 Jackaroo (0<->2, 1<->3).
  static int partnerOf(int player) => (player + 2) % playerCount;

  static int teamOf(int player) => player % 2;

  /// Resets the board, creates a fresh 52-card deck, shuffles with seeded
  /// Fisher-Yates, and deals the opening 4-card hand to each player.
  void reset({int? newSeed}) {
    if (newSeed != null) {
      _rng = math.Random(newSeed);
    } else {
      _rng = math.Random(seed);
    }

    drawPile.clear();
    for (final h in hands) {
      h.clear();
    }
    limbo.clear();
    discardPile.clear();
    marbles.clear();

    // Create 16 marbles in kennels
    for (int p = 0; p < playerCount; p++) {
      for (int s = 0; s < marblesPerPlayer; s++) {
        marbles.add(
          JackarooMarble(
            id: p * marblesPerPlayer + s,
            owner: p,
            slotIndex: s,
            zone: MarbleZone.kennel,
          ),
        );
      }
    }

    // Create unique 52-card deck (id 0..51)
    int cardId = 0;
    for (final suit in JackarooSuit.values) {
      for (final rank in JackarooRank.values) {
        drawPile.add(JackarooCard(id: cardId++, suit: suit, rank: rank));
      }
    }
    _fisherYatesShuffle(drawPile);

    currentPlayer = 0;
    roundStarter = 0;
    dealStepIndex = 0;
    turnNumber = 0;
    mustBurnCurrentTurn = false;
    winningTeam = null;
    lastPlayedCard = null;
    lastPlayedBy = null;

    _dealNextRound();
  }

  /// Seeded Fisher-Yates shuffle with unbiased inclusive upper bound `0..i`.
  void _fisherYatesShuffle<T>(List<T> list) {
    for (int i = list.length - 1; i > 0; i--) {
      final j = _rng.nextInt(i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
  }

  /// Verifies the card-game zone invariant: every card ID 0..51 appears
  /// in exactly one zone (drawPile, hands, limbo, or discardPile).
  bool verifyCardInvariants() {
    final seen = <int>{};
    int total = 0;
    void scan(List<JackarooCard> zone) {
      for (final c in zone) {
        total++;
        seen.add(c.id);
      }
    }

    scan(drawPile);
    for (final h in hands) {
      scan(h);
    }
    scan(limbo);
    scan(discardPile);
    return total == deckSize && seen.length == deckSize;
  }

  /// Returns the player whose marbles [player] currently controls.
  /// Once all 4 of [player]'s marbles are in Home, [player] plays for their partner!
  int controlledOwnerFor(int player) {
    if (isPlayerHomeComplete(player)) {
      return partnerOf(player);
    }
    return player;
  }

  bool isPlayerHomeComplete(int player) {
    for (int s = 0; s < marblesPerPlayer; s++) {
      if (marbles[player * marblesPerPlayer + s].zone != MarbleZone.home) {
        return false;
      }
    }
    return true;
  }

  int countHomeMarblesForTeam(int team) {
    int count = 0;
    for (final m in marbles) {
      if (teamOf(m.owner) == team && m.zone == MarbleZone.home) {
        count++;
      }
    }
    return count;
  }

  JackarooMarble? marbleAtTrack(int trackIndex, [List<JackarooMarble>? board]) {
    final list = board ?? marbles;
    for (final m in list) {
      if (m.zone == MarbleZone.track && m.trackIndex == trackIndex) return m;
    }
    return null;
  }

  JackarooMarble? marbleAtHome(
    int owner,
    int homeIndex, [
    List<JackarooMarble>? board,
  ]) {
    final list = board ?? marbles;
    for (final m in list) {
      if (m.owner == owner &&
          m.zone == MarbleZone.home &&
          m.homeIndex == homeIndex) {
        return m;
      }
    }
    return null;
  }

  /// Steps remaining for [m] to reach its owner's Home lane (0 if already in home).
  int distanceToHomeGate(JackarooMarble m) {
    if (m.zone == MarbleZone.home) return 0;
    if (m.zone == MarbleZone.kennel) return trackLength;
    final gate = homeGateCell(m.owner);
    return (gate - m.trackIndex + trackLength) % trackLength;
  }

  /// Generates all legal moves for [player] given their current hand.
  /// If [mustBurnCurrentTurn] is true OR no playable card moves exist, returns
  /// burn moves (one per card in hand).
  List<JackarooMove> getLegalMoves(int player) {
    if (winningTeam != null) return const [];
    final hand = hands[player];
    if (hand.isEmpty) return const [];

    if (mustBurnCurrentTurn) {
      return [
        for (final card in hand)
          JackarooMove(
            type: JackarooMoveType.burnCard,
            playerIndex: player,
            card: card,
          ),
      ];
    }

    final moves = <JackarooMove>[];
    for (final card in hand) {
      moves.addAll(getLegalMovesForCard(player, card));
    }

    if (moves.isEmpty) {
      // Standard Jackaroo: no legal moves -> player must burn a card
      return [
        for (final card in hand)
          JackarooMove(
            type: JackarooMoveType.burnCard,
            playerIndex: player,
            card: card,
          ),
      ];
    }
    return moves;
  }

  /// Generates all legal non-burn moves for a single [card] held by [player].
  List<JackarooMove> getLegalMovesForCard(int player, JackarooCard card) {
    if (winningTeam != null) return const [];
    if (mustBurnCurrentTurn) {
      return [
        JackarooMove(
          type: JackarooMoveType.burnCard,
          playerIndex: player,
          card: card,
        ),
      ];
    }

    final controlledOwner = controlledOwnerFor(player);
    final controlledMarbles =
        marbles.where((m) => m.owner == controlledOwner).toList();
    final moves = <JackarooMove>[];

    switch (card.rank) {
      case JackarooRank.ace:
        final deploy = _tryDeployMove(player, controlledOwner, card);
        if (deploy != null) moves.add(deploy);
        for (final m in controlledMarbles) {
          final m1 = _tryForwardMove(
            player: player,
            card: card,
            marble: m,
            steps: 1,
            allowEnterHome: true,
          );
          if (m1 != null) moves.add(m1);
          final m11 = _tryForwardMove(
            player: player,
            card: card,
            marble: m,
            steps: 11,
            allowEnterHome: true,
          );
          if (m11 != null) moves.add(m11);
        }
        break;

      case JackarooRank.two:
      case JackarooRank.three:
      case JackarooRank.six:
      case JackarooRank.eight:
      case JackarooRank.nine:
      case JackarooRank.queen:
        final steps = card.baseForwardSteps!;
        for (final m in controlledMarbles) {
          final mv = _tryForwardMove(
            player: player,
            card: card,
            marble: m,
            steps: steps,
            allowEnterHome: true,
          );
          if (mv != null) moves.add(mv);
        }
        break;

      case JackarooRank.four:
        for (final m in controlledMarbles) {
          final mv = _tryBackwardFourMove(player, card, m);
          if (mv != null) moves.add(mv);
        }
        break;

      case JackarooRank.five:
        // Card 5 can move ANY unprotected marble forward 5 steps!
        for (final m in marbles) {
          if (m.zone == MarbleZone.kennel) continue;
          if (m.isBaseProtected && m.owner != controlledOwner) continue;
          if (m.zone == MarbleZone.home && m.owner != controlledOwner) continue;
          final mv = _tryForwardMove(
            player: player,
            card: card,
            marble: m,
            steps: 5,
            // Only enter home if it's your own/controlled marble
            allowEnterHome: m.owner == controlledOwner,
          );
          if (mv != null) moves.add(mv);
        }
        break;

      case JackarooRank.seven:
        // 1) Full 7 steps on a single marble
        for (final m in controlledMarbles) {
          final mv = _tryForwardMove(
            player: player,
            card: card,
            marble: m,
            steps: 7,
            allowEnterHome: true,
          );
          if (mv != null) moves.add(mv);
        }
        // 2) Split 7 across two distinct controlled marbles: (s1, 7 - s1)
        final movable = controlledMarbles
            .where((m) => m.zone != MarbleZone.kennel)
            .toList();
        for (int i = 0; i < movable.length; i++) {
          for (int j = 0; j < movable.length; j++) {
            if (i == j) continue;
            final mA = movable[i];
            final mB = movable[j];
            for (int s1 = 1; s1 <= 6; s1++) {
              final s2 = 7 - s1;
              final split = _trySplitSevenMove(player, card, mA, s1, mB, s2);
              if (split != null) moves.add(split);
            }
          }
        }
        break;

      case JackarooRank.ten:
        // Forward 10 OR force next player to burn a card
        for (final m in controlledMarbles) {
          final mv = _tryForwardMove(
            player: player,
            card: card,
            marble: m,
            steps: 10,
            allowEnterHome: true,
          );
          if (mv != null) moves.add(mv);
        }
        moves.add(
          JackarooMove(
            type: JackarooMoveType.tenBurnNext,
            playerIndex: player,
            card: card,
          ),
        );
        break;

      case JackarooRank.jack:
        // Swap one controlled unprotected track marble with any other unprotected track marble
        final myTrack = controlledMarbles
            .where((m) => m.zone == MarbleZone.track && !m.isBaseProtected)
            .toList();
        final otherTrack = marbles
            .where((m) =>
                m.owner != controlledOwner &&
                m.zone == MarbleZone.track &&
                !m.isBaseProtected)
            .toList();
        for (final a in myTrack) {
          for (final b in otherTrack) {
            moves.add(
              JackarooMove(
                type: JackarooMoveType.swapJack,
                playerIndex: player,
                card: card,
                marbleId: a.id,
                secondMarbleId: b.id,
                targetTrackIndex: b.trackIndex,
                secondTargetTrackIndex: a.trackIndex,
              ),
            );
          }
        }
        break;

      case JackarooRank.king:
        final deploy = _tryDeployMove(player, controlledOwner, card);
        if (deploy != null) moves.add(deploy);
        for (final m in controlledMarbles) {
          final mv = _tryKingThirteenMove(player, card, m);
          if (mv != null) moves.add(mv);
        }
        break;
    }

    return moves;
  }

  JackarooMove? _tryDeployMove(
    int player,
    int controlledOwner,
    JackarooCard card,
  ) {
    final kennelMarble = marbles
        .where((m) => m.owner == controlledOwner && m.zone == MarbleZone.kennel)
        .firstOrNull;
    if (kennelMarble == null) return null;

    final start = startCell(controlledOwner);
    final occupant = marbleAtTrack(start);
    if (occupant != null) {
      // Cannot deploy onto own marble or any base-protected marble
      if (occupant.owner == controlledOwner || occupant.isBaseProtected) {
        return null;
      }
    }

    return JackarooMove(
      type: JackarooMoveType.deployFromBase,
      playerIndex: player,
      card: card,
      marbleId: kennelMarble.id,
      targetTrackIndex: start,
      capturedMarbleIds: occupant != null ? [occupant.id] : const [],
      pathTrackIndices: [start],
    );
  }

  JackarooMove? _tryForwardMove({
    required int player,
    required JackarooCard card,
    required JackarooMarble marble,
    required int steps,
    required bool allowEnterHome,
    List<JackarooMarble>? boardOverride,
  }) {
    if (marble.zone == MarbleZone.kennel || steps <= 0) return null;
    final board = boardOverride ?? marbles;

    // Case 1: Marble is already inside Home lane
    if (marble.zone == MarbleZone.home) {
      final destHome = marble.homeIndex + steps;
      if (destHome >= homeLength) return null;
      for (int h = marble.homeIndex + 1; h <= destHome; h++) {
        if (marbleAtHome(marble.owner, h, board) != null) return null;
      }
      return JackarooMove(
        type: JackarooMoveType.moveForward,
        playerIndex: player,
        card: card,
        marbleId: marble.id,
        steps: steps,
        targetHomeIndex: destHome,
      );
    }

    // Case 2: Marble is on the main track
    final gate = homeGateCell(marble.owner);

    // Check if path can cleanly turn into Home lane when reaching/leaving homeGate
    if (allowEnterHome) {
      final distToGate = (gate - marble.trackIndex + trackLength) % trackLength;
      // Only enter home if marble wasn't just sitting at startCell (distance 74)
      // Wait: if marble is at 72 (after a 4-back from startCell 0), distToGate = 2,
      // so steps >= 3 and <= 6 enters Home cleanly!
      if (steps > distToGate && steps <= distToGate + homeLength) {
        final homeSteps = steps - distToGate; // 1..4 -> homeIndex 0..3
        final targetHomeIdx = homeSteps - 1;
        bool blocked = false;
        final path = <int>[];

        // Check track segment up to and including gate
        for (int s = 1; s <= distToGate; s++) {
          final cell = (marble.trackIndex + s) % trackLength;
          path.add(cell);
          final occ = marbleAtTrack(cell, board);
          if (occ != null && occ.id != marble.id) {
            if (occ.isBaseProtected || occ.owner == marble.owner) {
              // Protected marble blocks passing; own marble blocks landing/passing at gate?
              // Standard Jackaroo: cannot jump over ANY protected base marble;
              // non-protected marbles can be jumped over on the track!
              if (occ.isBaseProtected) {
                blocked = true;
                break;
              }
            }
          }
        }

        // Check home lane slots 0..targetHomeIdx (cannot jump over marbles in home)
        if (!blocked) {
          for (int h = 0; h <= targetHomeIdx; h++) {
            if (marbleAtHome(marble.owner, h, board) != null) {
              blocked = true;
              break;
            }
          }
        }

        if (!blocked) {
          return JackarooMove(
            type: JackarooMoveType.moveForward,
            playerIndex: player,
            card: card,
            marbleId: marble.id,
            steps: steps,
            targetHomeIndex: targetHomeIdx,
            pathTrackIndices: path,
          );
        }
      }
    }

    // Standard main-track movement
    final path = <int>[];
    for (int s = 1; s <= steps; s++) {
      final cell = (marble.trackIndex + s) % trackLength;
      path.add(cell);
      final occ = marbleAtTrack(cell, board);
      if (occ != null && occ.id != marble.id) {
        if (s < steps) {
          // Cannot pass over a base-protected marble
          if (occ.isBaseProtected) return null;
        } else {
          // Destination cell: cannot land on own marble or protected base marble
          if (occ.owner == marble.owner || occ.isBaseProtected) return null;
        }
      }
    }

    final dest = path.last;
    final destOcc = marbleAtTrack(dest, board);
    final captured = (destOcc != null && destOcc.id != marble.id)
        ? [destOcc.id]
        : const <int>[];

    return JackarooMove(
      type: JackarooMoveType.moveForward,
      playerIndex: player,
      card: card,
      marbleId: marble.id,
      steps: steps,
      targetTrackIndex: dest,
      capturedMarbleIds: captured,
      pathTrackIndices: path,
    );
  }

  JackarooMove? _tryBackwardFourMove(
    int player,
    JackarooCard card,
    JackarooMarble marble,
  ) {
    if (marble.zone != MarbleZone.track) return null;

    final path = <int>[];
    for (int s = 1; s <= 4; s++) {
      final cell = (marble.trackIndex - s + trackLength) % trackLength;
      path.add(cell);
      final occ = marbleAtTrack(cell);
      if (occ != null && occ.id != marble.id) {
        if (s < 4) {
          if (occ.isBaseProtected) return null;
        } else {
          if (occ.owner == marble.owner || occ.isBaseProtected) return null;
        }
      }
    }

    final dest = path.last;
    final destOcc = marbleAtTrack(dest);
    return JackarooMove(
      type: JackarooMoveType.moveBackward,
      playerIndex: player,
      card: card,
      marbleId: marble.id,
      steps: 4,
      targetTrackIndex: dest,
      capturedMarbleIds: (destOcc != null && destOcc.id != marble.id)
          ? [destOcc.id]
          : const [],
      pathTrackIndices: path,
    );
  }

  JackarooMove? _tryKingThirteenMove(
    int player,
    JackarooCard card,
    JackarooMarble marble,
  ) {
    if (marble.zone != MarbleZone.track) return null;

    final gate = homeGateCell(marble.owner);
    final distToGate = (gate - marble.trackIndex + trackLength) % trackLength;

    // Check if King 13 can turn into Home (steps 1..4 inside home after gate)
    if (13 > distToGate && 13 <= distToGate + homeLength) {
      final targetHomeIdx = 13 - distToGate - 1;
      bool blocked = false;
      final path = <int>[];
      final killed = <int>[];
      for (int s = 1; s <= distToGate; s++) {
        final cell = (marble.trackIndex + s) % trackLength;
        path.add(cell);
        final occ = marbleAtTrack(cell);
        if (occ != null && occ.id != marble.id) {
          if (occ.isBaseProtected) {
            blocked = true;
            break;
          }
          killed.add(occ.id);
        }
      }
      if (!blocked) {
        for (int h = 0; h <= targetHomeIdx; h++) {
          if (marbleAtHome(marble.owner, h) != null) {
            blocked = true;
            break;
          }
        }
      }
      if (!blocked) {
        return JackarooMove(
          type: JackarooMoveType.kingKillMove,
          playerIndex: player,
          card: card,
          marbleId: marble.id,
          steps: 13,
          targetHomeIndex: targetHomeIdx,
          capturedMarbleIds: killed,
          pathTrackIndices: path,
        );
      }
    }

    // Standard King 13 kill-through on track
    final path = <int>[];
    final killed = <int>[];
    for (int s = 1; s <= 13; s++) {
      final cell = (marble.trackIndex + s) % trackLength;
      path.add(cell);
      final occ = marbleAtTrack(cell);
      if (occ != null && occ.id != marble.id) {
        if (occ.isBaseProtected) return null;
        killed.add(occ.id);
      }
    }

    return JackarooMove(
      type: JackarooMoveType.kingKillMove,
      playerIndex: player,
      card: card,
      marbleId: marble.id,
      steps: 13,
      targetTrackIndex: path.last,
      capturedMarbleIds: killed,
      pathTrackIndices: path,
    );
  }

  JackarooMove? _trySplitSevenMove(
    int player,
    JackarooCard card,
    JackarooMarble mA,
    int s1,
    JackarooMarble mB,
    int s2,
  ) {
    final step1 = _tryForwardMove(
      player: player,
      card: card,
      marble: mA,
      steps: s1,
      allowEnterHome: true,
    );
    if (step1 == null) return null;

    // Simulate step 1 on a temporary board copy so step 2 sees updated positions
    final sim = List<JackarooMarble>.from(marbles);
    _applySingleMarbleMoveToBoard(sim, mA.id, step1);

    final updatedB = sim[mB.id];
    if (updatedB.zone == MarbleZone.kennel) return null;

    final step2 = _tryForwardMove(
      player: player,
      card: card,
      marble: updatedB,
      steps: s2,
      allowEnterHome: true,
      boardOverride: sim,
    );
    if (step2 == null) return null;

    final combinedCaptures = <int>[
      ...step1.capturedMarbleIds,
      ...step2.capturedMarbleIds,
    ];

    return JackarooMove(
      type: JackarooMoveType.splitSeven,
      playerIndex: player,
      card: card,
      marbleId: mA.id,
      secondMarbleId: mB.id,
      steps: s1,
      secondSteps: s2,
      targetTrackIndex: step1.targetTrackIndex,
      targetHomeIndex: step1.targetHomeIndex,
      secondTargetTrackIndex: step2.targetTrackIndex,
      secondTargetHomeIndex: step2.targetHomeIndex,
      capturedMarbleIds: combinedCaptures,
      pathTrackIndices: step1.pathTrackIndices,
      secondPathTrackIndices: step2.pathTrackIndices,
    );
  }

  void _applySingleMarbleMoveToBoard(
    List<JackarooMarble> board,
    int marbleId,
    JackarooMove step,
  ) {
    for (final capId in step.capturedMarbleIds) {
      board[capId] = board[capId].copyWith(
        zone: MarbleZone.kennel,
        trackIndex: -1,
        homeIndex: -1,
        isBaseProtected: false,
      );
    }
    if (step.targetHomeIndex != null) {
      board[marbleId] = board[marbleId].copyWith(
        zone: MarbleZone.home,
        trackIndex: -1,
        homeIndex: step.targetHomeIndex,
        isBaseProtected: false,
      );
    } else if (step.targetTrackIndex != null) {
      board[marbleId] = board[marbleId].copyWith(
        zone: MarbleZone.track,
        trackIndex: step.targetTrackIndex,
        homeIndex: -1,
        isBaseProtected: step.type == JackarooMoveType.deployFromBase,
      );
    }
  }

  /// Executes a validated [move] following card-game Pattern 1:
  /// hand -> limbo -> resolve board effects -> discard -> check win/deal -> advance turn.
  JackarooMoveResult applyMove(JackarooMove move) {
    if (winningTeam != null) {
      throw StateError('Game already won by team $winningTeam');
    }
    if (move.playerIndex != currentPlayer) {
      throw StateError(
        'Not player ${move.playerIndex}\'s turn (current: $currentPlayer)',
      );
    }

    final hand = hands[move.playerIndex];
    final cardIdx = hand.indexWhere((c) => c.id == move.card.id);
    if (cardIdx == -1) {
      throw StateError('Card ${move.card} not in player ${move.playerIndex} hand');
    }

    // 1. Move card from hand -> limbo (prevents reshuffle/duplication bugs)
    final playedCard = hand.removeAt(cardIdx);
    limbo.add(playedCard);
    lastPlayedCard = playedCard;
    lastPlayedBy = move.playerIndex;

    final events = <JackarooEventKind>[];
    bool enteredHome = false;
    bool nextMustBurn = false;

    // Clear current turn's burn obligation once satisfied
    mustBurnCurrentTurn = false;

    // 2. Resolve board effects
    switch (move.type) {
      case JackarooMoveType.deployFromBase:
        _applySingleMarbleMoveToBoard(marbles, move.marbleId!, move);
        events.add(JackarooEventKind.deploy);
        if (move.capturedMarbleIds.isNotEmpty) {
          events.add(JackarooEventKind.capture);
        }
        break;

      case JackarooMoveType.moveForward:
      case JackarooMoveType.moveBackward:
      case JackarooMoveType.kingKillMove:
        _applySingleMarbleMoveToBoard(marbles, move.marbleId!, move);
        events.add(JackarooEventKind.move);
        if (move.capturedMarbleIds.isNotEmpty) {
          events.add(JackarooEventKind.capture);
        }
        if (move.targetHomeIndex != null) {
          enteredHome = true;
          events.add(JackarooEventKind.enterHome);
        }
        break;

      case JackarooMoveType.splitSeven:
        // Apply first part
        final part1 = JackarooMove(
          type: JackarooMoveType.moveForward,
          playerIndex: move.playerIndex,
          card: playedCard,
          marbleId: move.marbleId,
          steps: move.steps,
          targetTrackIndex: move.targetTrackIndex,
          targetHomeIndex: move.targetHomeIndex,
          capturedMarbleIds: const [],
        );
        // Apply second part
        final part2 = JackarooMove(
          type: JackarooMoveType.moveForward,
          playerIndex: move.playerIndex,
          card: playedCard,
          marbleId: move.secondMarbleId,
          steps: move.secondSteps,
          targetTrackIndex: move.secondTargetTrackIndex,
          targetHomeIndex: move.secondTargetHomeIndex,
          capturedMarbleIds: const [],
        );
        // Send captured marbles back to kennel first
        for (final capId in move.capturedMarbleIds) {
          marbles[capId] = marbles[capId].copyWith(
            zone: MarbleZone.kennel,
            trackIndex: -1,
            homeIndex: -1,
            isBaseProtected: false,
          );
        }
        _applySingleMarbleMoveToBoard(marbles, move.marbleId!, part1);
        _applySingleMarbleMoveToBoard(marbles, move.secondMarbleId!, part2);
        events.add(JackarooEventKind.move);
        if (move.capturedMarbleIds.isNotEmpty) {
          events.add(JackarooEventKind.capture);
        }
        if (move.targetHomeIndex != null ||
            move.secondTargetHomeIndex != null) {
          enteredHome = true;
          events.add(JackarooEventKind.enterHome);
        }
        break;

      case JackarooMoveType.swapJack:
        final a = marbles[move.marbleId!];
        final b = marbles[move.secondMarbleId!];
        final aTrack = a.trackIndex;
        final bTrack = b.trackIndex;
        marbles[a.id] = a.copyWith(
          trackIndex: bTrack,
          isBaseProtected: false,
        );
        marbles[b.id] = b.copyWith(
          trackIndex: aTrack,
          isBaseProtected: false,
        );
        events.add(JackarooEventKind.swap);
        break;

      case JackarooMoveType.tenBurnNext:
        nextMustBurn = true;
        events.add(JackarooEventKind.burnNext);
        break;

      case JackarooMoveType.burnCard:
        events.add(JackarooEventKind.burnSelf);
        break;
    }

    // 3. Move card from limbo -> discardPile
    limbo.remove(playedCard);
    discardPile.add(playedCard);
    turnNumber++;

    // 4. Check victory (team has all 8 marbles in Home)
    for (int team = 0; team < 2; team++) {
      if (countHomeMarblesForTeam(team) == marblesPerPlayer * 2) {
        winningTeam = team;
        events.add(JackarooEventKind.victory);
        break;
      }
    }

    bool dealtNewRound = false;
    if (winningTeam == null) {
      // 5. Advance turn & deal next round when all hands are empty
      final allHandsEmpty = hands.every((h) => h.isEmpty);
      if (allHandsEmpty) {
        roundStarter = (roundStarter + 1) % playerCount;
        _dealNextRound();
        currentPlayer = roundStarter;
        // Card 10 burn carries over to the next player if they got dealt cards
        mustBurnCurrentTurn = nextMustBurn && hands[currentPlayer].isNotEmpty;
        dealtNewRound = true;
        events.add(JackarooEventKind.newDeal);
      } else {
        int next = (currentPlayer + 1) % playerCount;
        int guard = 0;
        while (hands[next].isEmpty && guard < playerCount) {
          next = (next + 1) % playerCount;
          guard++;
        }
        currentPlayer = next;
        mustBurnCurrentTurn = nextMustBurn && hands[currentPlayer].isNotEmpty;
      }
    }

    assert(verifyCardInvariants(), 'Card zone invariant violated!');

    return JackarooMoveResult(
      move: move,
      events: events,
      capturedMarbleIds: move.capturedMarbleIds,
      enteredHome: enteredHome,
      dealtNewRound: dealtNewRound,
      winningTeam: winningTeam,
    );
  }

  void _dealNextRound() {
    final cardsPerPlayer = dealPattern[dealStepIndex];
    final needed = cardsPerPlayer * playerCount;

    if (drawPile.length < needed) {
      // Reshuffle discard into draw pile
      drawPile.addAll(discardPile);
      discardPile.clear();
      _fisherYatesShuffle(drawPile);
    }

    for (int c = 0; c < cardsPerPlayer; c++) {
      for (int offset = 0; offset < playerCount; offset++) {
        final p = (roundStarter + offset) % playerCount;
        if (drawPile.isNotEmpty) {
          hands[p].add(drawPile.removeLast());
        }
      }
    }

    dealStepIndex = (dealStepIndex + 1) % dealPattern.length;
  }

  /// Deterministic state hash for replay verification tests.
  int computeStateHash() {
    int h = 17;
    h = (h * 31 + currentPlayer) & 0x7FFFFFFF;
    h = (h * 31 + turnNumber) & 0x7FFFFFFF;
    h = (h * 31 + (mustBurnCurrentTurn ? 1 : 0)) & 0x7FFFFFFF;
    h = (h * 31 + (winningTeam ?? -1)) & 0x7FFFFFFF;
    for (final m in marbles) {
      h = (h * 31 + m.zone.index) & 0x7FFFFFFF;
      h = (h * 31 + m.trackIndex) & 0x7FFFFFFF;
      h = (h * 31 + m.homeIndex) & 0x7FFFFFFF;
      h = (h * 31 + (m.isBaseProtected ? 1 : 0)) & 0x7FFFFFFF;
    }
    for (final pHand in hands) {
      h = (h * 31 + pHand.length) & 0x7FFFFFFF;
      for (final c in pHand) {
        h = (h * 31 + c.id) & 0x7FFFFFFF;
      }
    }
    return h;
  }
}
