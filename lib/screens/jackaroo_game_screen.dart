import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../games/jackaroo/jackaroo_ai.dart';
import '../games/jackaroo/jackaroo_assets.dart';
import '../games/jackaroo/jackaroo_board_layout.dart';
import '../games/jackaroo/jackaroo_board_painter.dart';
import '../games/jackaroo/jackaroo_engine.dart';
import '../games/jackaroo/jackaroo_models.dart';
import '../games/jackaroo/jackaroo_multiplayer_models.dart';
import '../games/jackaroo/jackaroo_resource_manager.dart';
import '../games/jackaroo/jackaroo_sfx.dart';
import '../models/user.dart';
import '../services/feed_service.dart';

/// Optional lightweight peer descriptor when launching Solo Jackaroo from a Voice Room.
class JackarooPeerInfo {
  const JackarooPeerInfo({
    required this.name,
    this.avatarUrl = '',
    this.avatarFrame,
  });

  final String name;
  final String avatarUrl;
  final String? avatarFrame;
}

class JackarooGameScreen extends StatefulWidget {
  const JackarooGameScreen({
    required this.user,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    this.multiplayerTable,
    this.initialRemoteState,
    super.key,
  });

  final User user;

  /// Non-null when launched from inside a live Voice Room.
  final String? voiceRoomTitle;

  /// Up to 3 peers from the active Voice Room (used in Solo offline mode).
  final List<JackarooPeerInfo> voiceRoomPeers;

  /// Non-null when running in Phase 2 live Socket.IO 2v2 Multiplayer mode.
  final JackarooTableSummary? multiplayerTable;
  final JackarooRemoteState? initialRemoteState;

  bool get isMultiplayer =>
      multiplayerTable != null && initialRemoteState != null;

  @override
  State<JackarooGameScreen> createState() => _JackarooGameScreenState();
}

