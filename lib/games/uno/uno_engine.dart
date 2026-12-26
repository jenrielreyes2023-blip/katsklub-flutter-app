import 'uno_models.dart';

class UnoActionResult {
  const UnoActionResult({
    required this.ok,
    this.action = '',
    this.seat = 0,
    this.card,
    this.chosenColor,
    this.drawnCount = 0,
    this.skippedSeat,
    this.targetSeat,
    this.winnerSeat,
    this.error,
  });

  final bool ok;
  final String action;
  final int seat;
  final UnoCard? card;
  final UnoColor? chosenColor;
  final int drawnCount;
  final int? skippedSeat;
  final int? targetSeat;
  final int? winnerSeat;
  final String? error;
}

class UnoAiPlan {
  const UnoAiPlan({
    required this.action,
    this.cardId,
    this.chosenColor,
    this.shouldCallUno = false,
  });

  final String action; // 'play' | 'draw' | 'pass'
  final int? cardId;
  final UnoColor? chosenColor;
  final bool shouldCallUno;
}

/// Local Solo AI 108-card UNO Engine mirroring backend `src/games/unoEngine.js` 1-to-1.
class UnoEngine {
  UnoEngine({this.maxPlayers = 2, int? seed}) {
    reset(maxPlayers: maxPlayers, seed: seed ?? DateTime.now().microsecondsSinceEpoch);
  }

  static const int deckSize = 108;
  static const int openingHandSize = 7;
  static const List<UnoColor> playableColors = [
    UnoColor.red,
    UnoColor.blue,
    UnoColor.green,
    UnoColor.yellow,
  ];

  int maxPlayers;
  int _rngState = 1;

  List<UnoCard> drawPile = [];
  List<List<UnoCard>> hands = [];
  List<UnoCard> limbo = [];
  List<UnoCard> discardPile = [];

  UnoColor activeColor = UnoColor.red;
  int currentPlayer = 0;
  int direction = 1;
  int pendingDrawCount = 0;
  UnoCardType? pendingDrawType;
  int? drawnCardId;
  List<bool> unoCalled = [];
  int? unoVulnerableSeat;
  int? winnerSeat;
  int winnerPoints = 0;
  int turnNumber = 0;
  UnoCard? lastPlayedCard;
  int? lastPlayedBy;
  String lastActionSummary = 'Match started! Match color or symbol.';

  double _nextRng() {
    _rngState = (_rngState + 0x6D2B79F5) & 0xFFFFFFFF;
    int t = _rngState;
    t = ((t ^ (t >>> 15)) * (t | 1)) & 0xFFFFFFFF;
    t = (t ^ (t + (((t ^ (t >>> 7)) * (t | 61)) & 0xFFFFFFFF))) & 0xFFFFFFFF;
    return ((t ^ (t >>> 14)) & 0xFFFFFFFF) / 4294967296.0;
  }

  void _shuffle(List<UnoCard> arr) {
    for (int i = arr.length - 1; i > 0; i--) {
      final j = (_nextRng() * (i + 1)).floor();
      final tmp = arr[i];
      arr[i] = arr[j];
      arr[j] = tmp;
    }
  }

  void reset({int? maxPlayers, int? seed}) {
    this.maxPlayers = (maxPlayers ?? this.maxPlayers) == 4 ? 4 : 2;
    _rngState = ((seed ?? DateTime.now().microsecondsSinceEpoch) & 0xFFFFFFFF);
    if (_rngState == 0) _rngState = 1;

    drawPile = [];
    hands = List.generate(this.maxPlayers, (_) => <UnoCard>[]);
    limbo = [];
    discardPile = [];

    int id = 0;
    for (final c in playableColors) {
      drawPile.add(UnoCard(id: id++, color: c, type: UnoCardType.number, value: 0));
      for (int v = 1; v <= 9; v++) {
        drawPile.add(UnoCard(id: id++, color: c, type: UnoCardType.number, value: v));
        drawPile.add(UnoCard(id: id++, color: c, type: UnoCardType.number, value: v));
      }
      for (int k = 0; k < 2; k++) {
        drawPile.add(UnoCard(id: id++, color: c, type: UnoCardType.skip));
        drawPile.add(UnoCard(id: id++, color: c, type: UnoCardType.reverse));
        drawPile.add(UnoCard(id: id++, color: c, type: UnoCardType.drawTwo));
      }
    }
    for (int k = 0; k < 4; k++) {
      drawPile.add(UnoCard(id: id++, color: UnoColor.wild, type: UnoCardType.wild));
      drawPile.add(UnoCard(id: id++, color: UnoColor.wild, type: UnoCardType.wildDrawFour));
    }

    _shuffle(drawPile);

    for (int r = 0; r < openingHandSize; r++) {
      for (int p = 0; p < this.maxPlayers; p++) {
        hands[p].add(drawPile.removeLast());
      }
    }

    UnoCard? opener;
    for (int guard = 0; guard < drawPile.length; guard++) {
      final cand = drawPile.removeLast();
      if (cand.type == UnoCardType.number) {
        opener = cand;
        break;
      }
      drawPile.insert(0, cand);
    }
    opener ??= drawPile.removeLast();

    discardPile.add(opener);
    activeColor = opener.color == UnoColor.wild ? UnoColor.red : opener.color;
    currentPlayer = 0;
    direction = 1;
    pendingDrawCount = 0;
    pendingDrawType = null;
    drawnCardId = null;
    unoCalled = List.filled(this.maxPlayers, false);
    unoVulnerableSeat = null;
    winnerSeat = null;
    winnerPoints = 0;
    turnNumber = 0;
    lastPlayedCard = opener;
    lastPlayedBy = null;
    lastActionSummary = 'Match started! Match color or symbol.';
  }

