import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../games/uno/uno_assets.dart';
import '../games/uno/uno_card_widget.dart';
import '../games/uno/uno_engine.dart';
import '../games/uno/uno_models.dart';
import '../games/uno/uno_multiplayer_models.dart';
import '../games/uno/uno_resource_manager.dart';
import '../games/uno/uno_sfx.dart';
import '../games/uno/uno_special_fx_overlay.dart';
import '../models/user.dart';
import '../services/feed_service.dart';

class UnoGameScreen extends StatefulWidget {
  const UnoGameScreen({
    required this.user,
    this.soloMaxPlayers = 2,
    this.soloSmartAi = true,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    this.multiplayerTable,
    this.initialRemoteState,
    super.key,
  });

  final User user;
  final int soloMaxPlayers;
  final bool soloSmartAi;
  final String? voiceRoomTitle;
  final List<UnoPeerInfo> voiceRoomPeers;
  final UnoTableSummary? multiplayerTable;
  final UnoRemoteState? initialRemoteState;

  bool get isMultiplayer =>
      multiplayerTable != null && initialRemoteState != null;

  @override
  State<UnoGameScreen> createState() => _UnoGameScreenState();
}

class _UnoGameScreenState extends State<UnoGameScreen>
    with TickerProviderStateMixin {
  late UnoEngine _engine;
  late UnoSfx _sfx;
  late List<UnoSeatProfile> _seats;

  // Multiplayer sync state
  UnoTableSummary? _mpTable;
  UnoRemoteState? _remoteState;
  bool _pendingServerAction = false;
  int _coinsWonThisMatch = 0;
  final Map<int, String> _activeEmotes = {};
  final Map<int, Timer> _emoteTimers = {};
  Timer? _countdownTicker;
  final ValueNotifier<int> _remainingTurnSecondsNotifier = ValueNotifier<int>(0);
  bool _showEmotePicker = false;
  bool _winDialogShown = false;

  // Settings & local stats
  bool _smartAi = true;
  bool _sfxMuted = false;
  bool _bgmEnabled = true;
  bool _voiceEnabled = true;
  bool _reduceMotion = false;
  int _totalWins = 0;

  // R2 Resource Loader state
  bool _isLoadingResources = true;
  UnoLoadProgress _loadProgress = const UnoLoadProgress(
    downloadedBytes: 0,
    totalBytes: 0,
    statusText: 'Checking UNO resources...',
    isDownloading: false,
    isComplete: false,
  );
  File? _localTableFeltFile;
  File? _localCardBackFile;

  // Animations & game feel
  late final AnimationController _cardFlightController;
  late final AnimationController _drawFlightController;
  late final AnimationController _specialFxController;
  late final AnimationController _shakeController;
  late final AnimationController _pulseController;
  double _shakeTrauma = 0.0;
  ({UnoCard card, int playedBy, double angle, Offset jitter})? _flyingCard;
  ({int targetSeat, int count})? _flyingDrawBatch;
  UnoSpecialFxEvent? _specialFxEvent;
  int _specialFxSeq = 0;
  final List<({UnoCard card, double angle, Offset jitter, int seq})> _pileVisuals = [];
  int _pileSeq = 0;

  // Callout banners & timers
  String? _bannerText;
  Color _bannerColor = const Color(0xFFFACC15);
  Timer? _bannerTimer;
  Timer? _botTimer;
  Timer? _soloBotCatchTimer;
  int _lastTurnNotified = -1;

  static const List<String> _quickEmotes = ['🔥', '😂', '👏', '😱', '😈', 'GG!'];

  // ---------- Unified Accessors (Solo Engine OR Live Multiplayer Server) ----------

  bool get _isMp => widget.isMultiplayer;
  int get _maxPlayers =>
      _isMp ? (_remoteState?.maxPlayers ?? _mpTable?.maxPlayers ?? 2) : _engine.maxPlayers;
  int get _mySeat => _isMp ? (_remoteState?.yourSeat ?? 0) : 0;
  int get _currentPlayer =>
      _isMp ? (_remoteState?.currentPlayer ?? 0) : _engine.currentPlayer;
  int get _direction =>
      _isMp ? (_remoteState?.direction ?? 1) : _engine.direction;
  UnoColor get _activeColor =>
      _isMp ? (_remoteState?.activeColor ?? UnoColor.red) : _engine.activeColor;
  int get _pendingDrawCount =>
      _isMp ? (_remoteState?.pendingDrawCount ?? 0) : _engine.pendingDrawCount;
  UnoCardType? get _pendingDrawType =>
      _isMp ? _remoteState?.pendingDrawType : _engine.pendingDrawType;
  int? get _drawnCardId =>
      _isMp ? _remoteState?.drawnCardId : _engine.drawnCardId;
  bool get _canPassAfterDraw => _isMp
      ? (_remoteState?.canPassAfterDraw ?? false)
      : (_engine.currentPlayer == 0 && _engine.drawnCardId != null);
  int? get _unoVulnerableSeat =>
      _isMp ? _remoteState?.unoVulnerableSeat : _engine.unoVulnerableSeat;
  int? get _winnerSeat =>
      _isMp ? _remoteState?.winnerSeat : _engine.winnerSeat;
  int get _winnerPoints =>
      _isMp ? (_remoteState?.winnerPoints ?? 0) : _engine.winnerPoints;
  int get _turnNumber =>
      _isMp ? (_remoteState?.turnNumber ?? 0) : _engine.turnNumber;
  int get _drawPileCount =>
      _isMp ? (_remoteState?.drawPileCount ?? 0) : _engine.drawPile.length;
  UnoCard? get _topDiscard =>
      _isMp ? _remoteState?.topDiscard : _engine.topDiscard;
  List<UnoCard> get _myHand =>
      _isMp ? (_remoteState?.yourHand ?? const []) : _engine.hands[0];

  Set<int> get _playableCardIds {
    if (!_isMyTurn) return const {};
    return _isMp
        ? (_remoteState?.playableCardIds ?? const {})
        : _engine.getPlayableCardIds(0);
  }

  bool get _isMyTurn =>
      _currentPlayer == _mySeat && _winnerSeat == null && !_pendingServerAction;

  int _handCountFor(int seat) => _isMp
      ? (_remoteState != null && seat < _remoteState!.handCounts.length
          ? _remoteState!.handCounts[seat]
          : 0)
      : (seat < _engine.hands.length ? _engine.hands[seat].length : 0);

  bool _hasCalledUno(int seat) => _isMp
      ? (_remoteState != null && seat < _remoteState!.unoCalled.length
          ? _remoteState!.unoCalled[seat]
          : false)
      : (seat < _engine.unoCalled.length ? _engine.unoCalled[seat] : false);

  String _seatName(int seat) =>
      seat >= 0 && seat < _seats.length ? _seats[seat].name : 'Player ${seat + 1}';

  @override
  void initState() {
    super.initState();
    _smartAi = widget.soloSmartAi;
    _engine = UnoEngine(maxPlayers: widget.soloMaxPlayers);
    _sfx = UnoSfx(
      muted: _sfxMuted,
      bgmEnabled: _bgmEnabled,
      voiceEnabled: _voiceEnabled,
      isInVoiceRoom: widget.voiceRoomTitle != null,
    );

    if (_isMp) {
      _mpTable = widget.multiplayerTable;
      _remoteState = widget.initialRemoteState;
      _seats = buildUnoSeatProfilesFromRemote(_mpTable!, widget.user.id);
      _syncPileVisualsFromState(_remoteState?.recentDiscards ?? const []);
      _bindMultiplayerSockets();
      _startTurnCountdownTicker();
    } else {
      _seats = _buildSoloSeatProfiles();
      if (_engine.topDiscard != null) {
        _syncPileVisualsFromState([_engine.topDiscard!]);
      }
    }

    _cardFlightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _drawFlightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
    _specialFxController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);

    _loadStats();
    _initResources();
  }

  List<UnoSeatProfile> _buildSoloSeatProfiles() {
    const fallbackNames = ['Mochi Cat', 'Yuki Neko', 'Sora Kitty'];
    const fallbackAvatars = [
      'https://images.unsplash.com/photo-1533738363-b7f9aef128ce?w=300&auto=format&fit=crop',
      'https://images.unsplash.com/photo-1514888286974-6c03e2ca1dba?w=300&auto=format&fit=crop',
      'https://images.unsplash.com/photo-1573865526739-10659fec78a5?w=300&auto=format&fit=crop',
    ];

    final list = <UnoSeatProfile>[
      UnoSeatProfile(
        seatIndex: 0,
        name: 'You',
        avatarUrl: widget.user.avatarUrl ?? '',
        isHuman: true,
        accentColor: kUnoSeatAccents[0],
      ),
    ];

    for (int i = 1; i < widget.soloMaxPlayers; i++) {
      final peer = (i - 1) < widget.voiceRoomPeers.length
          ? widget.voiceRoomPeers[i - 1]
          : null;
      list.add(UnoSeatProfile(
        seatIndex: i,
        name: peer?.name ?? fallbackNames[(i - 1) % fallbackNames.length],
        avatarUrl:
            peer?.avatarUrl ?? fallbackAvatars[(i - 1) % fallbackAvatars.length],
        avatarFrame: peer?.avatarFrame,
        isBot: true,
        accentColor: kUnoSeatAccents[i % kUnoSeatAccents.length],
      ));
    }
    return list;
  }

  Future<void> _loadStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'uno_wins_${widget.user.username ?? "anonymous"}';
      final w = prefs.getInt(key) ?? 0;
      if (mounted) setState(() => _totalWins = w);
    } catch (_) {}
  }

  Future<void> _incrementWins() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'uno_wins_${widget.user.username ?? "anonymous"}';
      final next = _totalWins + 1;
      await prefs.setInt(key, next);
      if (mounted) setState(() => _totalWins = next);
    } catch (_) {}
  }

  Future<void> _initResources() async {
    await UnoResourceManager.instance.ensureResources(
      onProgress: (p) {
        if (!mounted) return;
        setState(() => _loadProgress = p);
      },
    );
    if (!mounted) return;

    final feltPath = UnoResourceManager.instance.localPathFor('table_felt');
    if (feltPath != null && File(feltPath).existsSync()) {
      _localTableFeltFile = File(feltPath);
    }
    final backPath = UnoResourceManager.instance.localPathFor('card_back');
    if (backPath != null && File(backPath).existsSync()) {
      _localCardBackFile = File(backPath);
    }

    await _sfx.preloadHotSounds();
    if (!mounted) return;

    setState(() => _isLoadingResources = false);
    unawaited(_sfx.syncBgm());
    _sfx.playCardDealBurst();
    _maybePlayTurnBell();

    if (!_isMp && _engine.currentPlayer != 0) {
      _scheduleSoloBotTurn();
    }
  }

  void _syncPileVisualsFromState(List<UnoCard> cards) {
    _pileVisuals.clear();
    for (final c in cards) {
      _pushPileVisual(c);
    }
  }

  void _pushPileVisual(UnoCard card) {
    _pileSeq++;
    final h = (_pileSeq * 37 + card.id * 17) % 100;
    final angle = ((h / 100.0) - 0.5) * 0.36;
    final jx = ((((_pileSeq * 53 + card.id * 11) % 100) / 100.0) - 0.5) * 10.0;
    final jy = ((((_pileSeq * 29 + card.id * 23) % 100) / 100.0) - 0.5) * 8.0;
    _pileVisuals.add((
      card: card,
      angle: angle,
      jitter: Offset(jx, jy),
      seq: _pileSeq,
    ));
    if (_pileVisuals.length > 4) {
      _pileVisuals.removeAt(0);
    }
  }

  Future<void> _animateCardFlight(UnoCard card, int playedBy) async {
    _pileSeq++;
    final h = (_pileSeq * 37 + card.id * 17) % 100;
    final angle = ((h / 100.0) - 0.5) * 0.36;
    final jx = ((((_pileSeq * 53 + card.id * 11) % 100) / 100.0) - 0.5) * 10.0;
    final jy = ((((_pileSeq * 29 + card.id * 23) % 100) / 100.0) - 0.5) * 8.0;

    if (_reduceMotion) {
      if (!mounted) return;
      setState(() {
        _pileVisuals.add((
          card: card,
          angle: angle,
          jitter: Offset(jx, jy),
          seq: _pileSeq,
        ));
        if (_pileVisuals.length > 4) _pileVisuals.removeAt(0);
      });
      return;
    }

    setState(() {
      _flyingCard = (
        card: card,
        playedBy: playedBy,
        angle: angle,
        jitter: Offset(jx, jy),
      );
    });

    try {
      await _cardFlightController.forward(from: 0.0);
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;

    setState(() {
      _flyingCard = null;
      _pileVisuals.add((
        card: card,
        angle: angle,
        jitter: Offset(jx, jy),
        seq: _pileSeq,
      ));
      if (_pileVisuals.length > 4) _pileVisuals.removeAt(0);
    });
  }

  // ---------- Socket.IO Live Multiplayer Sync ----------

  void _bindMultiplayerSockets() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.on('uno:action_applied', _onRemoteActionApplied);
    socket.on('uno:table_state', _onRemoteTableState);
    socket.on('uno:emote_received', _onRemoteEmote);
    socket.on('uno:error', _onRemoteError);
  }

  void _unbindMultiplayerSockets() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('uno:action_applied', _onRemoteActionApplied);
    socket.off('uno:table_state', _onRemoteTableState);
    socket.off('uno:emote_received', _onRemoteEmote);
    socket.off('uno:error', _onRemoteError);
  }

  void _startTurnCountdownTicker() {
    _countdownTicker?.cancel();
    _countdownTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted || !_isMp) return;
      final deadline = _remoteState?.turnDeadlineMs;
      final nextSec = deadline == null
          ? 0
          : ((deadline - DateTime.now().millisecondsSinceEpoch) / 1000)
              .ceil()
              .clamp(0, 30);
      if (nextSec != _remainingTurnSecondsNotifier.value) {
        _remainingTurnSecondsNotifier.value = nextSec;
      }
    });
  }

  void _onRemoteTableState(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    if (data['table'] is Map) {
      final t = UnoTableSummary.fromJson(
        Map<String, dynamic>.from(data['table'] as Map),
      );
      if (_mpTable != null && t.tableId != _mpTable!.tableId) return;
      _mpTable = t;
      _seats = buildUnoSeatProfilesFromRemote(t, widget.user.id);
      if (t.status == 'waiting') {
        Navigator.of(context).pop();
        return;
      }
    }
    if (data['state'] is Map) {
      _remoteState = UnoRemoteState.fromJson(
        Map<String, dynamic>.from(data['state'] as Map),
      );
      _syncPileVisualsFromState(_remoteState!.recentDiscards);
    }
    setState(() => _pendingServerAction = false);
  }

  void _onRemoteActionApplied(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    if (data['table'] is Map) {
      final t = UnoTableSummary.fromJson(
        Map<String, dynamic>.from(data['table'] as Map),
      );
      if (_mpTable != null && t.tableId != _mpTable!.tableId) return;
      _mpTable = t;
      _seats = buildUnoSeatProfilesFromRemote(t, widget.user.id);
    }

    if (data['payouts'] is Map) {
      final payouts = Map<String, dynamic>.from(data['payouts'] as Map);
      final myReward = payouts[widget.user.id.toString()];
      if (myReward is num) _coinsWonThisMatch = myReward.toInt();
    }

    UnoRemoteState? nextState;
    if (data['state'] is Map) {
      nextState = UnoRemoteState.fromJson(
        Map<String, dynamic>.from(data['state'] as Map),
      );
    }

    final act = data['actionResult'] is Map
        ? Map<String, dynamic>.from(data['actionResult'] as Map)
        : const <String, dynamic>{};

    setState(() {
      if (nextState != null) _remoteState = nextState;
      _pendingServerAction = false;
    });

    final actionType = act['action']?.toString() ?? '';
    final seat = (act['seat'] as num?)?.toInt() ?? 0;

    if (actionType == 'play' && act['card'] is Map) {
      final playedCard = UnoCard.fromJson(
        Map<String, dynamic>.from(act['card'] as Map),
      );
      unawaited(_animateCardFlight(playedCard, seat));
      _feedbackForPlayedCard(
        playedCard,
        seat,
        chosenColor: parseUnoColor(act['chosenColor']?.toString()),
        pendingStack: _pendingDrawCount,
      );
    } else if (actionType == 'draw_penalty') {
      final cnt = (act['drawnCount'] as num?)?.toInt() ?? 2;
      _sfx.playCatchPenalty();
      _sfx.playCardDealBurst(count: cnt);
      unawaited(_triggerDrawCardsFlight(seat, cnt));
      _triggerShake(0.45);
      _showBanner('${_seatName(seat)} drew +$cnt cards!', const Color(0xFFEF4444));
    } else if (actionType == 'draw_playable' || actionType == 'draw_pass') {
      _sfx.playCardDraw();
      unawaited(_triggerDrawCardsFlight(seat, 1));
      if (seat != _mySeat) {
        _showBanner('${_seatName(seat)} drew a card', const Color(0xFF94A3B8));
      }
    } else if (actionType == 'call_uno') {
      _sfx.playUnoShout();
      _sfx.announceUno();
      _triggerShake(0.46);
      _triggerSpecialFx(
        type: UnoSpecialFxType.unoShout,
        color: UnoColor.wild,
        label: 'UNO!!',
        sublabel: '${_seatName(seat)} has 1 card left!',
      );
      _showBanner('${_seatName(seat)} shouted UNO!!', const Color(0xFFFACC15));
    } else if (actionType == 'catch_uno') {
      final target = (act['targetSeat'] as num?)?.toInt() ?? 0;
      _sfx.playCatchPenalty();
      _sfx.announceCaught();
      _sfx.playCardDealBurst(count: 2);
      unawaited(_triggerDrawCardsFlight(target, 2));
      _triggerShake(0.55);
      _triggerSpecialFx(
        type: UnoSpecialFxType.caught,
        color: UnoColor.red,
        label: 'CAUGHT! +2',
        sublabel: '${_seatName(target)} forgot UNO!',
      );
      _showBanner(
        'CAUGHT! ${_seatName(target)} forgot UNO (+2)!',
        const Color(0xFFFF5E3A),
      );
    }

    _maybePlayTurnBell();

    if (_winnerSeat != null && !_winDialogShown) {
      _winDialogShown = true;
      _handleMatchFinished(_winnerSeat == _mySeat);
    }
  }

  void _onRemoteEmote(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final seat = (raw['seatIndex'] as num?)?.toInt();
    final emote = raw['emote']?.toString();
    if (seat == null || emote == null || emote.isEmpty) return;

    _emoteTimers[seat]?.cancel();
    setState(() => _activeEmotes[seat] = emote);
    _emoteTimers[seat] = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _activeEmotes.remove(seat));
    });
  }

  void _onRemoteError(dynamic raw) {
    if (!mounted) return;
    setState(() => _pendingServerAction = false);
    final msg = (raw is Map ? raw['message']?.toString() : null) ??
        'Action rejected';
    _showBanner(msg, const Color(0xFFEF4444));
  }

  // ---------- Game Feel Feedback, Special Visual FX & Male Announcer ----------

  void _triggerSpecialFx({
    required UnoSpecialFxType type,
    required UnoColor color,
    required String label,
    String? sublabel,
    int stackCount = 0,
  }) {
    if (_reduceMotion || !mounted) return;
    _specialFxSeq++;
    setState(() {
      _specialFxEvent = UnoSpecialFxEvent(
        id: _specialFxSeq,
        type: type,
        color: color,
        label: label,
        sublabel: sublabel,
        clockwise: _direction == 1,
        stackCount: stackCount,
      );
    });
    _specialFxController.forward(from: 0.0);
  }

  Future<void> _triggerDrawCardsFlight(int targetSeat, int count) async {
    if (_reduceMotion || !mounted || count <= 0) return;
    final visibleCount = count.clamp(1, 6);
    _drawFlightController.duration =
        Duration(milliseconds: 340 + visibleCount * 55);
    setState(() {
      _flyingDrawBatch = (targetSeat: targetSeat, count: visibleCount);
    });
    try {
      await _drawFlightController.forward(from: 0.0);
    } on TickerCanceled {
      return;
    }
    if (mounted) {
      setState(() => _flyingDrawBatch = null);
    }
  }

  void _feedbackForPlayedCard(
    UnoCard card,
    int bySeat, {
    UnoColor? chosenColor,
    int pendingStack = 0,
  }) {
    _sfx.playCardPlay();
    final who = bySeat == _mySeat ? 'You' : _seatName(bySeat);
    final effectiveColor =
        (chosenColor != null && chosenColor != UnoColor.wild)
            ? chosenColor
            : _activeColor;

    if (card.type == UnoCardType.skip) {
      _sfx.playSkip();
      _sfx.announceSkip();
      _triggerShake(0.32);
      _triggerSpecialFx(
        type: UnoSpecialFxType.skip,
        color: card.color,
        label: 'SKIP!',
        sublabel: '$who skipped next turn',
      );
      _showBanner('SKIP! Turn skipped!', unoLightColor(card.color));
    } else if (card.type == UnoCardType.reverse) {
      _sfx.playReverse();
      _sfx.announceReverse();
      _triggerShake(0.30);
      _triggerSpecialFx(
        type: UnoSpecialFxType.reverse,
        color: card.color,
        label: 'REVERSE!',
        sublabel: _maxPlayers == 2 ? '$who plays again!' : 'Direction flipped!',
      );
      _showBanner(
        _maxPlayers == 2 ? 'REVERSE! $who plays again!' : 'DIRECTION REVERSED!',
        unoLightColor(card.color),
      );
    } else if (card.type == UnoCardType.drawTwo) {
      final stack = pendingStack > 0 ? pendingStack : 2;
      _sfx.playDrawStack();
      _sfx.announceDrawStack(stack);
      _triggerShake(0.50);
      _triggerSpecialFx(
        type: UnoSpecialFxType.drawStack,
        color: card.color,
        label: stack > 2 ? 'DRAW +$stack!' : 'DRAW +2!',
        sublabel: stack > 2 ? 'Stacked penalty!' : 'Draw 2 or stack +2!',
        stackCount: stack,
      );
      _showBanner(
        stack > 2 ? 'STACKED +$stack!' : '+2 DRAW!',
        const Color(0xFFFF7043),
      );
    } else if (card.type == UnoCardType.wildDrawFour) {
      final stack = pendingStack > 0 ? pendingStack : 4;
      _sfx.playDrawStack();
      _sfx.playWildChoose();
      _sfx.announceWildDrawFour(stack, effectiveColor);
      _triggerShake(0.68);
      final colName = unoColorLabel(effectiveColor).toUpperCase();
      _triggerSpecialFx(
        type: UnoSpecialFxType.drawStack,
        color: effectiveColor,
        label: 'DRAW +$stack!',
        sublabel: 'Color changed to $colName!',
        stackCount: stack,
      );
      _showBanner(
        'WILD +$stack • $colName!',
        unoLightColor(effectiveColor),
      );
    } else if (card.type == UnoCardType.wild) {
      _sfx.playWildChoose();
      _sfx.announceWildColor(effectiveColor);
      _triggerShake(0.24);
      final colName = unoColorLabel(effectiveColor).toUpperCase();
      _triggerSpecialFx(
        type: UnoSpecialFxType.wildColor,
        color: effectiveColor,
        label: '$colName!',
        sublabel: '$who switched color to $colName',
      );
      _showBanner('WILD COLOR: $colName!', unoLightColor(effectiveColor));
    }
  }

  void _maybePlayTurnBell() {
    if (!mounted || _winnerSeat != null) return;
    if (_currentPlayer == _mySeat && _lastTurnNotified != _turnNumber) {
      _lastTurnNotified = _turnNumber;
      _sfx.playTurnBell();
    }
  }

  void _showBanner(String text, Color color) {
    _bannerTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _bannerText = text;
      _bannerColor = color;
    });
    _bannerTimer = Timer(const Duration(milliseconds: 1850), () {
      if (mounted) setState(() => _bannerText = null);
    });
  }

  void _triggerShake(double trauma) {
    if (_reduceMotion) return;
    _shakeTrauma = trauma.clamp(0.0, 1.0);
    _shakeController.forward(from: 0.0);
  }

  // ---------- Human Player Actions ----------

  Future<void> _onTapHandCard(UnoCard card) async {
    if (!_isMyTurn || !_playableCardIds.contains(card.id)) return;
    _sfx.playCardSelect();

    UnoColor? chosenColor;
    if (card.isWild) {
      chosenColor = await _showWildColorPicker();
      if (chosenColor == null || !mounted) return;
    }

    if (_isMp) {
      setState(() => _pendingServerAction = true);
      FeedService.getSocket()?.emit('uno:play_card', {
        'tableId': _mpTable!.tableId,
        'cardId': card.id,
        if (chosenColor != null) 'chosenColor': chosenColor.name,
      });
      return;
    }

    // Solo AI play
    final res = _engine.playCard(0, card.id, chosenColor: chosenColor);
    if (!res.ok) return;
    unawaited(_animateCardFlight(card, 0));
    _feedbackForPlayedCard(
      card,
      0,
      chosenColor: chosenColor,
      pendingStack: _engine.pendingDrawCount,
    );
    setState(() {});

    if (res.winnerSeat != null) {
      _winDialogShown = true;
      _handleMatchFinished(res.winnerSeat == 0);
      return;
    }

    _maybeScheduleSoloBotCatch();
    _maybePlayTurnBell();
    if (_engine.currentPlayer != 0) {
      _scheduleSoloBotTurn();
    }
  }

  void _onTapDrawPile() {
    if (!_isMyTurn || _canPassAfterDraw) return;

    if (_isMp) {
      setState(() => _pendingServerAction = true);
      FeedService.getSocket()?.emit('uno:draw_card', {
        'tableId': _mpTable!.tableId,
      });
      return;
    }

    final res = _engine.drawFromDeck(0);
    if (!res.ok) return;

    if (res.action == 'draw_penalty') {
      _sfx.playCatchPenalty();
      _sfx.playCardDealBurst(count: res.drawnCount);
      unawaited(_triggerDrawCardsFlight(0, res.drawnCount));
      _triggerShake(0.45);
      _showBanner('You drew +${res.drawnCount} penalty cards!', const Color(0xFFEF4444));
    } else if (res.action == 'draw_playable') {
      _sfx.playCardDraw();
      unawaited(_triggerDrawCardsFlight(0, 1));
      _showBanner('Playable card drawn! Tap it or Keep & Pass.', const Color(0xFF34D399));
    } else {
      _sfx.playCardDraw();
      unawaited(_triggerDrawCardsFlight(0, 1));
    }
    setState(() {});

    if (_engine.currentPlayer != 0) {
      _scheduleSoloBotTurn();
    }
  }

  void _onTapPassTurn() {
    if (!_isMyTurn || !_canPassAfterDraw) return;
    _sfx.playCardSelect();

    if (_isMp) {
      setState(() => _pendingServerAction = true);
      FeedService.getSocket()?.emit('uno:pass_turn', {
        'tableId': _mpTable!.tableId,
      });
      return;
    }

    final res = _engine.passTurn(0);
    if (!res.ok) return;
    setState(() {});
    if (_engine.currentPlayer != 0) {
      _scheduleSoloBotTurn();
    }
  }

  void _onTapCallUno() {
    if (_winnerSeat != null) return;
    if (_myHand.length > 2 || _myHand.isEmpty || _hasCalledUno(_mySeat)) return;

    if (_isMp) {
      FeedService.getSocket()?.emit('uno:call_uno', {
        'tableId': _mpTable!.tableId,
      });
      return;
    }

    final res = _engine.callUno(0);
    if (res.ok) {
      _soloBotCatchTimer?.cancel();
      _sfx.playUnoShout();
      _sfx.announceUno();
      _triggerShake(0.46);
      _triggerSpecialFx(
        type: UnoSpecialFxType.unoShout,
        color: UnoColor.wild,
        label: 'UNO!!',
        sublabel: '1 card left!',
      );
      _showBanner('You shouted UNO!!', const Color(0xFFFACC15));
      setState(() {});
    }
  }

  void _onTapCatchUno() {
    if (_winnerSeat != null ||
        _unoVulnerableSeat == null ||
        _unoVulnerableSeat == _mySeat) {
      return;
    }

    if (_isMp) {
      FeedService.getSocket()?.emit('uno:catch_uno', {
        'tableId': _mpTable!.tableId,
      });
      return;
    }

    final res = _engine.catchUno(0);
    if (res.ok) {
      final target = res.targetSeat ?? 1;
      _sfx.playCatchPenalty();
      _sfx.announceCaught();
      _sfx.playCardDealBurst(count: 2);
      unawaited(_triggerDrawCardsFlight(target, 2));
      _triggerShake(0.55);
      _triggerSpecialFx(
        type: UnoSpecialFxType.caught,
        color: UnoColor.red,
        label: 'CAUGHT! +2',
        sublabel: '${_seatName(target)} forgot UNO!',
      );
      _showBanner(
        'CAUGHT! ${_seatName(target)} forgot UNO (+2)!',
        const Color(0xFFFF5E3A),
      );
      setState(() {});
    }
  }

  void _sendEmote(String emote) {
    setState(() => _showEmotePicker = false);
    if (_isMp && _mpTable != null) {
      FeedService.getSocket()?.emit('uno:emote', {
        'tableId': _mpTable!.tableId,
        'emote': emote,
      });
    } else {
      _emoteTimers[0]?.cancel();
      setState(() => _activeEmotes[0] = emote);
      _emoteTimers[0] = Timer(const Duration(milliseconds: 2000), () {
        if (mounted) setState(() => _activeEmotes.remove(0));
      });
    }
  }

  // ---------- Solo AI Scheduling ----------

  void _maybeScheduleSoloBotCatch() {
    _soloBotCatchTimer?.cancel();
    if (_isMp || _engine.winnerSeat != null) return;
    if (_engine.unoVulnerableSeat != 0) return;

    // Give human 1.6s grace window to tap UNO before bot catches them
    _soloBotCatchTimer = Timer(const Duration(milliseconds: 1650), () {
      if (!mounted || _isMp || _engine.winnerSeat != null) return;
      if (_engine.unoVulnerableSeat != 0) return;
      if (math.Random().nextDouble() > 0.72) return;
      final res = _engine.catchUno(1);
      if (res.ok) {
        _sfx.playCatchPenalty();
        _sfx.announceCaught();
        _sfx.playCardDealBurst(count: 2);
        unawaited(_triggerDrawCardsFlight(0, 2));
        _triggerShake(0.55);
        _triggerSpecialFx(
          type: UnoSpecialFxType.caught,
          color: UnoColor.red,
          label: 'CAUGHT! +2',
          sublabel: 'You forgot to call UNO!',
        );
        _showBanner('CAUGHT! You forgot UNO (+2)!', const Color(0xFFFF5E3A));
        setState(() {});
      }
    });
  }

  void _scheduleSoloBotTurn() {
    _botTimer?.cancel();
    if (_isMp || _engine.winnerSeat != null || _engine.currentPlayer == 0) return;

    _botTimer = Timer(const Duration(milliseconds: 980), () {
      if (!mounted || _isMp || _engine.winnerSeat != null) return;
      final seat = _engine.currentPlayer;
      if (seat == 0) return;

      final plan = _engine.chooseAiAction(seat, smart: _smartAi);
      if (plan == null) return;

      if (plan.action == 'play' && plan.cardId != null) {
        if (plan.shouldCallUno) {
          final u = _engine.callUno(seat);
          if (u.ok) {
            _sfx.playUnoShout();
            _sfx.announceUno();
            _triggerSpecialFx(
              type: UnoSpecialFxType.unoShout,
              color: UnoColor.wild,
              label: 'UNO!!',
              sublabel: '${_seatName(seat)} has 1 card left!',
            );
            _showBanner('${_seatName(seat)} shouted UNO!!', const Color(0xFFFACC15));
          }
        }
        final res = _engine.playCard(
          seat,
          plan.cardId!,
          chosenColor: plan.chosenColor,
        );
        if (res.ok && res.card != null) {
          unawaited(_animateCardFlight(res.card!, seat));
          _feedbackForPlayedCard(
            res.card!,
            seat,
            chosenColor: res.chosenColor,
            pendingStack: _engine.pendingDrawCount,
          );
        }
        setState(() {});
        if (res.winnerSeat != null) {
          _winDialogShown = true;
          _handleMatchFinished(res.winnerSeat == 0);
          return;
        }
      } else if (plan.action == 'draw') {
        final res = _engine.drawFromDeck(seat);
        if (res.ok) {
          if (res.action == 'draw_penalty') {
            _sfx.playCatchPenalty();
            _sfx.playCardDealBurst(count: res.drawnCount);
            unawaited(_triggerDrawCardsFlight(seat, res.drawnCount));
            _triggerShake(0.42);
            _showBanner(
              '${_seatName(seat)} drew +${res.drawnCount} cards!',
              const Color(0xFFEF4444),
            );
          } else {
            _sfx.playCardDraw();
            unawaited(_triggerDrawCardsFlight(seat, 1));
          }
        }
        setState(() {});
      } else if (plan.action == 'pass') {
        _engine.passTurn(seat);
        setState(() {});
      }

      _maybePlayTurnBell();
      if (_engine.winnerSeat == null && _engine.currentPlayer != 0) {
        _scheduleSoloBotTurn();
      }
    });
  }

  void _startNewSoloGame() {
    _botTimer?.cancel();
    _soloBotCatchTimer?.cancel();
    _bannerTimer?.cancel();
    setState(() {
      _winDialogShown = false;
      _coinsWonThisMatch = 0;
      _engine = UnoEngine(
        maxPlayers: widget.soloMaxPlayers,
        seed: DateTime.now().microsecondsSinceEpoch,
      );
      _lastTurnNotified = -1;
      _flyingCard = null;
      _syncPileVisualsFromState(
        _engine.topDiscard != null ? [_engine.topDiscard!] : const [],
      );
      _bannerText = 'New UNO Match! Your Turn';
      _bannerColor = const Color(0xFF38BDF8);
    });
    _sfx.playCardDealBurst();
    _maybePlayTurnBell();
    _bannerTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _bannerText = null);
    });
  }

  void _handleMatchFinished(bool didIWin) {
    if (didIWin) {
      _sfx.playVictory();
      _sfx.announceWinner();
      _triggerShake(0.65);
      _incrementWins();
    } else {
      _sfx.playDefeat();
    }

    Future.delayed(const Duration(milliseconds: 550), () {
      if (!mounted) return;
      _showMatchResultDialog(didIWin);
    });
  }

  Future<UnoColor?> _showWildColorPicker() {
    const items = [
      (UnoColor.red, 'RED', Icons.local_fire_department_rounded),
      (UnoColor.blue, 'BLUE', Icons.water_drop_rounded),
      (UnoColor.green, 'GREEN', Icons.eco_rounded),
      (UnoColor.yellow, 'YELLOW', Icons.wb_sunny_rounded),
    ];

    return showDialog<UnoColor>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 34),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF281340), Color(0xFF130B22)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFFF5B237).withValues(alpha: 0.72),
              width: 1.8,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'CHOOSE WILD COLOR',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 16),
              GridView.count(
                shrinkWrap: true,
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.35,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final it in items)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        Navigator.of(ctx).pop(it.$1);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [unoLightColor(it.$1), unoPrimaryColor(it.$1)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white, width: 2.0),
                          boxShadow: [
                            BoxShadow(
                              color: unoPrimaryColor(it.$1).withValues(alpha: 0.48),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(it.$3, color: Colors.white, size: 28),
                            const SizedBox(height: 4),
                            Text(
                              it.$2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMatchResultDialog(bool didIWin) {
    final winnerName = _winnerSeat != null ? _seatName(_winnerSeat!) : 'Winner';
    final winnerProfile =
        _winnerSeat != null && _winnerSeat! < _seats.length
            ? _seats[_winnerSeat!]
            : null;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: didIWin
                  ? const [Color(0xFF3D1E6D), Color(0xFF180C2E)]
                  : const [Color(0xFF2B192E), Color(0xFF140D1B)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: didIWin
                  ? const Color(0xFFFACC15)
                  : const Color(0xFFEF4444).withValues(alpha: 0.7),
              width: 2.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                didIWin ? Icons.emoji_events_rounded : Icons.style_rounded,
                color: didIWin
                    ? const Color(0xFFFACC15)
                    : const Color(0xFFF87171),
                size: 52,
              ),
              const SizedBox(height: 8),
              Text(
                didIWin ? 'UNO VICTORY!' : 'MATCH OVER',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                didIWin
                    ? 'You cleared your hand first!'
                    : '$winnerName emptied their hand first.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFD1D5DB),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (winnerProfile != null && winnerProfile.avatarUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                CircleAvatar(
                  radius: 26,
                  backgroundImage:
                      CachedNetworkImageProvider(winnerProfile.avatarUrl),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.30),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Column(
                      children: [
                        const Text(
                          'Hand Score',
                          style: TextStyle(color: Colors.white60, fontSize: 11),
                        ),
                        Text(
                          '+$_winnerPoints pts',
                          style: const TextStyle(
                            color: Color(0xFFFDE68A),
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                    if (_coinsWonThisMatch > 0)
                      Column(
                        children: [
                          const Text(
                            'Coins Won',
                            style:
                                TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                          Text(
                            '🪙 +$_coinsWonThisMatch',
                            style: const TextStyle(
                              color: Color(0xFF4ADE80),
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      )
                    else
                      Column(
                        children: [
                          const Text(
                            'Total Wins',
                            style:
                                TextStyle(color: Colors.white60, fontSize: 11),
                          ),
                          Text(
                            '$_totalWins',
                            style: const TextStyle(
                              color: Color(0xFF4ADE80),
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        Navigator.of(context).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Lobby',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        if (_isMp && _mpTable != null) {
                          FeedService.getSocket()?.emit('uno:rematch', {
                            'tableId': _mpTable!.tableId,
                          });
                        } else {
                          _startNewSoloGame();
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF5B237),
                        foregroundColor: const Color(0xFF2D1B02),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        _isMp ? 'Rematch' : 'Play Again',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmExit() async {
    if (!_isMp || _winnerSeat != null) {
      Navigator.of(context).pop();
      return;
    }
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C0F30),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Leave Live UNO Match?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
        ),
        content: const Text(
          'A bot will take over your seat so the table can finish smoothly.',
          style: TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Stay', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _showRulesAndSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF180E2B),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Kats UNO Rules & Settings',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 17.5,
                ),
              ),
              const SizedBox(height: 12),
              const _UnoRuleRow('Match', 'Play a card matching color, number, or symbol.'),
              const _UnoRuleRow('+2 / +4', 'Stack +2 on +2 and +4 on +4 to build huge draw penalties!'),
              const _UnoRuleRow('Reverse', 'Flips turn direction (acts like Skip in 1v1 duels).'),
              const _UnoRuleRow('UNO!', 'Tap UNO! at 1-2 cards or opponents can hit CATCH! (+2).'),
              const Divider(color: Colors.white12, height: 22),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: const Color(0xFFF5B237),
                title: const Text('Sound Effects',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                value: !_sfxMuted,
                onChanged: (v) {
                  setState(() {
                    _sfxMuted = !v;
                    _sfx.muted = _sfxMuted;
                  });
                  _sfx.syncBgm();
                  setSheetState(() {});
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: const Color(0xFFF5B237),
                title: const Text('Announcer Voice',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                value: _voiceEnabled,
                onChanged: (v) {
                  setState(() {
                    _voiceEnabled = v;
                    _sfx.voiceEnabled = v;
                  });
                  setSheetState(() {});
                },
              ),
              if (widget.voiceRoomTitle == null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: const Color(0xFFF5B237),
                  title: const Text('Table Lounge Music',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  value: _bgmEnabled,
                  onChanged: (v) {
                    setState(() {
                      _bgmEnabled = v;
                      _sfx.bgmEnabled = v;
                    });
                    _sfx.syncBgm();
                    setSheetState(() {});
                  },
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: const Color(0xFFF5B237),
                title: const Text('Reduce Motion & Shake',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                value: _reduceMotion,
                onChanged: (v) {
                  setState(() => _reduceMotion = v);
                  setSheetState(() {});
                },
              ),
              if (!_isMp) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _startNewSoloGame();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF5B237),
                      foregroundColor: const Color(0xFF2D1B02),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text(
                      'Restart Solo Match',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    if (_isMp) {
      _unbindMultiplayerSockets();
      if (_mpTable != null && _winnerSeat == null) {
        FeedService.getSocket()?.emit('uno:leave_table', {
          'tableId': _mpTable!.tableId,
        });
      }
    }
    _countdownTicker?.cancel();
    _remainingTurnSecondsNotifier.dispose();
    for (final t in _emoteTimers.values) {
      t.cancel();
    }
    _botTimer?.cancel();
    _soloBotCatchTimer?.cancel();
    _bannerTimer?.cancel();
    _cardFlightController.dispose();
    _drawFlightController.dispose();
    _specialFxController.dispose();
    _shakeController.dispose();
    _pulseController.dispose();
    _sfx.dispose();
    super.dispose();
  }

  // ---------- Main Build ----------

  @override
  Widget build(BuildContext context) {
    if (_isLoadingResources) {
      return _buildResourceLoadingScreen();
    }

    final sortedHand = List<UnoCard>.from(_myHand)
      ..sort((a, b) {
        final colDiff = a.color.index.compareTo(b.color.index);
        if (colDiff != 0) return colDiff;
        final typeDiff = a.type.index.compareTo(b.type.index);
        if (typeDiff != 0) return typeDiff;
        return (a.value ?? 0).compareTo(b.value ?? 0);
      });

    final showUnoBtn = _winnerSeat == null &&
        _myHand.isNotEmpty &&
        _myHand.length <= 2 &&
        !_hasCalledUno(_mySeat);

    final showCatchBtn = _winnerSeat == null &&
        _unoVulnerableSeat != null &&
        _unoVulnerableSeat != _mySeat;

    return PopScope(
      canPop: !_isMp || _winnerSeat != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A1428),
        body: AnimatedBuilder(
          animation: _shakeController,
          builder: (context, child) {
            final decay = 1.0 - _shakeController.value;
            final mag = _shakeTrauma * decay * decay * 9.0;
            final dx = _shakeController.isAnimating
                ? math.sin(_shakeController.value * math.pi * 7) * mag
                : 0.0;
            final dy = _shakeController.isAnimating
                ? math.cos(_shakeController.value * math.pi * 5) * mag * 0.7
                : 0.0;
            return Transform.translate(offset: Offset(dx, dy), child: child);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // 1. HD R2 Velvet UNO Table Backdrop
              _buildTableBackdrop(),

              // 2. Main Interactive Table Column
              SafeArea(
                child: Column(
                  children: [
                    _buildTopBar(),
                    const SizedBox(height: 4),
                    _buildOpponentsHeader(),
                    Expanded(child: _buildCenterArena()),
                    _buildActionStrip(
                      showUnoBtn: showUnoBtn,
                      showCatchBtn: showCatchBtn,
                    ),
                    _buildPlayerHandArea(sortedHand),
                  ],
                ),
              ),

              // 3. Quick Emote Picker Overlay
              if (_showEmotePicker)
                Positioned(
                  right: 14,
                  bottom: 175,
                  child: _buildEmoteBarOverlay(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTableBackdrop() {
    final glowColor = unoPrimaryColor(_activeColor);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_localTableFeltFile != null && _localTableFeltFile!.existsSync())
          Image.file(_localTableFeltFile!, fit: BoxFit.cover)
        else
          CachedNetworkImage(
            imageUrl: UnoAssets.tableFeltUrl,
            fit: BoxFit.cover,
            placeholder: (_, __) => _fallbackFeltBg(),
            errorWidget: (_, __, ___) => _fallbackFeltBg(),
          ),
        // Soft ambient color tint echoing the active UNO color
        AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.05),
              radius: 0.85,
              colors: [
                glowColor.withValues(alpha: 0.22),
                Colors.black.withValues(alpha: 0.12),
                Colors.black.withValues(alpha: 0.45),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _fallbackFeltBg() {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.1),
          radius: 1.1,
          colors: [Color(0xFF1A3A63), Color(0xFF0E213D), Color(0xFF071122)],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final modeTag = _isMp
        ? '${_mpTable?.isOneVsOne == true ? "1v1" : "4P"} • ${_mpTable!.stake > 0 ? "🪙 ${_mpTable!.stake}" : "Free"}'
        : 'Solo ${_maxPlayers == 4 ? "4P" : "1v1"} AI';

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      child: Row(
        children: [
          GestureDetector(
            onTap: _confirmExit,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.36),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: const Icon(Icons.chevron_left_rounded,
                  color: Colors.white, size: 24),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.40),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFFF5B237).withValues(alpha: 0.42),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'UNO',
                  style: TextStyle(
                    color: Color(0xFFFDE047),
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  modeTag,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          _topIconBtn(
            icon: _sfxMuted
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            onTap: () {
              setState(() {
                _sfxMuted = !_sfxMuted;
                _sfx.muted = _sfxMuted;
              });
              _sfx.syncBgm();
            },
          ),
          const SizedBox(width: 6),
          _topIconBtn(
            icon: Icons.emoji_emotions_outlined,
            onTap: () => setState(() => _showEmotePicker = !_showEmotePicker),
          ),
          const SizedBox(width: 6),
          _topIconBtn(
            icon: Icons.tune_rounded,
            onTap: _showRulesAndSettingsSheet,
          ),
        ],
      ),
    );
  }

  Widget _topIconBtn({required IconData icon, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.36),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }

  Widget _buildOpponentsHeader() {
    if (_maxPlayers == 2) {
      final rivalSeat = (_mySeat + 1) % 2;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: _buildOpponentPod(rivalSeat, large: true),
      );
    }

    final leftSeat = (_mySeat + 1) % 4;
    final topSeat = (_mySeat + 2) % 4;
    final rightSeat = (_mySeat + 3) % 4;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _buildOpponentPod(leftSeat, large: false)),
          const SizedBox(width: 6),
          Expanded(child: _buildOpponentPod(topSeat, large: false)),
          const SizedBox(width: 6),
          Expanded(child: _buildOpponentPod(rightSeat, large: false)),
        ],
      ),
    );
  }

  Widget _buildOpponentPod(int seatIdx, {required bool large}) {
    final profile = seatIdx < _seats.length
        ? _seats[seatIdx]
        : UnoSeatProfile(
            seatIndex: seatIdx,
            name: 'Rival',
            avatarUrl: '',
            accentColor: kUnoSeatAccents[seatIdx % kUnoSeatAccents.length],
          );
    final isTurn = _currentPlayer == seatIdx && _winnerSeat == null;
    final count = _handCountFor(seatIdx);
    final emote = _activeEmotes[seatIdx];
    final calledUno = _hasCalledUno(seatIdx) && count == 1;
    final visibleBacks = count.clamp(0, large ? 9 : 5);

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: EdgeInsets.symmetric(
            horizontal: large ? 14 : 8,
            vertical: large ? 9 : 7,
          ),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: isTurn ? 0.56 : 0.34),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isTurn
                  ? const Color(0xFFFACC15)
                  : Colors.white.withValues(alpha: 0.14),
              width: isTurn ? 2.0 : 1.0,
            ),
            boxShadow: isTurn
                ? [
                    BoxShadow(
                      color: const Color(0xFFFACC15).withValues(alpha: 0.28),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: large
              ? Row(
                  children: [
                    _seatAvatar(profile, radius: 22, active: isTurn),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  profile.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              if (calledUno) ...[
                                const SizedBox(width: 6),
                                _unoMiniTag(),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Text(
                                '$count ${count == 1 ? "card" : "cards"}',
                                style: TextStyle(
                                  color: count <= 2
                                      ? const Color(0xFFFDE047)
                                      : Colors.white70,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11.5,
                                ),
                              ),
                              if (isTurn && _isMp) ...[
                                const SizedBox(width: 8),
                                _turnTimerBadge(),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Fanned mini card backs
                    SizedBox(
                      width: (visibleBacks * 10.0 + 26).clamp(32, 118),
                      height: 44,
                      child: Stack(
                        alignment: Alignment.centerRight,
                        children: [
                          for (int i = 0; i < visibleBacks; i++)
                            Positioned(
                              right: i * 9.0,
                              child: UnoCardWidget(
                                card: null,
                                faceDown: true,
                                width: 28,
                                height: 42,
                                localCardBackFile: _localCardBackFile,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _seatAvatar(profile, radius: 15, active: isTurn),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            profile.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: count <= 2
                                ? const Color(0xFFEF4444).withValues(alpha: 0.75)
                                : Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$count 🃏',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                        if (calledUno) ...[
                          const SizedBox(width: 4),
                          _unoMiniTag(),
                        ] else if (isTurn && _isMp) ...[
                          const SizedBox(width: 4),
                          _turnTimerBadge(),
                        ],
                      ],
                    ),
                  ],
                ),
        ),
        if (emote != null)
          Positioned(
            bottom: -14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.82),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF5B237), width: 1.2),
              ),
              child: Text(emote, style: const TextStyle(fontSize: 16)),
            ),
          ),
      ],
    );
  }

  Widget _seatAvatar(UnoSeatProfile p,
      {required double radius, required bool active}) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? const Color(0xFFFACC15) : p.accentColor,
          width: active ? 2.2 : 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: p.avatarUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: p.avatarUrl,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => _initialAvatar(p.name),
            )
          : _initialAvatar(p.name),
    );
  }

  Widget _initialAvatar(String name) {
    return Container(
      color: const Color(0xFF281845),
      alignment: Alignment.center,
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: const TextStyle(
            color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
      ),
    );
  }

  Widget _unoMiniTag() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEF4444), Color(0xFFF59E0B)],
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'UNO!',
        style: TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
  }

  Widget _turnTimerBadge() {
    return ValueListenableBuilder<int>(
      valueListenable: _remainingTurnSecondsNotifier,
      builder: (_, sec, __) {
        if (sec <= 0) return const SizedBox.shrink();
        final urgent = sec <= 5;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
          decoration: BoxDecoration(
            color: urgent
                ? const Color(0xFFDC2626)
                : Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '${sec}s',
            style: TextStyle(
              color: urgent ? Colors.white : const Color(0xFFFDE047),
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
      },
    );
  }

  // ---------- Center Play Arena (Draw Pile + Discard Pile + Active Color + Flying Card) ----------

  Widget _buildCenterArena() {
    final activeCol = unoPrimaryColor(_activeColor);
    final activeLight = unoLightColor(_activeColor);
    final mustDrawOrStack = _isMyTurn && _pendingDrawCount > 0;
    final noPlayableNormal =
        _isMyTurn && !_canPassAfterDraw && _playableCardIds.isEmpty;

    return LayoutBuilder(
      builder: (context, constraints) {
        final centerH = constraints.maxHeight;
        final cardW = (centerH * 0.34).clamp(74.0, 102.0);
        final cardH = cardW * 1.48;

        return Stack(
          alignment: Alignment.center,
          children: [
            // Glowing active-color center oval aura
            AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              width: cardW * 3.15,
              height: cardH * 1.38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(cardH),
                border: Border.all(
                  color: activeLight.withValues(alpha: 0.52),
                  width: 2.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: activeCol.withValues(alpha: 0.25),
                    blurRadius: 28,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),

            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Draw + Discard Piles side-by-side
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // DRAW PILE
                    GestureDetector(
                      onTap: _onTapDrawPile,
                      child: AnimatedBuilder(
                        animation: _pulseController,
                        builder: (_, child) {
                          final shouldGlow = mustDrawOrStack || noPlayableNormal;
                          final s = shouldGlow && !_reduceMotion
                              ? 1.0 + _pulseController.value * 0.055
                              : 1.0;
                          return Transform.scale(scale: s, child: child);
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            // Stacked depth shadow cards
                            Transform.translate(
                              offset: const Offset(-4, 4),
                              child: UnoCardWidget(
                                card: null,
                                faceDown: true,
                                width: cardW,
                                height: cardH,
                                localCardBackFile: _localCardBackFile,
                              ),
                            ),
                            Container(
                              decoration: (mustDrawOrStack || noPlayableNormal)
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      boxShadow: [
                                        BoxShadow(
                                          color: (mustDrawOrStack
                                                  ? const Color(0xFFEF4444)
                                                  : const Color(0xFFFACC15))
                                              .withValues(alpha: 0.72),
                                          blurRadius: 18,
                                          spreadRadius: 2,
                                        ),
                                      ],
                                    )
                                  : null,
                              child: UnoCardWidget(
                                card: null,
                                faceDown: true,
                                width: cardW,
                                height: cardH,
                                localCardBackFile: _localCardBackFile,
                              ),
                            ),
                            // Deck count pill
                            Positioned(
                              bottom: -10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Text(
                                  'DRAW ($_drawPileCount)',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                            // Active +2 / +4 Penalty Stack Badge!
                            if (_pendingDrawCount > 0)
                              Positioned(
                                top: -12,
                                right: -10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFFFF4D4D),
                                        Color(0xFFB91C1C),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                        color: Colors.white, width: 1.8),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.red.withValues(alpha: 0.6),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    '+$_pendingDrawCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    SizedBox(width: cardW * 0.34),

                    // DISCARD PILE
                    SizedBox(
                      width: cardW + 24,
                      height: cardH + 20,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (_pileVisuals.isEmpty && _topDiscard != null)
                            UnoCardWidget(
                              card: _topDiscard,
                              width: cardW,
                              height: cardH,
                              activeWildColor: _activeColor,
                            )
                          else
                            for (int i = 0; i < _pileVisuals.length; i++)
                              Transform.translate(
                                offset: _pileVisuals[i].jitter,
                                child: Transform.rotate(
                                  angle: _pileVisuals[i].angle,
                                  child: UnoCardWidget(
                                    key: ValueKey(_pileVisuals[i].seq),
                                    card: _pileVisuals[i].card,
                                    width: cardW,
                                    height: cardH,
                                    activeWildColor: i == _pileVisuals.length - 1
                                        ? _activeColor
                                        : null,
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Active Color + Turn Direction Pill (Color-blind accessible with text & icons!)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.50),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: activeLight.withValues(alpha: 0.72),
                      width: 1.4,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activeCol,
                          border: Border.all(color: Colors.white, width: 1.4),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        unoColorLabel(_activeColor).toUpperCase(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        _direction == 1
                            ? Icons.rotate_right_rounded
                            : Icons.rotate_left_rounded,
                        color: const Color(0xFFFDE68A),
                        size: 16,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        _direction == 1 ? 'CW' : 'CCW',
                        style: const TextStyle(
                          color: Color(0xFFFDE68A),
                          fontWeight: FontWeight.w800,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),

                if (_pendingDrawCount > 0 && _isMyTurn) ...[
                  const SizedBox(height: 6),
                  Text(
                    _playableCardIds.isNotEmpty
                        ? 'Stack ${_pendingDrawType == UnoCardType.wildDrawFour ? "+4" : "+2"} or tap DRAW (+$_pendingDrawCount)!'
                        : 'Tap DRAW to take +$_pendingDrawCount cards',
                    style: const TextStyle(
                      color: Color(0xFFFDE047),
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),

            // Flying card animation layer (swoops from seat to discard!)
            if (_flyingCard != null)
              AnimatedBuilder(
                animation: _cardFlightController,
                builder: (_, __) {
                  final t = Curves.easeOutCubic.transform(_cardFlightController.value);
                  final fromMe = _flyingCard!.playedBy == _mySeat;
                  final startOffset = fromMe
                      ? Offset(0, centerH * 0.48)
                      : Offset(0, -centerH * 0.44);
                  final targetOffset = Offset(cardW * 0.67, 0) + _flyingCard!.jitter;
                  final pos = Offset.lerp(startOffset, targetOffset, t)!;
                  final scale = 0.78 + 0.22 * t;
                  return Transform.translate(
                    offset: pos,
                    child: Transform.rotate(
                      angle: _flyingCard!.angle * t,
                      child: Transform.scale(
                        scale: scale,
                        child: UnoCardWidget(
                          card: _flyingCard!.card,
                          width: cardW,
                          height: cardH,
                          activeWildColor: _activeColor,
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Flying drawn-cards animation layer (shoots cards from Draw Pile to target seat!)
            if (_flyingDrawBatch != null)
              AnimatedBuilder(
                animation: _drawFlightController,
                builder: (_, __) {
                  final batch = _flyingDrawBatch!;
                  final toMe = batch.targetSeat == _mySeat;
                  final origin = Offset(-cardW * 0.67, 0);
                  Offset dest;
                  if (toMe) {
                    dest = Offset(0, centerH * 0.48);
                  } else if (_maxPlayers == 4) {
                    final rel = (batch.targetSeat - _mySeat + 4) % 4;
                    if (rel == 1) {
                      dest = Offset(-cardW * 1.35, -centerH * 0.42);
                    } else if (rel == 3) {
                      dest = Offset(cardW * 1.35, -centerH * 0.42);
                    } else {
                      dest = Offset(0, -centerH * 0.46);
                    }
                  } else {
                    dest = Offset(0, -centerH * 0.46);
                  }

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      for (int i = 0; i < batch.count; i++)
                        Builder(
                          builder: (_) {
                            final startAt = i * 0.10;
                            final localT = ((_drawFlightController.value - startAt) /
                                    (1.0 - startAt).clamp(0.25, 1.0))
                                .clamp(0.0, 1.0);
                            if (localT <= 0.0) return const SizedBox.shrink();
                            final curved = Curves.easeOutCubic.transform(localT);
                            final spread = Offset((i - (batch.count - 1) / 2) * 12.0, 0);
                            final pos = Offset.lerp(origin, dest + spread, curved)!;
                            final alpha = localT > 0.85
                                ? (1.0 - (localT - 0.85) / 0.15).clamp(0.0, 1.0)
                                : 1.0;
                            return Opacity(
                              opacity: alpha,
                              child: Transform.translate(
                                offset: pos,
                                child: Transform.rotate(
                                  angle: (i.isEven ? 1 : -1) * 0.25 * curved,
                                  child: UnoCardWidget(
                                    card: null,
                                    faceDown: true,
                                    width: cardW * 0.68,
                                    height: cardH * 0.68,
                                    localCardBackFile: _localCardBackFile,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  );
                },
              ),

            // Dramatic special card visual burst overlay (Skip, Reverse, +2/+4, Wild Color, UNO!, Caught!)
            if (_specialFxEvent != null)
              UnoSpecialFxOverlay(
                key: ValueKey(_specialFxEvent!.id),
                event: _specialFxEvent!,
                animation: _specialFxController,
              ),

            // Dramatic floating action callout banner
            if (_bannerText != null)
              Positioned(
                top: 8,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Container(
                    key: ValueKey(_bannerText),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _bannerColor.withValues(alpha: 0.85),
                        width: 1.6,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _bannerColor.withValues(alpha: 0.35),
                          blurRadius: 14,
                        ),
                      ],
                    ),
                    child: Text(
                      _bannerText!,
                      style: TextStyle(
                        color: _bannerColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 13.5,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  // ---------- Action Strip (Turn Status + UNO! + CATCH! + Keep & Pass) ----------

  Widget _buildActionStrip({
    required bool showUnoBtn,
    required bool showCatchBtn,
  }) {
    final myEmote = _activeEmotes[_mySeat];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Row(
        children: [
          // Turn Status Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: _isMyTurn
                  ? const Color(0xFFF5B237)
                  : Colors.black.withValues(alpha: 0.44),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _isMyTurn
                    ? const Color(0xFFFDE68A)
                    : Colors.white.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isMyTurn
                      ? 'YOUR TURN'
                      : '${_seatName(_currentPlayer)}\'s turn',
                  style: TextStyle(
                    color: _isMyTurn ? const Color(0xFF2D1B02) : Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
                if (_isMyTurn && _isMp) ...[
                  const SizedBox(width: 6),
                  _turnTimerBadge(),
                ],
                if (myEmote != null) ...[
                  const SizedBox(width: 6),
                  Text(myEmote, style: const TextStyle(fontSize: 14)),
                ],
              ],
            ),
          ),

          const Spacer(),

          if (_canPassAfterDraw && _isMyTurn)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ElevatedButton(
                onPressed: _onTapPassTurn,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF334155),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                ),
                child: const Text(
                  'Keep & Pass',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
            ),

          if (showCatchBtn)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: _onTapCatchUno,
                child: AnimatedBuilder(
                  animation: _pulseController,
                  builder: (_, child) => Transform.scale(
                    scale: _reduceMotion
                        ? 1.0
                        : 1.0 + _pulseController.value * 0.08,
                    child: child,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF5E3A), Color(0xFFDC2626)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white, width: 1.8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.red.withValues(alpha: 0.55),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: const Text(
                      'CATCH! +2',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),

          if (showUnoBtn)
            GestureDetector(
              onTap: _onTapCallUno,
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (_, child) => Transform.scale(
                  scale: _reduceMotion
                      ? 1.0
                      : 1.0 + _pulseController.value * 0.10,
                  child: child,
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFEF4444), Color(0xFFF59E0B)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFFFDE68A),
                      width: 2.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.6),
                        blurRadius: 14,
                      ),
                    ],
                  ),
                  child: const Text(
                    'UNO!',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      fontSize: 15,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------- Interactive Player Hand Carousel ----------

  Widget _buildPlayerHandArea(List<UnoCard> sortedHand) {
    final playable = _playableCardIds;
    const cardW = 74.0;
    const cardH = 110.0;
    final overlap = sortedHand.length > 9
        ? 42.0
        : (sortedHand.length > 6 ? 50.0 : 60.0);

    return Container(
      height: 142,
      padding: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.black.withValues(alpha: 0.58),
            Colors.transparent,
          ],
        ),
      ),
      child: sortedHand.isEmpty
          ? const Center(
              child: Text(
                'Hand cleared!',
                style: TextStyle(
                  color: Color(0xFFFDE047),
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
            )
          : Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: SizedBox(
                  width: (sortedHand.length - 1) * overlap + cardW + 8,
                  height: 132,
                  child: Stack(
                    alignment: Alignment.bottomLeft,
                    clipBehavior: Clip.none,
                    children: [
                      for (int i = 0; i < sortedHand.length; i++)
                        Builder(
                          builder: (_) {
                            final card = sortedHand[i];
                            final canPlay =
                                _isMyTurn && playable.contains(card.id);
                            final isDrawnCard =
                                _drawnCardId != null && card.id == _drawnCardId;
                            final shouldDim = _isMyTurn && !canPlay;

                            return AnimatedPositioned(
                              key: ValueKey(card.id),
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              left: i * overlap,
                              bottom: canPlay ? 16 : 2,
                              child: GestureDetector(
                                onTap: canPlay ? () => _onTapHandCard(card) : null,
                                child: UnoCardWidget(
                                  card: card,
                                  width: cardW,
                                  height: cardH,
                                  playable: canPlay,
                                  dimmed: shouldDim,
                                  highlighted: isDrawnCard,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildEmoteBarOverlay() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF180E2B).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFFF5B237).withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 16,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in _quickEmotes)
            GestureDetector(
              onTap: () => _sendEmote(e),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  e,
                  style: TextStyle(
                    fontSize: e.length > 2 ? 13 : 20,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------- R2 Resource Loader Splash Screen ----------

  Widget _buildResourceLoadingScreen() {
    final p = _loadProgress;
    final hasError = p.error != null;
    final showBytes = p.totalBytes > 0;

    return Scaffold(
      backgroundColor: const Color(0xFF100A1F),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.2),
              radius: 1.0,
              colors: [Color(0xFF3A1652), Color(0xFF100A1F)],
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_ios_new_rounded,
                      color: Colors.white, size: 20),
                ),
              ),
              const Spacer(),
              Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: const Color(0xFFF5B237).withValues(alpha: 0.78),
                    width: 2.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                      blurRadius: 28,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: CachedNetworkImage(
                  imageUrl: UnoAssets.iconUrl,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(
                    color: const Color(0xFF28123F),
                    child: const Icon(Icons.style_rounded,
                        color: Color(0xFFF5B237), size: 48),
                  ),
                  errorWidget: (_, __, ___) => Container(
                    color: const Color(0xFF28123F),
                    child: const Icon(Icons.style_rounded,
                        color: Color(0xFFF5B237), size: 48),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'KATS UNO',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.6,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Live 1v1 & 4-Player Card Arena',
                style: TextStyle(
                  color: Color(0xFFD8B4FE),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (!hasError) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        p.statusText,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFE2E8F0),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (showBytes)
                      Text(
                        '${p.percent}%',
                        style: const TextStyle(
                          color: Color(0xFFFACC15),
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 11,
                    width: double.infinity,
                    color: const Color(0xFF1E1B3A),
                    child: showBytes
                        ? FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: p.fraction.clamp(0.03, 1.0),
                            child: Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0xFFEF4444),
                                    Color(0xFFF5B237),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : const LinearProgressIndicator(
                            backgroundColor: Color(0xFF1E1B3A),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFFF5B237),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  showBytes
                      ? 'Downloading Resources • ${p.downloadedMb} MB / ${p.totalMb} MB'
                      : 'Connecting to KatsKlub R2...',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ] else ...[
                const Text(
                  'Failed to download UNO resources',
                  style: TextStyle(
                    color: Color(0xFFF87171),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() => _isLoadingResources = false);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.25)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Play Offline'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _initResources,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF5B237),
                          foregroundColor: const Color(0xFF2D1B02),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text(
                          'Retry Download',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnoRuleRow extends StatelessWidget {
  const _UnoRuleRow(this.label, this.desc);

  final String label;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            decoration: BoxDecoration(
              color: const Color(0xFF2D194D),
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFFFDE68A),
                fontWeight: FontWeight.w900,
                fontSize: 11,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              desc,
              style: const TextStyle(
                color: Color(0xFFE2E8F0),
                fontSize: 12.5,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