class _JackarooGameScreenState extends State<JackarooGameScreen>
    with TickerProviderStateMixin {
  late JackarooEngine _engine;
  late JackarooAi _ai;
  late JackarooSfx _sfx;
  late List<JackarooSeatProfile> _seats;

  // Live Multiplayer state
  JackarooTableSummary? _mpTable;
  JackarooRemoteState? _remoteState;
  bool _pendingServerMove = false;
  int _coinsWonThisMatch = 0;
  final Map<int, String> _activeEmotes = {};
  final Map<int, Timer> _emoteTimers = {};
  Timer? _countdownTicker;
  int _remainingTurnSeconds = 0;

  JackarooAiDifficulty _difficulty = JackarooAiDifficulty.smart;
  bool _sfxMuted = false;
  bool _bgmEnabled = true;
  bool _reduceMotion = false;
  int _totalWins = 0;

  // R2 Resource Loader state
  bool _isLoadingResources = true;
  JackarooLoadProgress _loadProgress = const JackarooLoadProgress(
    downloadedBytes: 0,
    totalBytes: 0,
    statusText: 'Checking game resources...',
    isDownloading: false,
    isComplete: false,
  );
  String? _localCardBackPath;

  // Human interaction state
  JackarooCard? _selectedCard;
  int? _selectedMarbleId;
  int? _selectedOptionSteps;
  bool _tenBurnMode = false;
  bool _isAnimating = false;

  // Zero-rebuild 120fps repaint-driven animation controllers + VFX state
  final JackarooVfxState _vfx = JackarooVfxState();
  late final AnimationController _pulseController;
  late final AnimationController _motionController;
  late final AnimationController _knockbackController;
  late final AnimationController _vfxController;
  late final AnimationController _shakeController;
  late final Listenable _boardRepaintListenable;

  ImageStream? _woodImageStream;
  ImageStreamListener? _woodImageListener;

  double _shakeTrauma = 0.0;
  String? _bannerText;
  Color _bannerColor = const Color(0xFFFACC15);
  Timer? _bannerTimer;
  Timer? _botTimer;
  double _lastBoardSize = 340.0;

  static const List<String> _quickEmotes = ['🔥', '😂', '👏', '😱', '🤝', 'GG!'];

  // ---------- Unified Accessors (Solo Engine OR Live Multiplayer Server) ----------

  bool get _isMp => widget.isMultiplayer;
  int get _mySeat => _isMp ? (_remoteState?.yourSeat ?? 0) : 0;
  int get _myTeam => _mySeat % 2;
  int get _partnerSeat => (_mySeat + 2) % 4;
  int get _rightSeat => (_mySeat + 1) % 4;
  int get _leftSeat => (_mySeat + 3) % 4;

  List<JackarooMarble> get _marbles =>
      _isMp ? (_remoteState?.marbles ?? const []) : _engine.marbles;

  int get _currentPlayer =>
      _isMp ? (_remoteState?.currentPlayer ?? 0) : _engine.currentPlayer;

  int? get _winningTeam =>
      _isMp ? _remoteState?.winningTeam : _engine.winningTeam;

  int get _drawPileCount =>
      _isMp ? (_remoteState?.drawPileCount ?? 0) : _engine.drawPile.length;

  JackarooCard? get _lastPlayedCard =>
      _isMp ? _remoteState?.lastPlayedCard : _engine.lastPlayedCard;

  int? get _lastPlayedBy =>
      _isMp ? _remoteState?.lastPlayedBy : _engine.lastPlayedBy;

  int get _turnNumber =>
      _isMp ? (_remoteState?.turnNumber ?? 0) : _engine.turnNumber;

  bool get _mustBurnCurrentTurn => _isMp
      ? (_remoteState?.mustBurnCurrentTurn ?? false)
      : _engine.mustBurnCurrentTurn;

  List<JackarooCard> get _myHand =>
      _isMp ? (_remoteState?.yourHand ?? const []) : _engine.hands[0];

  int _handCountFor(int seat) => _isMp
      ? (_remoteState != null && seat < _remoteState!.handCounts.length
          ? _remoteState!.handCounts[seat]
          : 0)
      : _engine.hands[seat].length;

  int _homeCountForTeam(int team) => _marbles
      .where((m) => (m.owner % 2) == team && m.zone == MarbleZone.home)
      .length;

  bool _isSeatHomeComplete(int seat) =>
      _marbles.where((m) => m.owner == seat && m.zone == MarbleZone.home).length == 4;

  @override
  void initState() {
    super.initState();
    _engine = JackarooEngine();
    _ai = JackarooAi(difficulty: _difficulty);
    _sfx = JackarooSfx(
      muted: _sfxMuted,
      bgmEnabled: _bgmEnabled,
      isInVoiceRoom: widget.voiceRoomTitle != null,
    );

    if (_isMp) {
      _mpTable = widget.multiplayerTable;
      _remoteState = widget.initialRemoteState;
      _seats = buildSeatProfilesFromRemote(_mpTable!, widget.user.id);
      _bindMultiplayerSockets();
      _startTurnCountdownTicker();
    } else {
      _seats = _buildSoloSeatProfiles();
    }

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )
      ..addListener(() {
        _vfx.pulsePhase = _pulseController.value;
      })
      ..repeat();

    _motionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..addListener(() {
        _vfx.motionProgress = _motionController.value;
      });

    _knockbackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..addListener(() {
        _vfx.knockbackProgress = _knockbackController.value;
      });

    _vfxController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..addListener(() {
        _vfx.vfxProgress = _vfxController.value;
      });

    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );

    _boardRepaintListenable = Listenable.merge([
      _pulseController,
      _motionController,
      _knockbackController,
      _vfxController,
    ]);

    _loadStats();
    _initResources();
  }

  // ---------- Socket.IO Live Multiplayer Sync ----------

  void _bindMultiplayerSockets() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.on('jackaroo:move_applied', _onRemoteMoveApplied);
    socket.on('jackaroo:table_state', _onRemoteTableState);
    socket.on('jackaroo:emote_received', _onRemoteEmote);
    socket.on('jackaroo:error', _onRemoteError);
  }

  void _unbindMultiplayerSockets() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('jackaroo:move_applied', _onRemoteMoveApplied);
    socket.off('jackaroo:table_state', _onRemoteTableState);
    socket.off('jackaroo:emote_received', _onRemoteEmote);
    socket.off('jackaroo:error', _onRemoteError);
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
      if (nextSec != _remainingTurnSeconds) {
        setState(() => _remainingTurnSeconds = nextSec);
      }
    });
  }

  void _onRemoteTableState(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    if (data['table'] is Map) {
      final t = JackarooTableSummary.fromJson(
        Map<String, dynamic>.from(data['table'] as Map),
      );
      if (_mpTable != null && t.tableId != _mpTable!.tableId) return;
      if (t.status == 'waiting') {
        // Table reset for rematch -> pop back to Lobby waiting view!
        Navigator.of(context).pop();
        return;
      }
      _mpTable = t;
      _seats = buildSeatProfilesFromRemote(t, widget.user.id);
    }
    if (data['state'] is Map) {
      setState(() {
        _remoteState = JackarooRemoteState.fromJson(
          Map<String, dynamic>.from(data['state'] as Map),
        );
        _pendingServerMove = false;
      });
    }
  }

  Future<void> _onRemoteMoveApplied(dynamic raw) async {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    if (data['table'] is Map) {
      final t = JackarooTableSummary.fromJson(
        Map<String, dynamic>.from(data['table'] as Map),
      );
      if (_mpTable != null && t.tableId != _mpTable!.tableId) return;
      _mpTable = t;
      _seats = buildSeatProfilesFromRemote(t, widget.user.id);
    }
    if (data['state'] is! Map || data['move'] is! Map) return;

    final nextState = JackarooRemoteState.fromJson(
      Map<String, dynamic>.from(data['state'] as Map),
    );
    final move = parseRemoteMove(Map<String, dynamic>.from(data['move'] as Map));
    final prevMarbles = (data['prevMarbles'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((m) => parseRemoteMarble(Map<String, dynamic>.from(m)))
        .toList();
    final eventNames = (data['events'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    final payouts = data['payouts'] is Map
        ? Map<String, dynamic>.from(data['payouts'] as Map)
        : const <String, dynamic>{};
    final myPayout = (payouts[widget.user.id.toString()] as num?)?.toInt() ?? 0;

    await _animateAndApplyRemoteMove(
      move: move,
      prevMarbles: prevMarbles.length == 16 ? prevMarbles : _marbles,
      nextState: nextState,
      eventNames: eventNames,
      myPayout: myPayout,
    );
  }

  void _onRemoteEmote(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final seatIdx = (raw['seatIndex'] as num?)?.toInt();
    final emote = raw['emote']?.toString();
    if (seatIdx == null || emote == null) return;
    _emoteTimers[seatIdx]?.cancel();
    setState(() => _activeEmotes[seatIdx] = emote);
    _emoteTimers[seatIdx] = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _activeEmotes.remove(seatIdx));
    });
  }

  void _onRemoteError(dynamic raw) {
    if (!mounted) return;
    setState(() => _pendingServerMove = false);
    final msg = (raw is Map ? raw['message']?.toString() : null) ?? 'Move rejected';
    _showBanner(msg, const Color(0xFFEF4444));
  }

  void _sendEmote(String emote) {
    if (!_isMp || _mpTable == null) return;
    HapticFeedback.selectionClick();
    FeedService.getSocket()?.emit('jackaroo:emote', {
      'tableId': _mpTable!.tableId,
      'emote': emote,
    });
  }

  void _requestRematch() {
    if (!_isMp || _mpTable == null) {
      _startNewSoloGame();
      return;
    }
    FeedService.getSocket()?.emit('jackaroo:rematch', {
      'tableId': _mpTable!.tableId,
    });
  }

  // ---------- R2 Resource Loader ----------

  Future<void> _initResources() async {
    if (JackarooResourceManager.instance.isReady) {
      await _decodeCachedAssets();
      unawaited(_sfx.syncBgm());
      if (mounted) setState(() => _isLoadingResources = false);
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingResources = true;
        _loadProgress = const JackarooLoadProgress(
          downloadedBytes: 0,
          totalBytes: 0,
          statusText: 'Checking game resources...',
          isDownloading: false,
          isComplete: false,
        );
      });
    }

    final ok = await JackarooResourceManager.instance.ensureResources(
      onProgress: (p) {
        if (mounted) setState(() => _loadProgress = p);
      },
    );

    if (!mounted) return;
    if (ok) {
      await _decodeCachedAssets();
      unawaited(_sfx.syncBgm());
      await Future.delayed(const Duration(milliseconds: 200));
      if (mounted) setState(() => _isLoadingResources = false);
    } else if (_loadProgress.error == null) {
      _loadWoodBoardTexture();
      if (mounted) setState(() => _isLoadingResources = false);
    }
  }

  Future<void> _decodeCachedAssets() async {
    final rm = JackarooResourceManager.instance;
    _localCardBackPath = rm.localPathFor('card_back');
    final boardPath = rm.localPathFor('wood_board');
    if (boardPath != null && File(boardPath).existsSync()) {
      try {
        final bytes = await File(boardPath).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        if (mounted) _vfx.woodBoardImage = frame.image;
        return;
      } catch (_) {}
    }
    _loadWoodBoardTexture();
  }

  void _loadWoodBoardTexture() {
    final provider = CachedNetworkImageProvider(JackarooAssets.woodBoardUrl);
    final stream = provider.resolve(const ImageConfiguration());
    final listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        if (!mounted) return;
        _vfx.woodBoardImage = info.image;
        setState(() {});
      },
      onError: (_, __) {},
    );
    stream.addListener(listener);
    _woodImageStream = stream;
    _woodImageListener = listener;
  }

  List<JackarooSeatProfile> _buildSoloSeatProfiles() {
    final defaults = [
      const JackarooPeerInfo(name: 'Enzo Bot'),
      const JackarooPeerInfo(name: 'Mika Partner'),
      const JackarooPeerInfo(name: 'Sam Bot'),
    ];
    final peers = <JackarooPeerInfo>[
      for (int i = 0; i < 3; i++)
        i < widget.voiceRoomPeers.length ? widget.voiceRoomPeers[i] : defaults[i],
    ];
    final humanName = (widget.user.fullName?.trim().isNotEmpty == true)
        ? widget.user.fullName!.trim()
        : (widget.user.username ?? 'You');

    return [
      JackarooSeatProfile(
        seatIndex: 0,
        name: humanName,
        isHuman: true,
        color: kJackarooSeatColors[0],
        accentColor: kJackarooSeatAccents[0],
        avatarUrl: widget.user.avatarUrl ?? '',
        avatarFrame: widget.user.avatarFrame,
      ),
      JackarooSeatProfile(
        seatIndex: 1,
        name: peers[0].name,
        isHuman: false,
        color: kJackarooSeatColors[1],
        accentColor: kJackarooSeatAccents[1],
        avatarUrl: peers[0].avatarUrl,
        avatarFrame: peers[0].avatarFrame,
      ),
      JackarooSeatProfile(
        seatIndex: 2,
        name: peers[1].name,
        isHuman: false,
        color: kJackarooSeatColors[2],
        accentColor: kJackarooSeatAccents[2],
        avatarUrl: peers[1].avatarUrl,
        avatarFrame: peers[1].avatarFrame,
      ),
      JackarooSeatProfile(
        seatIndex: 3,
        name: peers[2].name,
        isHuman: false,
        color: kJackarooSeatColors[3],
        accentColor: kJackarooSeatAccents[3],
        avatarUrl: peers[2].avatarUrl,
        avatarFrame: peers[2].avatarFrame,
      ),
    ];
  }

  Future<void> _loadStats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'jackaroo_wins_${widget.user.username ?? "anonymous"}';
      if (mounted) setState(() => _totalWins = prefs.getInt(key) ?? 0);
    } catch (_) {}
  }

  Future<void> _incrementWins() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'jackaroo_wins_${widget.user.username ?? "anonymous"}';
      final next = _totalWins + 1;
      await prefs.setInt(key, next);
      if (mounted) setState(() => _totalWins = next);
    } catch (_) {}
  }

  @override
  void dispose() {
    if (_isMp) {
      _unbindMultiplayerSockets();
      if (_mpTable != null && _winningTeam == null) {
        FeedService.getSocket()?.emit('jackaroo:leave_table', {
          'tableId': _mpTable!.tableId,
        });
      }
    }
    _countdownTicker?.cancel();
    for (final t in _emoteTimers.values) {
      t.cancel();
    }
    if (_woodImageStream != null && _woodImageListener != null) {
      _woodImageStream!.removeListener(_woodImageListener!);
    }
    _botTimer?.cancel();
    _bannerTimer?.cancel();
    _pulseController.dispose();
    _motionController.dispose();
    _knockbackController.dispose();
    _vfxController.dispose();
    _shakeController.dispose();
    _sfx.dispose();
    super.dispose();
  }

  void _startNewSoloGame() {
    _botTimer?.cancel();
    _bannerTimer?.cancel();
    _motionController.stop();
    _knockbackController.stop();
    _vfxController.stop();
    _vfx.clearAnimations();
    _vfx.particles = const [];
    _vfx.ripples = const [];

    setState(() {
      _engine = JackarooEngine(seed: DateTime.now().microsecondsSinceEpoch);
      _selectedCard = null;
      _selectedMarbleId = null;
      _selectedOptionSteps = null;
      _tenBurnMode = false;
      _isAnimating = false;
      _bannerText = 'New 2v2 Match! Your Turn';
      _bannerColor = const Color(0xFF38BDF8);
    });
    _scheduleBannerClear();
  }

  void _showBanner(String text, Color color) {
    _bannerTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _bannerText = text;
      _bannerColor = color;
    });
    _scheduleBannerClear();
  }

  void _scheduleBannerClear() {
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(milliseconds: 1900), () {
      if (mounted) setState(() => _bannerText = null);
    });
  }

  void _triggerShake(double trauma) {
    if (_reduceMotion) return;
    _shakeTrauma = trauma.clamp(0.0, 1.0);
    _shakeController.forward(from: 0.0);
  }

  void _triggerImpactVfx({
    required List<Offset> origins,
    required Color primaryColor,
    Color? secondaryColor,
    int particlesPerOrigin = 16,
    bool starBurst = false,
    double rippleRadius = 38.0,
  }) {
    if (_reduceMotion) return;
    final rng = math.Random();
    final parts = <JackarooParticle>[];
    final rips = <JackarooRipple>[];

    for (final origin in origins) {
      rips.add(JackarooRipple(
        center: origin,
        color: primaryColor,
        maxRadius: rippleRadius,
        strokeWidth: 3.0,
      ));
      rips.add(JackarooRipple(
        center: origin,
        color: secondaryColor ?? Colors.white,
        maxRadius: rippleRadius * 0.72,
        strokeWidth: 2.0,
        delay: 0.14,
      ));
      for (int i = 0; i < particlesPerOrigin; i++) {
        final angle = (2 * math.pi * i / particlesPerOrigin) +
            (rng.nextDouble() - 0.5) * 0.35;
        parts.add(JackarooParticle(
          origin: origin,
          angle: angle,
          speed: 24 + rng.nextDouble() * 38,
          color: i % 3 == 0
              ? Colors.white
              : (i.isEven
                  ? primaryColor
                  : (secondaryColor ?? const Color(0xFFFDE047))),
          radius: 2.4 + rng.nextDouble() * 2.6,
          isStar: starBurst || i % 3 == 0,
          gravity: starBurst ? -10.0 : 12.0,
        ));
      }
    }

    _vfx.particles = parts;
    _vfx.ripples = rips;
    _vfxController.forward(from: 0.0);
  }

  // ---------- Legal move filtering for human turn ----------

  bool get _isHumanTurn =>
      _currentPlayer == _mySeat &&
      _winningTeam == null &&
      !_isAnimating &&
      !_pendingServerMove;

  List<JackarooMove> get _allHumanLegalMoves {
    if (!_isHumanTurn) return const [];
    return _isMp
        ? (_remoteState?.legalMoves ?? const [])
        : _engine.getLegalMoves(0);
  }

  bool get _humanMustBurnOnly =>
      _isHumanTurn &&
      _allHumanLegalMoves.isNotEmpty &&
      _allHumanLegalMoves.every((m) => m.type == JackarooMoveType.burnCard);

  List<JackarooMove> get _movesForSelectedCard {
    if (!_isHumanTurn || _selectedCard == null) return const [];
    return _allHumanLegalMoves
        .where((m) => m.card.id == _selectedCard!.id)
        .toList();
  }

  List<JackarooMove> get _filteredMovesForSelectedCard {
    final base = _movesForSelectedCard;
    if (_selectedCard == null) return const [];
    final rank = _selectedCard!.rank;

    if (rank == JackarooRank.ace || rank == JackarooRank.king) {
      if (_selectedOptionSteps == null) return base;
      if (_selectedOptionSteps == 0) {
        return base
            .where((m) => m.type == JackarooMoveType.deployFromBase)
            .toList();
      }
      return base
          .where((m) =>
              m.type != JackarooMoveType.deployFromBase &&
              m.steps == _selectedOptionSteps)
          .toList();
    }
    if (rank == JackarooRank.ten) {
      if (_tenBurnMode) {
        return base
            .where((m) => m.type == JackarooMoveType.tenBurnNext)
            .toList();
      }
      return base
          .where((m) => m.type == JackarooMoveType.moveForward)
          .toList();
    }
    if (rank == JackarooRank.seven && _selectedOptionSteps != null) {
      if (_selectedOptionSteps == 7) {
        return base
            .where((m) => m.type == JackarooMoveType.moveForward)
            .toList();
      }
      return base
          .where((m) =>
              m.type == JackarooMoveType.splitSeven &&
              m.steps == _selectedOptionSteps)
          .toList();
    }
    return base;
  }

  Set<int> get _selectableMarbleIds {
    if (!_isHumanTurn || _selectedCard == null || _humanMustBurnOnly) {
      return const {};
    }
    final moves = _filteredMovesForSelectedCard;
    if (moves.isEmpty) return const {};

    if ((_selectedCard!.rank == JackarooRank.jack ||
            (_selectedCard!.rank == JackarooRank.seven &&
                _selectedOptionSteps != null &&
                _selectedOptionSteps! < 7)) &&
        _selectedMarbleId != null) {
      return moves
          .where((m) => m.marbleId == _selectedMarbleId && m.secondMarbleId != null)
          .map((m) => m.secondMarbleId!)
          .toSet();
    }

    return moves
        .where((m) => m.marbleId != null)
        .map((m) => m.marbleId!)
        .toSet();
  }

  Set<int> get _previewTrackIndices {
    if (!_isHumanTurn || _selectedCard == null || _humanMustBurnOnly) {
      return const {};
    }
    final moves = _filteredMovesForSelectedCard;
    final filtered = _selectedMarbleId != null
        ? moves.where((m) => m.marbleId == _selectedMarbleId).toList()
        : moves;
    return {
      for (final m in filtered)
        if (m.targetTrackIndex != null) m.targetTrackIndex!,
    };
  }

  List<({int owner, int homeIndex})> get _previewHomeTargets {
    if (!_isHumanTurn || _selectedCard == null || _humanMustBurnOnly) {
      return const [];
    }
    final moves = _filteredMovesForSelectedCard;
    final filtered = _selectedMarbleId != null
        ? moves.where((m) => m.marbleId == _selectedMarbleId).toList()
        : moves;
    return [
      for (final m in filtered)
        if (m.targetHomeIndex != null && m.marbleId != null)
          (owner: _marbles[m.marbleId!].owner, homeIndex: m.targetHomeIndex!),
    ];
  }

  void _onSelectCard(JackarooCard card) {
    if (!_isHumanTurn) return;
    final movesForCard =
        _allHumanLegalMoves.where((m) => m.card.id == card.id).toList();
    if (movesForCard.isEmpty) return;

    _sfx.playCardSelect();

    if (_selectedCard?.id == card.id) {
      setState(() {
        _selectedCard = null;
        _selectedMarbleId = null;
        _selectedOptionSteps = null;
        _tenBurnMode = false;
      });
      return;
    }

    int? defaultOpt;
    bool defaultTenBurn = false;
    if (!_humanMustBurnOnly) {
      if (card.rank == JackarooRank.ace) {
        final hasOut =
            movesForCard.any((m) => m.type == JackarooMoveType.deployFromBase);
        final has11 = movesForCard.any((m) => m.steps == 11);
        defaultOpt = hasOut ? 0 : (has11 ? 11 : 1);
      } else if (card.rank == JackarooRank.king) {
        final has13 =
            movesForCard.any((m) => m.type == JackarooMoveType.kingKillMove);
        final hasOut =
            movesForCard.any((m) => m.type == JackarooMoveType.deployFromBase);
        defaultOpt = hasOut ? 0 : (has13 ? 13 : null);
      } else if (card.rank == JackarooRank.ten) {
        final hasMove =
            movesForCard.any((m) => m.type == JackarooMoveType.moveForward);
        defaultTenBurn = !hasMove;
      } else if (card.rank == JackarooRank.seven) {
        final hasFull7 =
            movesForCard.any((m) => m.type == JackarooMoveType.moveForward);
        if (hasFull7) {
          defaultOpt = 7;
        } else {
          defaultOpt = movesForCard
              .where((m) => m.type == JackarooMoveType.splitSeven)
              .firstOrNull
              ?.steps;
        }
      }
    }

    setState(() {
      _selectedCard = card;
      _selectedMarbleId = null;
      _selectedOptionSteps = defaultOpt;
      _tenBurnMode = defaultTenBurn;
    });
  }

  void _onBoardTap(TapUpDetails details, double boardSize) {
    if (!_isHumanTurn || _selectedCard == null || _humanMustBurnOnly) return;
    final pos = details.localPosition;
    final moves = _filteredMovesForSelectedCard;
    if (moves.isEmpty) return;

    final tappedMarble = JackarooBoardLayout.hitTestMarble(
      pos,
      _marbles,
      boardSize,
      allowedIds: _selectableMarbleIds,
      perspectiveSeat: _mySeat,
    );

    if (tappedMarble != null) {
      final isTwoMarbleMode = _selectedCard!.rank == JackarooRank.jack ||
          (_selectedCard!.rank == JackarooRank.seven &&
              _selectedOptionSteps != null &&
              _selectedOptionSteps! < 7);

      if (isTwoMarbleMode && _selectedMarbleId != null) {
        final matching = moves
            .where((m) =>
                m.marbleId == _selectedMarbleId &&
                m.secondMarbleId == tappedMarble.id)
            .firstOrNull;
        if (matching != null) {
          _submitMove(matching);
          return;
        }
      }

      final forMarble =
          moves.where((m) => m.marbleId == tappedMarble.id).toList();
      if (!isTwoMarbleMode && forMarble.length == 1) {
        _submitMove(forMarble.first);
        return;
      }

      _sfx.playCardSelect();
      setState(() => _selectedMarbleId = tappedMarble.id);
      return;
    }

    final dest = JackarooBoardLayout.hitTestDestination(
      pos,
      boardSize,
      previewTracks: _previewTrackIndices,
      previewHomes: _previewHomeTargets,
      perspectiveSeat: _mySeat,
    );
    if (dest != null) {
      final candidate = moves.where((m) {
        if (_selectedMarbleId != null && m.marbleId != _selectedMarbleId) {
          return false;
        }
        if (dest.trackIndex != null) {
          return m.targetTrackIndex == dest.trackIndex;
        }
        if (dest.homeIndex != null && m.marbleId != null) {
          return m.targetHomeIndex == dest.homeIndex &&
              _marbles[m.marbleId!].owner == dest.homeOwner;
        }
        return false;
      }).firstOrNull;
      if (candidate != null) _submitMove(candidate);
    }
  }

  /// Sends move to Socket.IO server in Multiplayer OR executes locally in Solo mode.
  void _submitMove(JackarooMove move) {
    if (_isMp) {
      if (_pendingServerMove || _mpTable == null) return;
      setState(() {
        _pendingServerMove = true;
        _selectedCard = null;
        _selectedMarbleId = null;
        _selectedOptionSteps = null;
        _tenBurnMode = false;
      });
      FeedService.getSocket()?.emit(
        'jackaroo:play_move',
        encodeMoveForSocket(_mpTable!.tableId, move),
      );
    } else {
      _executeSoloMove(move);
    }
  }

  Future<void> _animateAndApplyRemoteMove({
    required JackarooMove move,
    required List<JackarooMarble> prevMarbles,
    required JackarooRemoteState nextState,
    required List<String> eventNames,
    required int myPayout,
  }) async {
    final boardSize = _lastBoardSize;
    final motions = _buildMotionAnimations(move, prevMarbles, boardSize);
    final knockbacks = _buildKnockbacks(move, prevMarbles, boardSize);

    setState(() {
      _isAnimating = true;
      _pendingServerMove = false;
      _selectedCard = null;
      _selectedMarbleId = null;
      _selectedOptionSteps = null;
      _tenBurnMode = false;
    });

    await _runMarbleMotionAnimation(move, motions);
    if (!mounted) return;

    _vfx.motions = const [];
    _vfx.motionProgress = 0.0;
    setState(() {
      _remoteState = nextState;
      if (myPayout > 0) _coinsWonThisMatch = myPayout;
    });

    await _playMoveOutcomeVfxAndSfx(
      move: move,
      events: eventNames,
      knockbacks: knockbacks,
      boardSize: boardSize,
      winningTeam: nextState.winningTeam,
      dealtNewRound: eventNames.contains('newDeal'),
    );

    if (mounted) setState(() => _isAnimating = false);
  }

  Future<void> _executeSoloMove(JackarooMove move) async {
    if (_isAnimating || _engine.winningTeam != null) return;

    final boardSize = _lastBoardSize;
    final prevMarbles = List<JackarooMarble>.from(_engine.marbles);
    final motions = _buildMotionAnimations(move, prevMarbles, boardSize);
    final knockbacks = _buildKnockbacks(move, prevMarbles, boardSize);

    setState(() {
      _isAnimating = true;
      _selectedCard = null;
      _selectedMarbleId = null;
      _selectedOptionSteps = null;
      _tenBurnMode = false;
    });

    await _runMarbleMotionAnimation(move, motions);
    if (!mounted) return;

    final result = _engine.applyMove(move);
    _vfx.motions = const [];
    _vfx.motionProgress = 0.0;

    await _playMoveOutcomeVfxAndSfx(
      move: move,
      events: result.events.map((e) => e.name).toList(),
      knockbacks: knockbacks,
      boardSize: boardSize,
      winningTeam: result.winningTeam,
      dealtNewRound: result.dealtNewRound,
    );

    if (!mounted) return;
    setState(() => _isAnimating = false);

    if (_engine.winningTeam == null && !_seats[_engine.currentPlayer].isHuman) {
      _scheduleBotTurn();
    }
  }

  Future<void> _runMarbleMotionAnimation(
    JackarooMove move,
    List<MarbleMotionAnim> motions,
  ) async {
    if (motions.isEmpty || _reduceMotion) return;
    final maxSteps = motions
        .map((m) => math.max(1, m.waypoints.length - 1))
        .reduce(math.max);
    final isShortHop = maxSteps <= 4 && move.type != JackarooMoveType.swapJack;
    final durationMs = move.type == JackarooMoveType.swapJack
        ? 540
        : (isShortHop
            ? (240 + maxSteps * 115).clamp(320, 720)
            : (440 + maxSteps * 52).clamp(620, 1120));
    _motionController.duration = Duration(milliseconds: durationMs);
    _vfx.motions = motions;
    _vfx.motionProgress = 0.0;

    if (!isShortHop && move.type != JackarooMoveType.swapJack) {
      _sfx.playMarbleRoll();
    }

    int lastStepSound = 0;
    bool playedFinalLand = false;
    void stepSfxListener() {
      final t = _motionController.value;
      final moveFrac = (t / 0.87).clamp(0.0, 1.0);
      final curStep = (moveFrac * maxSteps).floor();
      if (move.type != JackarooMoveType.swapJack) {
        if (curStep > lastStepSound && curStep < maxSteps) {
          lastStepSound = curStep;
          if (isShortHop || curStep.isEven) {
            _sfx.playMarbleStep(volume: isShortHop ? 0.62 : 0.36);
          }
        }
        if (!playedFinalLand && t >= 0.87) {
          playedFinalLand = true;
          if (move.capturedMarbleIds.isEmpty) {
            _sfx.playMarbleLand(volume: 0.88);
          }
        }
      }
    }

    _motionController.addListener(stepSfxListener);
    await _motionController.forward(from: 0.0);
    _motionController.removeListener(stepSfxListener);
  }

  Future<void> _playMoveOutcomeVfxAndSfx({
    required JackarooMove move,
    required List<String> events,
    required List<KnockbackMarbleAnim> knockbacks,
    required double boardSize,
    required int? winningTeam,
    required bool dealtNewRound,
  }) async {
    final actorName = _seats[move.playerIndex].name.split(' ').first;
    final actorColor = _seats[move.playerIndex].color;

    if (events.contains('victory')) {
      _sfx.playVictory();
      _triggerShake(0.65);
      _triggerImpactVfx(
        origins: [
          Offset(boardSize * 0.5, boardSize * 0.5),
          Offset(boardSize * 0.3, boardSize * 0.35),
          Offset(boardSize * 0.7, boardSize * 0.65),
        ],
        primaryColor: const Color(0xFFFACC15),
        secondaryColor: actorColor,
        particlesPerOrigin: 18,
        starBurst: true,
        rippleRadius: 58,
      );
      if (winningTeam == _myTeam) unawaited(_incrementWins());
    } else if (events.contains('capture')) {
      _sfx.playCapture();
      _triggerShake(move.type == JackarooMoveType.kingKillMove ? 0.65 : 0.48);
      final origins = knockbacks.isNotEmpty
          ? knockbacks.map((k) => k.from).toList()
          : [Offset(boardSize * 0.5, boardSize * 0.5)];
      _triggerImpactVfx(
        origins: origins,
        primaryColor: const Color(0xFFFF5E3A),
        secondaryColor: const Color(0xFFFDE047),
        particlesPerOrigin: 16,
        rippleRadius: 42,
      );
      _showBanner(
        move.capturedMarbleIds.length > 1
            ? '$actorName MULTI-KILL! ⚔️💥'
            : '$actorName CAPTURED! 💥',
        const Color(0xFFEF4444),
      );

      if (knockbacks.isNotEmpty && !_reduceMotion) {
        _vfx.knockbacks = knockbacks;
        _vfx.knockbackProgress = 0.0;
        await _knockbackController.forward(from: 0.0);
        _vfx.knockbacks = const [];
        _vfx.knockbackProgress = 0.0;
      }
    } else if (events.contains('enterHome')) {
      _sfx.playEnterHome();
      final homeOrigins = <Offset>[];
      if (move.targetHomeIndex != null && move.marbleId != null) {
        final owner = _marbles[move.marbleId!].owner;
        homeOrigins.add(JackarooBoardLayout.homePoint(
          owner,
          move.targetHomeIndex!,
          boardSize,
          perspectiveSeat: _mySeat,
        ));
      }
      if (move.secondTargetHomeIndex != null && move.secondMarbleId != null) {
        final owner = _marbles[move.secondMarbleId!].owner;
        homeOrigins.add(JackarooBoardLayout.homePoint(
          owner,
          move.secondTargetHomeIndex!,
          boardSize,
          perspectiveSeat: _mySeat,
        ));
      }
      _triggerImpactVfx(
        origins: homeOrigins,
        primaryColor: const Color(0xFFFACC15),
        secondaryColor: const Color(0xFF4ADE80),
        particlesPerOrigin: 18,
        starBurst: true,
        rippleRadius: 44,
      );
      _showBanner('$actorName SAFE HOME! 🏠✨', const Color(0xFF22C55E));
    } else if (events.contains('swap')) {
      _sfx.playSwap();
      final origins = <Offset>[];
      if (move.marbleId != null) {
        origins.add(JackarooBoardLayout.marblePosition(
          _marbles[move.marbleId!],
          boardSize,
          perspectiveSeat: _mySeat,
        ));
      }
      if (move.secondMarbleId != null) {
        origins.add(JackarooBoardLayout.marblePosition(
          _marbles[move.secondMarbleId!],
          boardSize,
          perspectiveSeat: _mySeat,
        ));
      }
      _triggerImpactVfx(
        origins: origins,
        primaryColor: const Color(0xFFC084FC),
        secondaryColor: const Color(0xFF38BDF8),
        particlesPerOrigin: 12,
        starBurst: true,
        rippleRadius: 34,
      );
      _showBanner('$actorName SWAPPED! 🔄', const Color(0xFFA855F7));
    } else if (events.contains('burnNext')) {
      _sfx.playBurn();
      _triggerImpactVfx(
        origins: [Offset(boardSize * 0.5, boardSize * 0.5)],
        primaryColor: const Color(0xFFF97316),
        secondaryColor: const Color(0xFFEF4444),
        particlesPerOrigin: 14,
        rippleRadius: 46,
      );
      final nextSeat = _seats[(move.playerIndex + 1) % 4].name.split(' ').first;
      _showBanner('$actorName played 10 • $nextSeat burns! 🔥',
          const Color(0xFFF97316));
    } else if (events.contains('burnSelf')) {
      _sfx.playBurn();
      _showBanner(
        '$actorName burned ${move.card.rankLabel}${move.card.suitSymbol}',
        const Color(0xFF94A3B8),
      );
    } else if (events.contains('deploy')) {
      _sfx.playDeploy();
      if (move.targetTrackIndex != null) {
        _triggerImpactVfx(
          origins: [
            JackarooBoardLayout.trackPoint(
              move.targetTrackIndex!,
              boardSize,
              perspectiveSeat: _mySeat,
            ),
          ],
          primaryColor: const Color(0xFFFACC15),
          secondaryColor: actorColor,
          particlesPerOrigin: 10,
          rippleRadius: 30,
        );
      }
      _showBanner('$actorName deployed marble! 🛡️', actorColor);
    } else if (move.marbleId != null && !_reduceMotion) {
      final landingPos = JackarooBoardLayout.marblePosition(
        _marbles[move.marbleId!],
        boardSize,
        perspectiveSeat: _mySeat,
      );
      _vfx.particles = const [];
      _vfx.ripples = [
        JackarooRipple(
          center: landingPos,
          color: actorColor,
          maxRadius: 24,
          strokeWidth: 2.0,
        ),
      ];
      _vfxController.forward(from: 0.0);
    }

    if (dealtNewRound && winningTeam == null) {
      Future.delayed(const Duration(milliseconds: 850), () {
        if (mounted && _winningTeam == null) {
          _showBanner('New Round Dealt! 🃏', const Color(0xFF38BDF8));
        }
      });
    }
  }

  List<KnockbackMarbleAnim> _buildKnockbacks(
    JackarooMove move,
    List<JackarooMarble> boardBefore,
    double boardSize,
  ) {
    final out = <KnockbackMarbleAnim>[];
    for (int i = 0; i < move.capturedMarbleIds.length; i++) {
      final capId = move.capturedMarbleIds[i];
      if (capId < 0 || capId >= boardBefore.length) continue;
      final victim = boardBefore[capId];
      out.add(KnockbackMarbleAnim(
        marbleId: victim.id,
        owner: victim.owner,
        from: JackarooBoardLayout.marblePosition(
          victim,
          boardSize,
          perspectiveSeat: _mySeat,
        ),
        to: JackarooBoardLayout.kennelPoint(
          victim.owner,
          victim.slotIndex,
          boardSize,
          perspectiveSeat: _mySeat,
        ),
        startDelay: (i * 0.12).clamp(0.0, 0.35),
      ));
    }
    return out;
  }

  List<MarbleMotionAnim> _buildMotionAnimations(
    JackarooMove move,
    List<JackarooMarble> boardBefore,
    double boardSize,
  ) {
    final list = <MarbleMotionAnim>[];
    if (move.type == JackarooMoveType.burnCard ||
        move.type == JackarooMoveType.tenBurnNext) {
      return list;
    }

    if (move.type == JackarooMoveType.swapJack &&
        move.marbleId != null &&
        move.secondMarbleId != null) {
      final mA = boardBefore[move.marbleId!];
      final mB = boardBefore[move.secondMarbleId!];
      final posA = JackarooBoardLayout.marblePosition(mA, boardSize,
          perspectiveSeat: _mySeat);
      final posB = JackarooBoardLayout.marblePosition(mB, boardSize,
          perspectiveSeat: _mySeat);
      list.add(MarbleMotionAnim(
        marbleId: mA.id,
        owner: mA.owner,
        waypoints: [posA, posB],
        isSwapArc: true,
        swapCurveSign: 1.0,
      ));
      list.add(MarbleMotionAnim(
        marbleId: mB.id,
        owner: mB.owner,
        waypoints: [posB, posA],
        isSwapArc: true,
        swapCurveSign: -1.0,
      ));
      return list;
    }

    List<Offset> waypointsFor(
      JackarooMarble m,
      List<int> trackPath,
      int? targetHome,
    ) {
      final pts = <Offset>[
        JackarooBoardLayout.marblePosition(m, boardSize,
            perspectiveSeat: _mySeat),
      ];
      for (final cell in trackPath) {
        pts.add(JackarooBoardLayout.trackPoint(cell, boardSize,
            perspectiveSeat: _mySeat));
      }
      if (targetHome != null) {
        final startH = m.zone == MarbleZone.home ? m.homeIndex + 1 : 0;
        for (int h = startH; h <= targetHome; h++) {
          pts.add(JackarooBoardLayout.homePoint(m.owner, h, boardSize,
              perspectiveSeat: _mySeat));
        }
      }
      return pts;
    }

    if (move.marbleId != null) {
      final m1 = boardBefore[move.marbleId!];
      list.add(MarbleMotionAnim(
        marbleId: m1.id,
        owner: m1.owner,
        waypoints: waypointsFor(m1, move.pathTrackIndices, move.targetHomeIndex),
        isProtectedAtEnd: move.type == JackarooMoveType.deployFromBase,
        isKingKill: move.type == JackarooMoveType.kingKillMove,
      ));
    }

    if (move.type == JackarooMoveType.splitSeven && move.secondMarbleId != null) {
      final m2 = boardBefore[move.secondMarbleId!];
      list.add(MarbleMotionAnim(
        marbleId: m2.id,
        owner: m2.owner,
        waypoints: waypointsFor(
          m2,
          move.secondPathTrackIndices,
          move.secondTargetHomeIndex,
        ),
      ));
    }

    return list;
  }

  void _scheduleBotTurn() {
    _botTimer?.cancel();
    _botTimer = Timer(const Duration(milliseconds: 720), () {
      if (!mounted || _isMp || _engine.winningTeam != null || _isAnimating) {
        return;
      }
      final botSeat = _engine.currentPlayer;
      if (_seats[botSeat].isHuman) return;
      final choice = _ai.chooseMove(_engine, botSeat);
      if (choice != null) _executeSoloMove(choice);
    });
  }

  Offset _currentShakeOffset() {
    if (_reduceMotion || !_shakeController.isAnimating || _shakeTrauma <= 0) {
      return Offset.zero;
    }
    final decay = 1.0 - _shakeController.value;
    final mag = _shakeTrauma * _shakeTrauma * decay * 9.0;
    final t = _shakeController.value * 28.0;
    return Offset(math.sin(t * 1.7) * mag, math.cos(t * 2.3) * mag);
  }

  // ---------- UI Builders ----------

  @override
  Widget build(BuildContext context) {
    if (_isLoadingResources) {
      return _buildResourceLoadingScreen();
    }

    final myTeamHome = _homeCountForTeam(_myTeam);
    final oppTeamHome = _homeCountForTeam(1 - _myTeam);
    final controllingPartner = _isSeatHomeComplete(_mySeat);

    return Scaffold(
      backgroundColor: const Color(0xFF0E1118),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _buildTopBar(myTeamHome, oppTeamHome),
                if (widget.voiceRoomTitle != null) _buildVoiceRoomPill(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildSeatChip(_seats[_leftSeat], isCompact: true),
                      _buildSeatChip(_seats[_partnerSeat], isPartner: true),
                      _buildSeatChip(_seats[_rightSeat], isCompact: true),
                    ],
                  ),
                ),

                // Main Square Wooden Jackaroo Board
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final boardSize =
                              math.min(constraints.maxWidth, constraints.maxHeight);
                          _lastBoardSize = boardSize;

                          return AnimatedBuilder(
                            animation: _shakeController,
                            builder: (context, child) => Transform.translate(
                              offset: _currentShakeOffset(),
                              child: child,
                            ),
                            child: SizedBox(
                              width: boardSize,
                              height: boardSize,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  RepaintBoundary(
                                    child: GestureDetector(
                                      onTapUp: (d) => _onBoardTap(d, boardSize),
                                      child: CustomPaint(
                                        size: Size(boardSize, boardSize),
                                        painter: JackarooBoardPainter(
                                          repaint: _boardRepaintListenable,
                                          vfx: _vfx,
                                          marbles: _marbles,
                                          seats: _seats,
                                          currentPlayer: _currentPlayer,
                                          perspectiveSeat: _mySeat,
                                          selectableMarbleIds: _selectableMarbleIds,
                                          selectedMarbleId: _selectedMarbleId,
                                          previewTrackIndices: _previewTrackIndices,
                                          previewHomeTargets: _previewHomeTargets,
                                        ),
                                      ),
                                    ),
                                  ),
                                  IgnorePointer(
                                    child: _buildCenterArena(boardSize),
                                  ),
                                  if (_bannerText != null)
                                    Positioned(
                                      top: boardSize * 0.14,
                                      child: IgnorePointer(
                                        child: AnimatedSwitcher(
                                          duration: const Duration(milliseconds: 220),
                                          child: Container(
                                            key: ValueKey(_bannerText),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF111827)
                                                  .withValues(alpha: 0.92),
                                              borderRadius: BorderRadius.circular(20),
                                              border: Border.all(
                                                color: _bannerColor,
                                                width: 1.5,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: _bannerColor
                                                      .withValues(alpha: 0.38),
                                                  blurRadius: 12,
                                                ),
                                              ],
                                            ),
                                            child: Text(
                                              _bannerText!,
                                              style: TextStyle(
                                                color: _bannerColor,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

                _buildContextualActionBar(controllingPartner),
                if (_isMp) _buildQuickEmoteRow(),
                _buildHumanHandArea(),
              ],
            ),

            if (_winningTeam != null) _buildVictoryOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickEmoteRow() {
    final myEmote = _activeEmotes[_mySeat];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final e in _quickEmotes)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: InkWell(
                onTap: () => _sendEmote(e),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: myEmote == e
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.25)
                        : const Color(0xFF1A202C),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Text(
                    e,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopBar(int myTeamHome, int oppTeamHome) {
    final mySeatColor = _seats[_mySeat].color;
    final partnerColor = _seats[_partnerSeat].color;
    final opp1Color = _seats[_rightSeat].color;
    final opp2Color = _seats[_leftSeat].color;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: Colors.white, size: 19),
            tooltip: 'Back',
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _isMp ? 'JACKAROO LIVE' : 'JACKAROO',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 15.5,
                  letterSpacing: 1.0,
                ),
              ),
              Text(
                _isMp
                    ? (_mpTable!.stake > 0
                        ? '🪙 ${_mpTable!.stake} Coins • ${_mpTable!.tableId}'
                        : 'Free 2v2 • ${_mpTable!.tableId}')
                    : '2v2 Solo vs Bots',
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontWeight: FontWeight.w600,
                  fontSize: 10,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF1A202C),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dot(mySeatColor),
                _dot(partnerColor),
                const SizedBox(width: 4),
                Text(
                  '$myTeamHome/8',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Text('vs',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 10)),
                ),
                Text(
                  '$oppTeamHome/8',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 4),
                _dot(opp1Color),
                _dot(opp2Color),
              ],
            ),
          ),
          IconButton(
            onPressed: _showRulesSheet,
            icon: const Icon(Icons.help_outline_rounded,
                color: Color(0xFFCBD5E1), size: 20),
            tooltip: 'Card Rules',
          ),
          IconButton(
            onPressed: _showSettingsSheet,
            icon: const Icon(Icons.tune_rounded,
                color: Color(0xFFCBD5E1), size: 20),
            tooltip: 'Settings',
          ),
        ],
      ),
    );
  }

  Widget _dot(Color c) => Container(
        width: 7,
        height: 7,
        margin: const EdgeInsets.symmetric(horizontal: 1.2),
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      );

  Widget _buildVoiceRoomPill() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFF10B981).withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.graphic_eq_rounded,
                color: Color(0xFF34D399), size: 13),
            const SizedBox(width: 5),
            Text(
              'Voice Live • ${widget.voiceRoomTitle}',
              style: const TextStyle(
                color: Color(0xFF6EE7B7),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeatChip(
    JackarooSeatProfile seat, {
    bool isPartner = false,
    bool isCompact = false,
  }) {
    final isTurn = _currentPlayer == seat.seatIndex;
    final cardCount = _handCountFor(seat.seatIndex);
    final homeCount = _marbles
        .where((m) => m.owner == seat.seatIndex && m.zone == MarbleZone.home)
        .length;
    final emote = _activeEmotes[seat.seatIndex];
    final showTimer = _isMp && isTurn && _remainingTurnSeconds > 0;
    final timerColor = _remainingTurnSeconds <= 5
        ? const Color(0xFFEF4444)
        : (_remainingTurnSeconds <= 10
            ? const Color(0xFFF59E0B)
            : const Color(0xFF38BDF8));

    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 7 : 10,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: isTurn
                ? seat.color.withValues(alpha: 0.22)
                : const Color(0xFF181C26),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isTurn ? seat.color : Colors.white.withValues(alpha: 0.08),
              width: isTurn ? 1.8 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildMiniAvatar(seat, radius: isCompact ? 12 : 14),
              const SizedBox(width: 6),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints:
                            BoxConstraints(maxWidth: isCompact ? 62 : 76),
                        child: Text(
                          seat.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      if (isPartner) ...[
                        const SizedBox(width: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'ALLY',
                            style: TextStyle(
                              color: Color(0xFFFDE68A),
                              fontSize: 8,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '🃏$cardCount  🏠$homeCount/4',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (showTimer) ...[
                        const SizedBox(width: 5),
                        Text(
                          '${_remainingTurnSeconds}s',
                          style: TextStyle(
                            color: timerColor,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        if (emote != null)
          Positioned(
            right: -6,
            top: -14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF111827),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFACC15), width: 1.2),
              ),
              child: Text(
                emote,
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMiniAvatar(JackarooSeatProfile seat, {double radius = 14}) {
    final hasUrl = seat.avatarUrl.trim().isNotEmpty;
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: seat.color.withValues(alpha: 0.35),
        border: Border.all(color: seat.color, width: 1.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasUrl
          ? CachedNetworkImage(
              imageUrl: seat.avatarUrl,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => Center(
                child: Text(
                  seat.name.isNotEmpty ? seat.name[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 11,
                  ),
                ),
              ),
            )
          : Center(
              child: Text(
                seat.name.isNotEmpty ? seat.name[0].toUpperCase() : '?',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                ),
              ),
            ),
    );
  }

  Widget _buildCenterArena(double boardSize) {
    final cardW = boardSize * 0.125;
    final cardH = boardSize * 0.185;
    final last = _lastPlayedCard;
    final lastBy = _lastPlayedBy;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: cardW * 0.86,
              height: cardH * 0.86,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFE5BA73), width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.48),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: (_localCardBackPath != null &&
                      File(_localCardBackPath!).existsSync())
                  ? Image.file(File(_localCardBackPath!), fit: BoxFit.cover)
                  : CachedNetworkImage(
                      imageUrl: JackarooAssets.cardBackUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF1E3A8A), Color(0xFF312E81)],
                          ),
                        ),
                      ),
                      errorWidget: (_, __, ___) => Container(
                        color: const Color(0xFF1E3A8A),
                        child: const Icon(Icons.style_rounded,
                            color: Color(0xFFFDE68A), size: 16),
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              transitionBuilder: (child, anim) => ScaleTransition(
                scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: last != null
                  ? Container(
                      key: ValueKey('${last.id}_$_turnNumber'),
                      width: cardW,
                      height: cardH,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: lastBy != null
                              ? _seats[lastBy].color
                              : const Color(0xFFE2E8F0),
                          width: 2.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.48),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            last.rankLabel,
                            style: TextStyle(
                              color: last.isRed
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF111827),
                              fontWeight: FontWeight.w900,
                              fontSize: boardSize * 0.052,
                              height: 1.0,
                            ),
                          ),
                          Text(
                            last.suitSymbol,
                            style: TextStyle(
                              color: last.isRed
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFF111827),
                              fontSize: boardSize * 0.046,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Container(
                      key: const ValueKey('empty_discard'),
                      width: cardW,
                      height: cardH,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: const Color(0xFFE5BA73).withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                      ),
                      child: const Center(
                        child: Icon(Icons.layers_rounded,
                            color: Color(0xFFFDE68A), size: 18),
                      ),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Deck $_drawPileCount',
            style: const TextStyle(
              color: Color(0xFFE2E8F0),
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildContextualActionBar(bool controllingPartner) {
    if (!_isHumanTurn) {
      final activeName = _seats[_currentPlayer].name;
      return Container(
        height: 40,
        alignment: Alignment.center,
        child: Text(
          _isAnimating
              ? 'Rolling...'
              : (_pendingServerMove
                  ? 'Sending move...'
                  : '$activeName is thinking...'),
          style: TextStyle(
            color: _seats[_currentPlayer].accentColor,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
      );
    }

    final timerBadge =
        _isMp && _remainingTurnSeconds > 0 ? ' (${_remainingTurnSeconds}s)' : '';

    if (_selectedCard == null) {
      final msg = _humanMustBurnOnly
          ? (_mustBurnCurrentTurn
              ? 'Opponent played 10! Tap a card to BURN$timerBadge 🔥'
              : 'No playable move — tap a card to BURN$timerBadge')
          : (controllingPartner
              ? 'Your marbles are Home! Play for Partner$timerBadge 🤝'
              : 'Your Turn$timerBadge • Tap a glowing card to play');
      return Container(
        height: 40,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          msg,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _humanMustBurnOnly
                ? const Color(0xFFF97316)
                : const Color(0xFFFDE68A),
            fontWeight: FontWeight.w800,
            fontSize: 12.5,
          ),
        ),
      );
    }

    if (_humanMustBurnOnly) {
      final burnMove = _movesForSelectedCard.firstOrNull;
      return SizedBox(
        height: 44,
        child: Center(
          child: ElevatedButton.icon(
            onPressed: burnMove != null ? () => _submitMove(burnMove) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.local_fire_department_rounded, size: 16),
            label: Text(
              'Burn ${_selectedCard!.rankLabel}${_selectedCard!.suitSymbol}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
        ),
      );
    }

    final card = _selectedCard!;
    final movesForCard = _movesForSelectedCard;

    if (card.rank == JackarooRank.ace) {
      final hasOut =
          movesForCard.any((m) => m.type == JackarooMoveType.deployFromBase);
      final has1 = movesForCard.any((m) => m.steps == 1);
      final has11 = movesForCard.any((m) => m.steps == 11);
      final outMove = movesForCard
          .where((m) => m.type == JackarooMoveType.deployFromBase)
          .firstOrNull;

      return SizedBox(
        height: 44,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasOut)
              _modePill(
                label: 'Bring Out',
                active: _selectedOptionSteps == 0,
                onTap: () {
                  if (outMove != null) _submitMove(outMove);
                },
              ),
            if (has1)
              _modePill(
                label: 'Move +1',
                active: _selectedOptionSteps == 1,
                onTap: () => setState(() {
                  _selectedOptionSteps = 1;
                  _selectedMarbleId = null;
                }),
              ),
            if (has11)
              _modePill(
                label: 'Move +11',
                active: _selectedOptionSteps == 11,
                onTap: () => setState(() {
                  _selectedOptionSteps = 11;
                  _selectedMarbleId = null;
                }),
              ),
          ],
        ),
      );
    }

    if (card.rank == JackarooRank.king) {
      final hasOut =
          movesForCard.any((m) => m.type == JackarooMoveType.deployFromBase);
      final has13 =
          movesForCard.any((m) => m.type == JackarooMoveType.kingKillMove);
      final outMove = movesForCard
          .where((m) => m.type == JackarooMoveType.deployFromBase)
          .firstOrNull;

      return SizedBox(
        height: 44,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasOut)
              _modePill(
                label: 'Bring Out',
                active: _selectedOptionSteps == 0,
                onTap: () {
                  if (outMove != null) _submitMove(outMove);
                },
              ),
            if (has13)
              _modePill(
                label: '13 Kill-Through ⚔️',
                active: _selectedOptionSteps == 13,
                accent: const Color(0xFFFF6B2C),
                onTap: () => setState(() {
                  _selectedOptionSteps = 13;
                  _selectedMarbleId = null;
                }),
              ),
          ],
        ),
      );
    }

    if (card.rank == JackarooRank.ten) {
      final has10 =
          movesForCard.any((m) => m.type == JackarooMoveType.moveForward);
      final burnNextMove = movesForCard
          .where((m) => m.type == JackarooMoveType.tenBurnNext)
          .firstOrNull;

      return SizedBox(
        height: 44,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (has10)
              _modePill(
                label: 'Move +10',
                active: !_tenBurnMode,
                onTap: () => setState(() {
                  _tenBurnMode = false;
                  _selectedMarbleId = null;
                }),
              ),
            if (burnNextMove != null)
              _modePill(
                label: 'Force Next Burn 🔥',
                active: _tenBurnMode,
                accent: const Color(0xFFF97316),
                onTap: () => _submitMove(burnNextMove),
              ),
          ],
        ),
      );
    }

    if (card.rank == JackarooRank.seven) {
      final hasFull7 =
          movesForCard.any((m) => m.type == JackarooMoveType.moveForward);
      final availableSplits = movesForCard
          .where((m) => m.type == JackarooMoveType.splitSeven)
          .map((m) => m.steps)
          .toSet()
          .toList()
        ..sort();

      return SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            if (hasFull7)
              _modePill(
                label: 'Full 7',
                active: _selectedOptionSteps == 7,
                onTap: () => setState(() {
                  _selectedOptionSteps = 7;
                  _selectedMarbleId = null;
                }),
              ),
            for (final s1 in availableSplits)
              _modePill(
                label: '$s1 + ${7 - s1}',
                active: _selectedOptionSteps == s1,
                onTap: () => setState(() {
                  _selectedOptionSteps = s1;
                  _selectedMarbleId = null;
                }),
              ),
          ],
        ),
      );
    }

    String hint = '${card.shortRuleHint} • Tap a glowing marble';
    if (card.rank == JackarooRank.jack && _selectedMarbleId != null) {
      hint = 'Now tap another marble to SWAP 🔄';
    }
    return Container(
      height: 40,
      alignment: Alignment.center,
      child: Text(
        hint,
        style: const TextStyle(
          color: Color(0xFF7DD3FC),
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
      ),
    );
  }

  Widget _modePill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    Color accent = const Color(0xFF38BDF8),
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.25)
                : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? accent : Colors.white.withValues(alpha: 0.14),
              width: active ? 1.8 : 1.0,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFFCBD5E1),
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHumanHandArea() {
    final hand = _myHand;
    final playableCardIds = {for (final m in _allHumanLegalMoves) m.card.id};

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141822),
        border: Border(
          top: BorderSide(
            color: _isHumanTurn
                ? _seats[_mySeat].color.withValues(alpha: 0.72)
                : Colors.white.withValues(alpha: 0.08),
            width: _isHumanTurn ? 1.8 : 1.0,
          ),
        ),
      ),
      child: SizedBox(
        height: 98,
        child: hand.isEmpty
            ? const Center(
                child: Text(
                  'Waiting for next deal...',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final card in hand)
                    _buildPlayingCard(
                      card: card,
                      isPlayable:
                          _isHumanTurn && playableCardIds.contains(card.id),
                      isSelected: _selectedCard?.id == card.id,
                      isBurnOnly: _humanMustBurnOnly,
                    ),
                ],
              ),
      ),
    );
  }

  Widget _buildPlayingCard({
    required JackarooCard card,
    required bool isPlayable,
    required bool isSelected,
    required bool isBurnOnly,
  }) {
    final textColor =
        card.isRed ? const Color(0xFFDC2626) : const Color(0xFF111827);
    final borderColor = isSelected
        ? (isBurnOnly ? const Color(0xFFEF4444) : const Color(0xFFFACC15))
        : (isPlayable ? const Color(0xFF38BDF8) : const Color(0xFF475569));

    return GestureDetector(
      onTap: isPlayable ? () => _onSelectCard(card) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOutBack,
        width: 62,
        height: 86,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        transform: Matrix4.translationValues(0, isSelected ? -11 : 0, 0),
        decoration: BoxDecoration(
          color: isPlayable ? Colors.white : const Color(0xFFCBD5E1),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: borderColor,
            width: isSelected ? 2.6 : (isPlayable ? 1.8 : 1.0),
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? borderColor.withValues(alpha: 0.5)
                  : Colors.black.withValues(alpha: 0.35),
              blurRadius: isSelected ? 14 : 5,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Opacity(
          opacity: isPlayable ? 1.0 : 0.48,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    '${card.rankLabel}${card.suitSymbol}',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                      height: 1.0,
                    ),
                  ),
                ),
                Text(
                  card.rankLabel,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                    height: 1.0,
                  ),
                ),
                Text(
                  _miniTagFor(card.rank),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.78),
                    fontWeight: FontWeight.w800,
                    fontSize: 8.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _miniTagFor(JackarooRank rank) {
    switch (rank) {
      case JackarooRank.ace:
        return 'OUT/1/11';
      case JackarooRank.four:
        return 'BACK 4';
      case JackarooRank.five:
        return 'ANY +5';
      case JackarooRank.seven:
        return 'SPLIT 7';
      case JackarooRank.ten:
        return '10/BURN';
      case JackarooRank.jack:
        return 'SWAP';
      case JackarooRank.queen:
        return '+12';
      case JackarooRank.king:
        return 'OUT/13⚔';
      default:
        return '+${rank.index + 1}';
    }
  }

  Widget _buildVictoryOverlay() {
    final youWon = _winningTeam == _myTeam;
    return Container(
      color: Colors.black.withValues(alpha: 0.74),
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 28),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1F2C),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: youWon ? const Color(0xFFFACC15) : const Color(0xFFEF4444),
            width: 2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              youWon
                  ? Icons.emoji_events_rounded
                  : Icons.sentiment_dissatisfied_rounded,
              color: youWon ? const Color(0xFFFACC15) : const Color(0xFFF87171),
              size: 56,
            ),
            const SizedBox(height: 10),
            Text(
              youWon ? 'TEAM VICTORY!' : 'RIVALS WIN!',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
              ),
            ),
            if (youWon && _coinsWonThisMatch > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFACC15)),
                ),
                child: Text(
                  '+$_coinsWonThisMatch Coins Won! 🪙',
                  style: const TextStyle(
                    color: Color(0xFFFDE68A),
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              youWon
                  ? 'You & ${_seats[_partnerSeat].name} brought all 8 marbles Home!\nTotal Jackaroo Wins: $_totalWins'
                  : '${_seats[_rightSeat].name} & ${_seats[_leftSeat].name} finished first. Try a rematch!',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.25)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('Exit'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _requestRematch,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: const Color(0xFF111827),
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
    );
  }

  void _showRulesSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF161B26),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: const [
              Text(
                'Jackaroo 2v2 Card Rules',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              SizedBox(height: 10),
              _RuleRow('A', 'Bring a marble out to Base, OR move +1 / +11'),
              _RuleRow('K', 'Bring a marble out, OR move +13 killing all unprotected marbles in path'),
              _RuleRow('Q', 'Move forward 12 steps'),
              _RuleRow('J', 'Swap your unprotected track marble with any other player\'s marble'),
              _RuleRow('10', 'Move +10, OR discard to force the next player to burn a card'),
              _RuleRow('7', 'Move +7, OR split 7 steps across two of your marbles'),
              _RuleRow('5', 'Move ANY unprotected track marble +5 steps (even opponents!)'),
              _RuleRow('4', 'Move backward 4 steps (great shortcut behind your Home gate!)'),
              _RuleRow('2,3,6,8,9', 'Move forward that exact number of steps'),
              SizedBox(height: 8),
              Text(
                '• Opposite seats are Partners (Red + Gold vs Blue + Green).\n'
                '• Once all 4 of your marbles are in Safe Home, you play for your Partner!\n'
                '• First team to get all 8 marbles into Home wins.',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF161B26),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Jackaroo Settings',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Wood-Marble SFX',
                    style: TextStyle(color: Colors.white, fontSize: 14)),
                value: !_sfxMuted,
                activeThumbColor: const Color(0xFF38BDF8),
                onChanged: (v) {
                  setState(() {
                    _sfxMuted = !v;
                    _sfx.muted = _sfxMuted;
                  });
                  unawaited(_sfx.syncBgm());
                  setSheetState(() {});
                },
              ),
              if (widget.voiceRoomTitle == null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Table Lounge Music',
                      style: TextStyle(color: Colors.white, fontSize: 14)),
                  value: _bgmEnabled && !_sfxMuted,
                  activeThumbColor: const Color(0xFFF59E0B),
                  onChanged: _sfxMuted
                      ? null
                      : (v) {
                          setState(() {
                            _bgmEnabled = v;
                            _sfx.bgmEnabled = v;
                          });
                          unawaited(_sfx.syncBgm());
                          setSheetState(() {});
                        },
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reduce Motion & Shake',
                    style: TextStyle(color: Colors.white, fontSize: 14)),
                value: _reduceMotion,
                activeThumbColor: const Color(0xFF38BDF8),
                onChanged: (v) {
                  setState(() => _reduceMotion = v);
                  setSheetState(() {});
                },
              ),
              if (!_isMp) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('AI Difficulty',
                        style: TextStyle(color: Colors.white, fontSize: 14)),
                    SegmentedButton<JackarooAiDifficulty>(
                      segments: const [
                        ButtonSegment(
                            value: JackarooAiDifficulty.casual,
                            label: Text('Casual')),
                        ButtonSegment(
                            value: JackarooAiDifficulty.smart,
                            label: Text('Smart')),
                      ],
                      selected: {_difficulty},
                      onSelectionChanged: (sel) {
                        setState(() {
                          _difficulty = sel.first;
                          _ai = JackarooAi(difficulty: _difficulty);
                        });
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _startNewSoloGame();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: const Color(0xFF111827),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Restart Match',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResourceLoadingScreen() {
    final p = _loadProgress;
    final hasError = p.error != null;
    final showBytes = p.totalBytes > 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0E1118),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.2),
              radius: 1.0,
              colors: [Color(0xFF23192D), Color(0xFF0E1118)],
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
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.7),
                    width: 2.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                      blurRadius: 28,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: CachedNetworkImage(
                  imageUrl: JackarooAssets.iconUrl,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(
                    color: const Color(0xFF241B35),
                    child: const Icon(Icons.casino_rounded,
                        color: Color(0xFFF59E0B), size: 48),
                  ),
                  errorWidget: (_, __, ___) => Container(
                    color: const Color(0xFF241B35),
                    child: const Icon(Icons.casino_rounded,
                        color: Color(0xFFF59E0B), size: 48),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'KATS JACKAROO',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.6,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '2v2 Classic Wooden Board & Cards',
                style: TextStyle(
                  color: Color(0xFF94A3B8),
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
                    color: const Color(0xFF1E293B),
                    child: showBytes
                        ? FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: p.fraction.clamp(0.03, 1.0),
                            child: Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0xFFF59E0B),
                                    Color(0xFFFDE047),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : const LinearProgressIndicator(
                            backgroundColor: Color(0xFF1E293B),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFFF59E0B),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  showBytes
                      ? 'Downloading Resources • ${p.downloadedMb} MB / ${p.totalMb} MB'
                      : 'Connecting to KatsKlub CDN...',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ] else ...[
                const Text(
                  'Failed to download game resources',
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
                          _loadWoodBoardTexture();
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
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: const Color(0xFF111827),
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

class _RuleRow extends StatelessWidget {
  const _RuleRow(this.card, this.desc);

  final String card;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 58,
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF263043),
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: Text(
              card,
              style: const TextStyle(
                color: Color(0xFFFDE68A),
                fontWeight: FontWeight.w900,
                fontSize: 11.5,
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