  UnoCard? get topDiscard => discardPile.isNotEmpty ? discardPile.last : null;

  int _nextSeat(int from, [int steps = 1]) {
    final n = maxPlayers;
    return (((from + direction * steps) % n) + n) % n;
  }

  bool _recycleIfNeeded() {
    if (drawPile.isNotEmpty) return true;
    if (discardPile.length <= 1) return false;
    final top = discardPile.removeLast();
    drawPile = List<UnoCard>.from(discardPile);
    discardPile = [top];
    _shuffle(drawPile);
    return true;
  }

  List<UnoCard> _drawN(int seat, int count) {
    final drawn = <UnoCard>[];
    for (int i = 0; i < count; i++) {
      if (!_recycleIfNeeded()) break;
      final c = drawPile.removeLast();
      hands[seat].add(c);
      drawn.add(c);
    }
    if (hands[seat].length > 2) {
      unoCalled[seat] = false;
    }
    if (unoVulnerableSeat == seat && hands[seat].length != 1) {
      unoVulnerableSeat = null;
    }
    return drawn;
  }

  bool canPlayCard(int seat, UnoCard card) {
    if (winnerSeat != null || seat != currentPlayer) return false;
    if (drawnCardId != null && card.id != drawnCardId) return false;
    if (pendingDrawCount > 0) {
      if (pendingDrawType == UnoCardType.drawTwo) {
        return card.type == UnoCardType.drawTwo;
      }
      if (pendingDrawType == UnoCardType.wildDrawFour) {
        return card.type == UnoCardType.wildDrawFour;
      }
      return false;
    }
    if (card.color == UnoColor.wild) return true;
    if (card.color == activeColor) return true;
    final top = topDiscard;
    if (top == null) return true;
    if (card.type == UnoCardType.number &&
        top.type == UnoCardType.number &&
        card.value == top.value) {
      return true;
    }
    if (card.type != UnoCardType.number && card.type == top.type) {
      return true;
    }
    return false;
  }

  Set<int> getPlayableCardIds(int seat) {
    if (winnerSeat != null || seat != currentPlayer) return const {};
    return hands[seat]
        .where((c) => canPlayCard(seat, c))
        .map((c) => c.id)
        .toSet();
  }

  UnoActionResult playCard(int seat, int cardId, {UnoColor? chosenColor}) {
    if (winnerSeat != null) {
      return const UnoActionResult(ok: false, error: 'Match finished');
    }
    if (seat != currentPlayer) {
      return const UnoActionResult(ok: false, error: 'Not your turn');
    }
    final hand = hands[seat];
    final idx = hand.indexWhere((c) => c.id == cardId);
    if (idx == -1) {
      return const UnoActionResult(ok: false, error: 'Card not in hand');
    }
    final card = hand[idx];
    if (!canPlayCard(seat, card)) {
      return const UnoActionResult(ok: false, error: 'Card cannot be played');
    }

    UnoColor nextColor = card.color;
    if (card.isWild) {
      if (chosenColor == null || chosenColor == UnoColor.wild) {
        return const UnoActionResult(ok: false, error: 'Choose a color');
      }
      nextColor = chosenColor;
    }

    if (unoVulnerableSeat != null && unoVulnerableSeat != seat) {
      unoVulnerableSeat = null;
    }

    hand.removeAt(idx);
    limbo.add(card);
    drawnCardId = null;

    activeColor = nextColor;
    limbo.removeLast();
    discardPile.add(card);
    lastPlayedCard = card;
    lastPlayedBy = seat;

    if (hand.isEmpty) {
      winnerSeat = seat;
      pendingDrawCount = 0;
      pendingDrawType = null;
      unoVulnerableSeat = null;
      winnerPoints = hands.fold(
        0,
        (sum, h) => sum + h.fold(0, (s, c) => s + c.points),
      );
      turnNumber++;
      lastActionSummary = 'UNO! Match won!';
      return UnoActionResult(
        ok: true,
        action: 'play',
        seat: seat,
        card: card,
        chosenColor: nextColor,
        winnerSeat: seat,
      );
    }

    if (hand.length == 1) {
      if (!unoCalled[seat]) {
        unoVulnerableSeat = seat;
      }
    } else {
      unoCalled[seat] = false;
      if (unoVulnerableSeat == seat) unoVulnerableSeat = null;
    }

    int? skippedSeat;
    if (card.type == UnoCardType.skip) {
      skippedSeat = _nextSeat(seat, 1);
      currentPlayer = _nextSeat(seat, 2);
      lastActionSummary = 'Skip! Next player loses a turn.';
    } else if (card.type == UnoCardType.reverse) {
      direction = -direction;
      if (maxPlayers == 2) {
        skippedSeat = _nextSeat(seat, 1);
        currentPlayer = seat;
        lastActionSummary = 'Reverse! Play again!';
      } else {
        currentPlayer = _nextSeat(seat, 1);
        lastActionSummary = 'Direction reversed!';
      }
    } else if (card.type == UnoCardType.drawTwo) {
      pendingDrawCount += 2;
      pendingDrawType = UnoCardType.drawTwo;
      currentPlayer = _nextSeat(seat, 1);
      lastActionSummary = '+2 stacked! Draw $pendingDrawCount or stack +2!';
    } else if (card.type == UnoCardType.wild) {
      currentPlayer = _nextSeat(seat, 1);
      lastActionSummary = 'Wild color: ${unoColorLabel(nextColor)}!';
    } else if (card.type == UnoCardType.wildDrawFour) {
      pendingDrawCount += 4;
      pendingDrawType = UnoCardType.wildDrawFour;
      currentPlayer = _nextSeat(seat, 1);
      lastActionSummary =
          'Wild +4 (${unoColorLabel(nextColor)})! Draw $pendingDrawCount or stack +4!';
    } else {
      currentPlayer = _nextSeat(seat, 1);
      lastActionSummary = 'Played ${card.displayName}';
    }

    turnNumber++;
    return UnoActionResult(
      ok: true,
      action: 'play',
      seat: seat,
      card: card,
      chosenColor: nextColor,
      skippedSeat: skippedSeat,
    );
  }

  UnoActionResult drawFromDeck(int seat) {
    if (winnerSeat != null) {
      return const UnoActionResult(ok: false, error: 'Match finished');
    }
    if (seat != currentPlayer) {
      return const UnoActionResult(ok: false, error: 'Not your turn');
    }
    if (drawnCardId != null) {
      return const UnoActionResult(ok: false, error: 'Play drawn card or Pass');
    }

    if (unoVulnerableSeat != null && unoVulnerableSeat != seat) {
      unoVulnerableSeat = null;
    }

    if (pendingDrawCount > 0) {
      final count = pendingDrawCount;
      final drawn = _drawN(seat, count);
      pendingDrawCount = 0;
      pendingDrawType = null;
      currentPlayer = _nextSeat(seat, 1);
      turnNumber++;
      lastActionSummary = 'Drew ${drawn.length} penalty cards!';
      return UnoActionResult(
        ok: true,
        action: 'draw_penalty',
        seat: seat,
        drawnCount: drawn.length,
      );
    }

    final drawn = _drawN(seat, 1);
    if (drawn.isEmpty) {
      currentPlayer = _nextSeat(seat, 1);
      turnNumber++;
      return UnoActionResult(ok: true, action: 'draw_pass', seat: seat);
    }

    final card = drawn.first;
    if (canPlayCard(seat, card)) {
      drawnCardId = card.id;
      lastActionSummary = 'Drew a playable card!';
      return UnoActionResult(
        ok: true,
        action: 'draw_playable',
        seat: seat,
        card: card,
        drawnCount: 1,
      );
    }

    currentPlayer = _nextSeat(seat, 1);
    turnNumber++;
    lastActionSummary = 'Drew 1 card.';
    return UnoActionResult(
      ok: true,
      action: 'draw_pass',
      seat: seat,
      drawnCount: 1,
    );
  }

  UnoActionResult passTurn(int seat) {
    if (winnerSeat != null || seat != currentPlayer || drawnCardId == null) {
      return const UnoActionResult(ok: false, error: 'Cannot pass now');
    }
    drawnCardId = null;
    currentPlayer = _nextSeat(seat, 1);
    turnNumber++;
    lastActionSummary = 'Kept drawn card.';
    return UnoActionResult(ok: true, action: 'pass', seat: seat);
  }

  UnoActionResult callUno(int seat) {
    if (winnerSeat != null || seat < 0 || seat >= maxPlayers) {
      return const UnoActionResult(ok: false, error: 'Invalid');
    }
    final len = hands[seat].length;
    if (len > 2 || len == 0 || unoCalled[seat]) {
      return const UnoActionResult(ok: false, error: 'Not eligible for UNO');
    }
    unoCalled[seat] = true;
    if (unoVulnerableSeat == seat) unoVulnerableSeat = null;
    lastActionSummary = 'UNO!!';
    return UnoActionResult(ok: true, action: 'call_uno', seat: seat);
  }

  UnoActionResult catchUno(int catcherSeat) {
    if (winnerSeat != null ||
        unoVulnerableSeat == null ||
        unoVulnerableSeat == catcherSeat) {
      return const UnoActionResult(ok: false, error: 'Nobody to catch');
    }
    final target = unoVulnerableSeat!;
    unoVulnerableSeat = null;
    final drawn = _drawN(target, 2);
    unoCalled[target] = false;
    lastActionSummary = 'Caught without calling UNO! +${drawn.length} cards!';
    return UnoActionResult(
      ok: true,
      action: 'catch_uno',
      seat: catcherSeat,
      targetSeat: target,
      drawnCount: drawn.length,
    );
  }

  UnoColor chooseBestColorForSeat(int seat) {
    final scores = <UnoColor, double>{
      UnoColor.red: 0,
      UnoColor.blue: 0,
      UnoColor.green: 0,
      UnoColor.yellow: 0,
    };
    for (final c in hands[seat]) {
      if (!c.isWild) {
        scores[c.color] =
            (scores[c.color] ?? 0) + (c.type == UnoCardType.number ? 1.0 : 1.3);
      }
    }
    UnoColor best = UnoColor.red;
    double bestVal = -1;
    for (final col in playableColors) {
      final v = scores[col] ?? 0;
      if (v > bestVal) {
        bestVal = v;
        best = col;
      }
    }
    return best;
  }

  UnoAiPlan? chooseAiAction(int seat, {bool smart = true}) {
    if (winnerSeat != null || seat != currentPlayer) return null;
    final hand = hands[seat];
    final nextOpp = _nextSeat(seat, 1);
    final oppCards = hands[nextOpp].length;

    if (drawnCardId != null) {
      final idx = hand.indexWhere((c) => c.id == drawnCardId);
      if (idx != -1 && canPlayCard(seat, hand[idx])) {
        final c = hand[idx];
        if (smart &&
            c.type == UnoCardType.wildDrawFour &&
            hand.length >= 4 &&
            oppCards >= 5) {
          return const UnoAiPlan(action: 'pass');
        }
        return UnoAiPlan(
          action: 'play',
          cardId: c.id,
          chosenColor: c.isWild ? chooseBestColorForSeat(seat) : null,
          shouldCallUno: hand.length == 2 && !unoCalled[seat] && _nextRng() < 0.88,
        );
      }
      return const UnoAiPlan(action: 'pass');
    }

    final playable = hand.where((c) => canPlayCard(seat, c)).toList();
    if (playable.isEmpty) return const UnoAiPlan(action: 'draw');

    if (!smart) {
      final pick = playable[(_nextRng() * playable.length).floor()];
      return UnoAiPlan(
        action: 'play',
        cardId: pick.id,
        chosenColor: pick.isWild ? chooseBestColorForSeat(seat) : null,
        shouldCallUno: hand.length == 2 && !unoCalled[seat] && _nextRng() < 0.72,
      );
    }

    final colorCounts = <UnoColor, int>{
      UnoColor.red: 0,
      UnoColor.blue: 0,
      UnoColor.green: 0,
      UnoColor.yellow: 0,
    };
    for (final c in hand) {
      if (!c.isWild) colorCounts[c.color] = (colorCounts[c.color] ?? 0) + 1;
    }

    UnoCard best = playable.first;
    double bestScore = -1e9;
    for (final c in playable) {
      double score = 0;
      if (hand.length == 1) score += 1000;
      if (pendingDrawCount > 0) {
        score += 500;
      } else if (c.isWild) {
        score += oppCards <= 2
            ? (c.type == UnoCardType.wildDrawFour ? 95 : 40)
            : -35;
      } else {
        score += (colorCounts[c.color] ?? 0) * 6;
        if (c.type == UnoCardType.drawTwo) {
          score += oppCards <= 3 ? 85 : 28;
        } else if (c.type == UnoCardType.skip || c.type == UnoCardType.reverse) {
          score += oppCards <= 3 ? 72 : (maxPlayers == 2 ? 48 : 24);
        } else {
          score += 20 + (c.value ?? 0) * 1.4;
        }
      }
      score += _nextRng() * 3.0;
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }

    return UnoAiPlan(
      action: 'play',
      cardId: best.id,
      chosenColor: best.isWild ? chooseBestColorForSeat(seat) : null,
      shouldCallUno: hand.length == 2 && !unoCalled[seat] && _nextRng() < 0.88,
    );
  }
}
