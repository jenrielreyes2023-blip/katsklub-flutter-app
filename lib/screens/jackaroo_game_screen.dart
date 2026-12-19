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
import '../games/jackaroo/jackaroo_lobby_background.dart';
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
  final ValueNotifier<int> _remainingTurnSecondsNotifier = ValueNotifier<int>(0);
  final List<Map<String, dynamic>> _remoteMoveQueue = [];
  bool _drainingRemoteQueue = false;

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
  File? _localCardBackFile;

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
  late final AnimationController _cardFlightController;
  late final Listenable _boardRepaintListenable;

  // Flying card animation state (seat -> center pile)
  int? _hiddenHandCardId;
  ({
    JackarooCard card,
    int playedBy,
    double targetAngle,
    Offset targetJitter,
    int seq,
  })? _flyingCard;

  ImageStream? _woodImageStream;
  ImageStreamListener? _woodImageListener;
  bool _ownsWoodImage = false;

  // Memoized legal moves for the current Solo turn (prevents recomputing 10× per build!)
  int _cachedMovesTurn = -1;
  int _cachedMovesHandLen = -1;
  bool _cachedMovesMustBurn = false;
  List<JackarooMove> _cachedSoloLegalMoves = const [];

  double _shakeTrauma = 0.0;
  String? _bannerText;
  Color _bannerColor = const Color(0xFFFACC15);
  Timer? _bannerTimer;
  Timer? _botTimer;
  Timer? _swapCalloutTimer;
  bool _showSwapCallout = false;
  double _lastBoardSize = 340.0;
  int _lastTurnNotified = -1;
  final List<({JackarooCard card, int? playedBy, double angle, Offset jitter, int seq})>
      _centerPileHistory = [];
  int _pileSeq = 0;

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
    )..addListener(() {
        _vfx.pulsePhase = _pulseController.value;
      });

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

    _cardFlightController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 255),
    );

    _boardRepaintListenable = Listenable.merge([
      _pulseController,
      _motionController,
      _knockbackController,
      _vfxController,
    ]);

    _loadStats();
    _initMarbleSprites();
    _initResources();
  }

  Future<void> _initMarbleSprites() async {
    try {
      final sprites = await JackarooVfxState.buildMarbleSprites(_seats);
      if (!mounted) {
        for (final img in sprites.values) {
          img.dispose();
        }
        return;
      }
      _vfx.disposeSprites();
      _vfx.marbleSprites.addAll(sprites);
      setState(() {});
    } catch (_) {}
  }

  /// Runs `_pulseController` ONLY when glowing selectable marbles or preview targets
  /// are on screen — drops idle GPU/CPU usage to 0% so the phone never thermally throttles!
  void _syncPulseAnimation(bool shouldPulse) {
    if (_reduceMotion) {
      if (_pulseController.isAnimating) _pulseController.stop();
      return;
    }
    if (shouldPulse) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat();
      }
    } else {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
    }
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
      if (nextSec != _remainingTurnSecondsNotifier.value) {
        // ValueNotifier updates ONLY the tiny countdown badge — zero full-screen rebuilds!
        _remainingTurnSecondsNotifier.value = nextSec;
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

  void _onRemoteMoveApplied(dynamic raw) {
    if (!mounted || raw is! Map) return;
    _remoteMoveQueue.add(Map<String, dynamic>.from(raw));
    if (!_drainingRemoteQueue) {
      unawaited(_drainRemoteMoveQueue());
    }
  }

  /// Strictly serializes incoming Socket.IO move animations in FIFO order so
  /// two animations NEVER collide, cancel each other, or leak `stepSfxListener`s!
  Future<void> _drainRemoteMoveQueue() async {
    if (_drainingRemoteQueue) return;
    _drainingRemoteQueue = true;
    try {
      while (mounted && _remoteMoveQueue.isNotEmpty) {
        final data = _remoteMoveQueue.removeAt(0);
        final speedScale = _remoteMoveQueue.isNotEmpty ? 0.65 : 1.0;

        if (data['table'] is Map) {
          final t = JackarooTableSummary.fromJson(
            Map<String, dynamic>.from(data['table'] as Map),
          );
          if (_mpTable != null && t.tableId != _mpTable!.tableId) continue;
          _mpTable = t;
          _seats = buildSeatProfilesFromRemote(t, widget.user.id);
        }
        if (data['state'] is! Map || data['move'] is! Map) continue;

        final nextState = JackarooRemoteState.fromJson(
          Map<String, dynamic>.from(data['state'] as Map),
        );
        final move =
            parseRemoteMove(Map<String, dynamic>.from(data['move'] as Map));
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
        final myPayout =
            (payouts[widget.user.id.toString()] as num?)?.toInt() ?? 0;

        await _animateAndApplyRemoteMove(
          move: move,
          prevMarbles: prevMarbles.length == 16 ? prevMarbles : _marbles,
          nextState: nextState,
          eventNames: eventNames,
          myPayout: myPayout,
          speedScale: speedScale,
        );
      }
    } finally {
      _drainingRemoteQueue = false;
    }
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
      unawaited(_sfx.preloadHotSounds());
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
      unawaited(_sfx.preloadHotSounds());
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
    final cardBackPath = rm.localPathFor('card_back');
    _localCardBackFile =
        (cardBackPath != null && File(cardBackPath).existsSync())
            ? File(cardBackPath)
            : null;
    final boardPath = rm.localPathFor('wood_board');
    if (boardPath != null && File(boardPath).existsSync()) {
      try {
        final bytes = await File(boardPath).readAsBytes();
        final codec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: 1024,
          targetHeight: 1024,
        );
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (mounted) {
          if (_ownsWoodImage) {
            _vfx.woodBoardImage?.dispose();
          }
          _vfx.woodBoardImage = frame.image;
          _ownsWoodImage = true;
        } else {
          frame.image.dispose();
        }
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
    _remainingTurnSecondsNotifier.dispose();
    _remoteMoveQueue.clear();
    for (final t in _emoteTimers.values) {
      t.cancel();
    }
    if (_woodImageStream != null && _woodImageListener != null) {
      _woodImageStream!.removeListener(_woodImageListener!);
    }
    _botTimer?.cancel();
    _bannerTimer?.cancel();
    _swapCalloutTimer?.cancel();
    _vfx.disposeSprites();
    if (_ownsWoodImage) {
      _vfx.woodBoardImage?.dispose();
      _vfx.woodBoardImage = null;
      _ownsWoodImage = false;
    }
    _pulseController.dispose();
    _motionController.dispose();
    _knockbackController.dispose();
    _vfxController.dispose();
    _shakeController.dispose();
    _cardFlightController.dispose();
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
      _cachedMovesTurn = -1;
      _centerPileHistory.clear();
      _showSwapCallout = false;
      _lastTurnNotified = -1;
      _selectedCard = null;
      _selectedMarbleId = null;
      _selectedOptionSteps = null;
      _tenBurnMode = false;
      _isAnimating = false;
      _bannerText = 'New 2v2 Match! Your Turn';
      _bannerColor = const Color(0xFF38BDF8);
    });
    _sfx.playCardDealBurst();
    _maybePlayTurnBell();
    _scheduleBannerClear();
  }

  Future<void> _animateCardToCenter(
    JackarooCard card,
    int playedBy, {
    double speedScale = 1.0,
  }) async {
    _pileSeq += 1;
    final seq = _pileSeq;
    final h = (seq * 37 + card.id * 17) % 100;
    final angle = ((h / 100.0) - 0.5) * 0.42;
    final jx = ((((seq * 53 + card.id * 11) % 100) / 100.0) - 0.5) * 9.0;
    final jy = ((((seq * 29 + card.id * 23) % 100) / 100.0) - 0.5) * 7.0;
    final jitter = Offset(jx, jy);

    _sfx.playCardPlay();

    if (_reduceMotion) {
      if (!mounted) return;
      setState(() {
        _centerPileHistory.add((
          card: card,
          playedBy: playedBy,
          angle: angle,
          jitter: jitter,
          seq: seq,
        ));
        if (_centerPileHistory.length > 4) _centerPileHistory.removeAt(0);
      });
      return;
    }

    _cardFlightController.duration =
        Duration(milliseconds: (255 * speedScale).round().clamp(120, 260));
    setState(() {
      _flyingCard = (
        card: card,
        playedBy: playedBy,
        targetAngle: angle,
        targetJitter: jitter,
        seq: seq,
      );
    });

    try {
      await _cardFlightController.forward(from: 0.0);
    } on TickerCanceled {
      // Safe interruption if widget disposed mid-flight
    }
    if (!mounted) return;

    setState(() {
      _flyingCard = null;
      _centerPileHistory.add((
        card: card,
        playedBy: playedBy,
        angle: angle,
        jitter: jitter,
        seq: seq,
      ));
      if (_centerPileHistory.length > 4) _centerPileHistory.removeAt(0);
    });
  }

  void _maybePlayTurnBell() {
    if (!mounted || _winningTeam != null) return;
    final active = _currentPlayer;
    if (active == _mySeat && _lastTurnNotified != _turnNumber) {
      _lastTurnNotified = _turnNumber;
      _sfx.playTurnBell();
    }
  }

  void _triggerSwapCallout() {
    _swapCalloutTimer?.cancel();
    if (!mounted) return;
    setState(() => _showSwapCallout = true);
    _swapCalloutTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _showSwapCallout = false);
    });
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
    if (_isMp) {
      return _remoteState?.legalMoves ?? const [];
    }
    final turn = _engine.turnNumber;
    final handLen = _engine.hands[0].length;
    final mustBurn = _engine.mustBurnCurrentTurn;
    if (_cachedMovesTurn != turn ||
        _cachedMovesHandLen != handLen ||
        _cachedMovesMustBurn != mustBurn) {
      _cachedSoloLegalMoves = _engine.getLegalMoves(0);
      _cachedMovesTurn = turn;
      _cachedMovesHandLen = handLen;
      _cachedMovesMustBurn = mustBurn;
    }
    return _cachedSoloLegalMoves;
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
    double speedScale = 1.0,
  }) async {
    final boardSize = _lastBoardSize;
    final motions = _buildMotionAnimations(move, prevMarbles, boardSize);
    final knockbacks = _buildKnockbacks(move, prevMarbles, boardSize);

    setState(() {
      _isAnimating = true;
      _pendingServerMove = false;
      _hiddenHandCardId = move.playerIndex == _mySeat ? move.card.id : null;
      _selectedCard = null;
      _selectedMarbleId = null;
      _selectedOptionSteps = null;
      _tenBurnMode = false;
    });

    if (move.type == JackarooMoveType.swapJack) {
      _triggerSwapCallout();
    }

    // 1. Silky flying card from player's hand/corner into center discard stack
    await _animateCardToCenter(move.card, move.playerIndex,
        speedScale: speedScale);
    if (!mounted) return;

    // 2. Crisp rhythmic marble hop animation along waypoints
    await _runMarbleMotionAnimation(move, motions, speedScale: speedScale);
    if (!mounted) return;

    // Commit final marble state in the exact same frame as clearing motions (zero blink!)
    setState(() {
      _vfx.motions = const [];
      _vfx.motionProgress = 0.0;
      _hiddenHandCardId = null;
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

    if (mounted) {
      setState(() => _isAnimating = false);
      if (_remoteMoveQueue.isEmpty) {
        _maybePlayTurnBell();
      }
    }
  }

  Future<void> _executeSoloMove(JackarooMove move) async {
    if (_isAnimating || _engine.winningTeam != null) return;

    final boardSize = _lastBoardSize;
    final prevMarbles = List<JackarooMarble>.from(_engine.marbles);
    final motions = _buildMotionAnimations(move, prevMarbles, boardSize);
    final knockbacks = _buildKnockbacks(move, prevMarbles, boardSize);

    setState(() {
      _isAnimating = true;
      _hiddenHandCardId = move.playerIndex == _mySeat ? move.card.id : null;
      _selectedCard = null;
      _selectedMarbleId = null;
      _selectedOptionSteps = null;
      _tenBurnMode = false;
    });

    if (move.type == JackarooMoveType.swapJack) {
      _triggerSwapCallout();
    }

    // 1. Silky flying card from player's hand/corner into center discard stack
    await _animateCardToCenter(move.card, move.playerIndex);
    if (!mounted) return;

    // 2. Crisp rhythmic marble hop animation along waypoints
    await _runMarbleMotionAnimation(move, motions);
    if (!mounted) return;

    // Commit engine move in the exact same frame as clearing motions (zero 1-frame snap!)
    late JackarooMoveResult result;
    setState(() {
      result = _engine.applyMove(move);
      _vfx.motions = const [];
      _vfx.motionProgress = 0.0;
      _hiddenHandCardId = null;
    });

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

    if (_engine.winningTeam == null) {
      if (_seats[_engine.currentPlayer].isHuman) {
        _maybePlayTurnBell();
      } else {
        _scheduleBotTurn();
      }
    }
  }

  Future<void> _runMarbleMotionAnimation(
    JackarooMove move,
    List<MarbleMotionAnim> motions, {
    double speedScale = 1.0,
  }) async {
    if (motions.isEmpty || _reduceMotion) return;
    final maxSteps = motions
        .map((m) => math.max(1, m.waypoints.length - 1))
        .reduce(math.max);
    final isDeploy = move.type == JackarooMoveType.deployFromBase;
    final isSwap = move.type == JackarooMoveType.swapJack;
    final isShortHop = maxSteps <= 4 && !isSwap;
    // Crisp rhythmic step timing so every single wooden hole knock (tok-tok-tok-TAK!) lands cleanly
    final baseMs = isSwap
        ? 500
        : (isDeploy
            ? 310
            : (isShortHop
                ? (170 + maxSteps * 96).clamp(250, 560)
                : (190 + maxSteps * 74).clamp(520, 1140)));
    final durationMs = (baseMs * speedScale).round().clamp(160, 1140);
    _motionController.duration = Duration(milliseconds: durationMs);
    _vfx.motions = motions;
    _vfx.motionProgress = 0.0;

    if (isDeploy) {
      _sfx.playDeploy();
    } else if (isSwap) {
      _sfx.playSwap();
    }

    int lastStepSound = 0;
    bool playedFinalLand = false;
    void stepSfxListener() {
      final t = _motionController.value;
      final moveFrac = (t / 0.90).clamp(0.0, 1.0);
      final curStep = (moveFrac * maxSteps).floor();
      if (!isSwap && !isDeploy) {
        if (curStep > lastStepSound && curStep < maxSteps) {
          lastStepSound = curStep;
          _sfx.playMarbleStep(volume: isShortHop ? 0.72 : 0.64);
        }
        if (!playedFinalLand && t >= 0.90) {
          playedFinalLand = true;
          if (move.capturedMarbleIds.isEmpty) {
            _sfx.playMarbleLand(volume: 0.90);
          }
        }
      }
    }

    _motionController.addListener(stepSfxListener);
    try {
      await _motionController.forward(from: 0.0);
    } on TickerCanceled {
      // Safe interruption
    } finally {
      // GUARANTEED cleanup so listeners can NEVER accumulate mid-game!
      _motionController.removeListener(stepSfxListener);
    }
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
        try {
          await _knockbackController.forward(from: 0.0);
        } on TickerCanceled {
          // Safe interruption
        }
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
      if (_reduceMotion) _sfx.playDeploy();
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
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted && _winningTeam == null) {
          _sfx.playCardDealBurst();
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
    final selectableIds = _selectableMarbleIds;
    final previewTracks = _previewTrackIndices;
    final previewHomes = _previewHomeTargets;
    _syncPulseAnimation(
      selectableIds.isNotEmpty ||
          previewTracks.isNotEmpty ||
          previewHomes.isNotEmpty,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF072318),
      body: JackarooEmeraldBackdrop(
        child: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  _buildTopBar(myTeamHome, oppTeamHome),
                  if (widget.voiceRoomTitle != null) _buildVoiceRoomPill(),

                  // Main Scalloped Board Stage wrapped by the 4 Corner Avatars
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Reserve generous top/bottom lip so corner avatars sit right outside
                        // the scalloped board corners without covering any track or kennel hole
                        final maxW = constraints.maxWidth;
                        final maxH = constraints.maxHeight;
                        final boardSize = math
                            .min(maxW - 4.0, maxH - 72.0)
                            .clamp(240.0, 520.0);
                        _lastBoardSize = boardSize;
                        final stageH = (boardSize + 68.0).clamp(boardSize, maxH);

                        return Center(
                          child: SizedBox(
                            width: maxW,
                            height: stageH,
                            child: Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                // Centered Scalloped Wooden Jackaroo Board
                                AnimatedBuilder(
                                  animation: _shakeController,
                                  builder: (context, child) =>
                                      Transform.translate(
                                    offset: _currentShakeOffset(),
                                    child: child,
                                  ),
                                  child: SizedBox(
                                    width: boardSize,
                                    height: boardSize,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      clipBehavior: Clip.none,
                                      children: [
                                        // Layer 1: STATIC raster-cached scalloped wooden board + 108 holes
                                        // (Zero repaints per frame — unlocks silky 60–120fps!)
                                        RepaintBoundary(
                                          child: CustomPaint(
                                            size: Size(boardSize, boardSize),
                                            isComplex: true,
                                            willChange: false,
                                            painter: JackarooStaticBoardPainter(
                                              seats: _seats,
                                              perspectiveSeat: _mySeat,
                                              woodBoardImage:
                                                  _vfx.woodBoardImage,
                                            ),
                                          ),
                                        ),
                                        // Layer 2: Ultra-lightweight dynamic marble & VFX overlay
                                        RepaintBoundary(
                                          child: GestureDetector(
                                            onTapUp: (d) =>
                                                _onBoardTap(d, boardSize),
                                            child: CustomPaint(
                                              size: Size(boardSize, boardSize),
                                              willChange: true,
                                              painter: JackarooBoardPainter(
                                                repaint: _boardRepaintListenable,
                                                vfx: _vfx,
                                                marbles: _marbles,
                                                seats: _seats,
                                                currentPlayer: _currentPlayer,
                                                perspectiveSeat: _mySeat,
                                                selectableMarbleIds:
                                                    selectableIds,
                                                selectedMarbleId:
                                                    _selectedMarbleId,
                                                previewTrackIndices:
                                                    previewTracks,
                                                previewHomeTargets:
                                                    previewHomes,
                                              ),
                                            ),
                                          ),
                                        ),
                                        RepaintBoundary(
                                          child: IgnorePointer(
                                            child: _buildCenterArena(boardSize),
                                          ),
                                        ),
                                        if (_flyingCard != null)
                                          IgnorePointer(
                                            child: _buildFlyingCardOverlay(
                                                boardSize),
                                          ),
                                        if (_showSwapCallout)
                                          IgnorePointer(
                                            child: _buildSwapCallout(),
                                          ),
                                        if (_bannerText != null &&
                                            !_showSwapCallout)
                                          Positioned(
                                            top: boardSize * 0.13,
                                            child: IgnorePointer(
                                              child: AnimatedSwitcher(
                                                duration: const Duration(
                                                    milliseconds: 220),
                                                child: Container(
                                                  key: ValueKey(_bannerText),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 14,
                                                    vertical: 6,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF0A241A)
                                                        .withValues(alpha: 0.92),
                                                    borderRadius:
                                                        BorderRadius.circular(20),
                                                    border: Border.all(
                                                      color: _bannerColor,
                                                      width: 1.5,
                                                    ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: _bannerColor
                                                            .withValues(
                                                                alpha: 0.4),
                                                        blurRadius: 12,
                                                      ),
                                                    ],
                                                  ),
                                                  child: Text(
                                                    _bannerText!,
                                                    style: TextStyle(
                                                      color: _bannerColor,
                                                      fontWeight:
                                                          FontWeight.w800,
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
                                ),

                                // 4 Corner Avatars wrapping the scalloped board
                                // Top-Left: Left Opponent (Team B)
                                Positioned(
                                  left: 10,
                                  top: 0,
                                  child: _buildCornerAvatar(
                                    _seats[_leftSeat],
                                    teamLetter: 'B',
                                    alignRight: false,
                                    showCardFan: true,
                                  ),
                                ),
                                // Top-Right: Partner / Ally (Team A)
                                Positioned(
                                  right: 10,
                                  top: 0,
                                  child: _buildCornerAvatar(
                                    _seats[_partnerSeat],
                                    teamLetter: 'A',
                                    alignRight: true,
                                    showCardFan: true,
                                  ),
                                ),
                                // Bottom-Left: You (Team A)
                                Positioned(
                                  left: 10,
                                  bottom: 0,
                                  child: _buildCornerAvatar(
                                    _seats[_mySeat],
                                    teamLetter: 'A',
                                    alignRight: false,
                                    showCardFan: false,
                                  ),
                                ),
                                // Bottom-Right: Right Opponent (Team B)
                                Positioned(
                                  right: 10,
                                  bottom: 0,
                                  child: _buildCornerAvatar(
                                    _seats[_rightSeat],
                                    teamLetter: 'B',
                                    alignRight: true,
                                    showCardFan: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  _buildContextualActionBar(controllingPartner),
                  _buildHumanHandArea(),
                  _buildBottomControlBar(),
                ],
              ),

              if (_winningTeam != null) _buildVictoryOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSwapCallout() {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.65, end: 1.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            'SWAP',
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w900,
              letterSpacing: 2.2,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 6
                ..color = const Color(0xFF064E3B),
            ),
          ),
          const Text(
            'SWAP',
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w900,
              letterSpacing: 2.2,
              color: Color(0xFF86EFAC),
              shadows: [
                Shadow(
                  color: Color(0xFFFACC15),
                  blurRadius: 16,
                ),
              ],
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
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      child: Row(
        children: [
          _glassIconBtn(
            icon: Icons.arrow_back_ios_new_rounded,
            tooltip: 'Leave Table',
            onTap: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFFFDE68A).withValues(alpha: 0.28),
              ),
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
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    'vs',
                    style: TextStyle(
                      color: Color(0xFFA7F3D0),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '$oppTeamHome/8',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 4),
                _dot(opp1Color),
                _dot(opp2Color),
              ],
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFFFACC15).withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🪙', style: TextStyle(fontSize: 12)),
                const SizedBox(width: 4),
                Text(
                  _isMp
                      ? (_mpTable!.stake > 0
                          ? '${_mpTable!.stake}'
                          : 'FREE 2v2')
                      : 'SOLO 2v2',
                  style: const TextStyle(
                    color: Color(0xFFFDE68A),
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          _glassIconBtn(
            icon: Icons.help_outline_rounded,
            tooltip: 'Card Rules',
            onTap: _showRulesSheet,
          ),
          const SizedBox(width: 6),
          _glassIconBtn(
            icon: Icons.tune_rounded,
            tooltip: 'Settings',
            onTap: _showSettingsSheet,
          ),
        ],
      ),
    );
  }

  Widget _glassIconBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color iconColor = Colors.white,
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFFF59E0B).withValues(alpha: 0.28)
                : Colors.black.withValues(alpha: 0.34),
            shape: BoxShape.circle,
            border: Border.all(
              color: active
                  ? const Color(0xFFFACC15)
                  : Colors.white.withValues(alpha: 0.16),
            ),
          ),
          child: Icon(icon, color: iconColor, size: 18),
        ),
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
      padding: const EdgeInsets.only(bottom: 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFF34D399).withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.graphic_eq_rounded,
                color: Color(0xFF6EE7B7), size: 13),
            const SizedBox(width: 5),
            Text(
              'Voice Live • ${widget.voiceRoomTitle}',
              style: const TextStyle(
                color: Color(0xFFA7F3D0),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Iconic 4-corner circular player avatar matching the Yalla Jackaroo reference:
  /// mini fanned card-backs behind opponent avatars, Team A/B badge, glowing turn ring,
  /// countdown timer overlay on the avatar, name pill below, and emote bubble.
  Widget _buildCornerAvatar(
    JackarooSeatProfile seat, {
    required String teamLetter,
    required bool alignRight,
    required bool showCardFan,
  }) {
    final isTurn = _currentPlayer == seat.seatIndex;
    final cardCount = _handCountFor(seat.seatIndex);
    final homeCount = _marbles
        .where((m) => m.owner == seat.seatIndex && m.zone == MarbleZone.home)
        .length;
    final emote = _activeEmotes[seat.seatIndex];
    final teamBadgeBg = teamLetter == 'A'
        ? const Color(0xFFDC2626)
        : const Color(0xFF0284C7);

    const avatarSize = 52.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Mini fanned card-backs peeking behind avatar (for opponents & partner)
            if (showCardFan && cardCount > 0)
              Positioned(
                top: -11,
                child: SizedBox(
                  width: 44,
                  height: 22,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      for (int i = 0; i < math.min(cardCount, 5); i++)
                        Transform.rotate(
                          angle: (i - (math.min(cardCount, 5) - 1) / 2.0) * 0.22,
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 14,
                            height: 20,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFD97706), Color(0xFF92400E)],
                              ),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: const Color(0xFFFDE68A),
                                width: 0.9,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

            // Circular Avatar with Active-Turn Golden Glow Ring
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              width: avatarSize,
              height: avatarSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isTurn ? const Color(0xFFFACC15) : seat.color,
                  width: isTurn ? 3.2 : 2.2,
                ),
                boxShadow: [
                  if (isTurn)
                    BoxShadow(
                      color: const Color(0xFFFACC15).withValues(alpha: 0.65),
                      blurRadius: 14,
                      spreadRadius: 1.5,
                    )
                  else
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                ],
              ),
              child: ClipOval(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildMiniAvatar(seat, radius: avatarSize / 2),
                    if (_isMp && isTurn)
                      ValueListenableBuilder<int>(
                        valueListenable: _remainingTurnSecondsNotifier,
                        builder: (context, secs, _) {
                          if (secs <= 0) return const SizedBox.shrink();
                          final color = secs <= 5
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFFACC15);
                          return Container(
                            color: Colors.black.withValues(alpha: 0.52),
                            alignment: Alignment.center,
                            child: Text(
                              '$secs',
                              style: TextStyle(
                                color: color,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 6),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),

            // Team Badge (A / B) at bottom-right of avatar
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 19,
                height: 19,
                decoration: BoxDecoration(
                  color: teamBadgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFDE68A), width: 1.4),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 3,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  teamLetter,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
              ),
            ),

            // Home count tiny indicator when >= 1 marble is safely home
            if (homeCount > 0)
              Positioned(
                left: -4,
                bottom: -2,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFF065F46),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: const Color(0xFF6EE7B7), width: 1.0),
                  ),
                  child: Text(
                    '🏠$homeCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),

            // Floating Emote Bubble beside avatar
            if (emote != null)
              Positioned(
                left: alignRight ? -38 : null,
                right: alignRight ? null : -38,
                top: 6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A241A).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(12),
                    border:
                        Border.all(color: const Color(0xFFFACC15), width: 1.3),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  child: Text(
                    emote,
                    style: const TextStyle(
                      fontSize: 14,
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 3),
        // Sleek dark translucent name pill below avatar
        Container(
          constraints: const BoxConstraints(maxWidth: 78),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: isTurn ? 0.68 : 0.46),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isTurn
                  ? const Color(0xFFFACC15).withValues(alpha: 0.8)
                  : Colors.white.withValues(alpha: 0.14),
              width: 1.0,
            ),
          ),
          child: Text(
            seat.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isTurn ? const Color(0xFFFDE68A) : Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 10,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMiniAvatar(JackarooSeatProfile seat, {double radius = 24}) {
    final hasUrl = seat.avatarUrl.trim().isNotEmpty;
    return Container(
      width: radius * 2,
      height: radius * 2,
      color: seat.color.withValues(alpha: 0.35),
      child: hasUrl
          ? CachedNetworkImage(
              imageUrl: seat.avatarUrl,
              fit: BoxFit.cover,
              memCacheWidth: 160,
              memCacheHeight: 160,
              errorWidget: (_, __, ___) => Center(
                child: Text(
                  seat.name.isNotEmpty ? seat.name[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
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
                  fontSize: 16,
                ),
              ),
            ),
    );
  }

  /// Center tossed-card pile resting naturally on the open wooden center arena
  /// (matching the reference video's angled discard stack).
  Widget _buildCenterArena(double boardSize) {
    final cardW = boardSize * 0.162;
    final cardH = boardSize * 0.232;
    final pile = _centerPileHistory;
    final last = _lastPlayedCard;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: cardW * 1.48,
          height: cardH * 1.24,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              if (pile.isEmpty && last == null)
                // Opening deck stack before first card is played
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.translate(
                      offset: const Offset(-2, 2),
                      child: Transform.rotate(
                        angle: -0.08,
                        child: _buildMiniCardBack(cardW * 0.88, cardH * 0.88),
                      ),
                    ),
                    _buildMiniCardBack(cardW * 0.88, cardH * 0.88),
                  ],
                )
              else if (pile.isEmpty && last != null)
                Transform.rotate(
                  angle: 0.08,
                  child: _buildCenterPlayedCardFace(
                    last,
                    cardW,
                    cardH,
                    highlightBorder: _lastPlayedBy != null
                        ? _seats[_lastPlayedBy!].color
                        : null,
                  ),
                )
              else
                for (int i = 0; i < pile.length; i++)
                  Transform.translate(
                    offset: pile[i].jitter,
                    child: Transform.rotate(
                      angle: pile[i].angle,
                      child: _buildCenterPlayedCardFace(
                        pile[i].card,
                        cardW,
                        cardH,
                        key: ValueKey('pile_${pile[i].seq}'),
                        isTop: i == pile.length - 1,
                        highlightBorder: (i == pile.length - 1 &&
                                pile[i].playedBy != null)
                            ? _seats[pile[i].playedBy!].color
                            : null,
                      ),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
          decoration: BoxDecoration(
            color: const Color(0xFF3E220D).withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0xFFFDE68A).withValues(alpha: 0.4),
              width: 0.8,
            ),
          ),
          child: Text(
            'Deck $_drawPileCount',
            style: const TextStyle(
              color: Color(0xFFFEF3C7),
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMiniCardBack(double w, double h) {
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5BA73), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: _localCardBackFile != null
          ? Image.file(
              _localCardBackFile!,
              fit: BoxFit.cover,
              cacheWidth: 240,
            )
          : CachedNetworkImage(
              imageUrl: JackarooAssets.cardBackUrl,
              fit: BoxFit.cover,
              placeholder: (_, __) => Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF92400E), Color(0xFF451A03)],
                  ),
                ),
              ),
              errorWidget: (_, __, ___) => Container(
                color: const Color(0xFF78350F),
                child: const Icon(Icons.style_rounded,
                    color: Color(0xFFFDE68A), size: 18),
              ),
            ),
    );
  }

  Widget _buildCenterPlayedCardFace(
    JackarooCard card,
    double w,
    double h, {
    Key? key,
    bool isTop = true,
    Color? highlightBorder,
  }) {
    final ink = card.isRed ? const Color(0xFFDC2626) : const Color(0xFF111827);
    return Container(
      key: key,
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: isTop ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlightBorder?.withValues(alpha: 0.65) ??
              const Color(0xFFCBD5E1),
          width: isTop ? 1.6 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isTop ? 0.36 : 0.22),
            blurRadius: isTop ? 8 : 4,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: EdgeInsets.all(w * 0.08),
      child: _buildCardFaceContent(card, ink, compact: true, cardWidth: w),
    );
  }

  Widget _buildContextualActionBar(bool controllingPartner) {
    if (!_isHumanTurn) {
      final activeName = _seats[_currentPlayer].name;
      return Container(
        height: 36,
        alignment: Alignment.center,
        child: Text(
          _isAnimating
              ? ''
              : (_pendingServerMove
                  ? 'Sending move...'
                  : '$activeName is thinking...'),
          style: TextStyle(
            color: const Color(0xFFD1FAE5).withValues(alpha: 0.9),
            fontWeight: FontWeight.w700,
            fontSize: 13,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
          ),
        ),
      );
    }

    if (_selectedCard == null) {
      return ValueListenableBuilder<int>(
        valueListenable: _remainingTurnSecondsNotifier,
        builder: (context, secs, _) {
          final timerBadge = _isMp && secs > 0 ? ' (${secs}s)' : '';
          final msg = _humanMustBurnOnly
              ? (_mustBurnCurrentTurn
                  ? 'Opponent played 10! Tap a card to BURN$timerBadge 🔥'
                  : 'No playable move — tap a card to BURN$timerBadge')
              : (controllingPartner
                  ? 'Play for Partner$timerBadge • Choose a card'
                  : 'Your Turn$timerBadge • Choose a card');
          return Container(
            height: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              msg,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _humanMustBurnOnly
                    ? const Color(0xFFFDBA74)
                    : const Color(0xFFFEF08A),
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                shadows: const [Shadow(color: Colors.black54, blurRadius: 5)],
              ),
            ),
          );
        },
      );
    }

    if (_humanMustBurnOnly) {
      final burnMove = _movesForSelectedCard.firstOrNull;
      return SizedBox(
        height: 40,
        child: Center(
          child: ElevatedButton.icon(
            onPressed: burnMove != null ? () => _submitMove(burnMove) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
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
        height: 40,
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
        height: 40,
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
        height: 40,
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
        height: 40,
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

    String hint = 'Choose a marble';
    if (card.rank == JackarooRank.jack) {
      hint = _selectedMarbleId != null
          ? 'Choose another marble to SWAP'
          : 'Choose your marble to SWAP';
    }
    return Container(
      height: 36,
      alignment: Alignment.center,
      child: Text(
        hint,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 14,
          shadows: [Shadow(color: Colors.black54, blurRadius: 5)],
        ),
      ),
    );
  }

  Widget _modePill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    Color accent = const Color(0xFFFACC15),
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: 0.28)
                : Colors.black.withValues(alpha: 0.36),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: active ? accent : Colors.white.withValues(alpha: 0.22),
              width: active ? 1.8 : 1.0,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFFE2E8F0),
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  /// Silky flying card overlay gliding from the active player's hand/corner
  /// straight into the center discard stack with smooth scale & rotation.
  Widget _buildFlyingCardOverlay(double boardSize) {
    final fc = _flyingCard;
    if (fc == null) return const SizedBox.shrink();

    final cardW = boardSize * 0.162;
    final cardH = boardSize * 0.232;

    // Origin offset relative to board center based on who played the card
    final Offset startOffset;
    final double startAngle;
    if (fc.playedBy == _mySeat) {
      startOffset = Offset(0, boardSize * 0.56);
      startAngle = 0.0;
    } else if (fc.playedBy == _leftSeat) {
      startOffset = Offset(-boardSize * 0.42, -boardSize * 0.42);
      startAngle = -0.35;
    } else if (fc.playedBy == _partnerSeat) {
      startOffset = Offset(boardSize * 0.42, -boardSize * 0.42);
      startAngle = 0.35;
    } else {
      startOffset = Offset(boardSize * 0.42, boardSize * 0.42);
      startAngle = 0.28;
    }

    return AnimatedBuilder(
      animation: _cardFlightController,
      builder: (context, child) {
        final rawT = _cardFlightController.value;
        final t = Curves.easeOutCubic.transform(rawT);
        final pos = Offset.lerp(startOffset, fc.targetJitter, t)!;
        // Slight arc lift mid-flight
        final arcLift = math.sin(rawT * math.pi) * 18.0;
        final angle = ui.lerpDouble(startAngle, fc.targetAngle, t)!;
        final scale = fc.playedBy == _mySeat
            ? ui.lerpDouble(1.16, 1.0, t)!
            : ui.lerpDouble(0.55, 1.0, t)!;

        return Transform.translate(
          offset: Offset(pos.dx, pos.dy - arcLift),
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(
              scale: scale,
              child: child,
            ),
          ),
        );
      },
      child: RepaintBoundary(
        child: _buildCenterPlayedCardFace(
          fc.card,
          cardW,
          cardH,
          isTop: true,
          highlightBorder: _seats[fc.playedBy].color,
        ),
      ),
    );
  }

  /// Centered crisp white Jackaroo cards floating directly on the emerald felt
  /// with silky `AnimatedPositioned` sliding when cards enter, lift, or leave.
  Widget _buildHumanHandArea() {
    final hand = _hiddenHandCardId == null
        ? _myHand
        : _myHand.where((c) => c.id != _hiddenHandCardId).toList();
    final playableCardIds = {for (final m in _allHumanLegalMoves) m.card.id};

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
      child: SizedBox(
        height: 118,
        child: hand.isEmpty
            ? Center(
                child: Text(
                  'Dealing next round...',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, c) {
                  final count = hand.length;
                  final cardW = ((c.maxWidth - 20) / math.max(count, 4))
                      .clamp(56.0, 74.0);
                  final cardH = (cardW * 1.44).clamp(84.0, 104.0);
                  const gap = 4.0;
                  final totalW = count * cardW + math.max(0, count - 1) * gap;
                  final startX = (c.maxWidth - totalW) / 2.0;

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (int i = 0; i < count; i++)
                        AnimatedPositioned(
                          key: ValueKey('hand_${hand[i].id}'),
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          left: startX + i * (cardW + gap),
                          top: _selectedCard?.id == hand[i].id ? 0.0 : 14.0,
                          width: cardW,
                          height: cardH,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey('deal_${hand[i].id}'),
                            tween: Tween(begin: 0.0, end: 1.0),
                            duration: Duration(milliseconds: 220 + i * 45),
                            curve: Curves.easeOutCubic,
                            builder: (context, v, child) {
                              if (v >= 0.999) return child!;
                              return Opacity(
                                opacity: v,
                                child: Transform.translate(
                                  offset: Offset(0, (1.0 - v) * 26.0),
                                  child: child,
                                ),
                              );
                            },
                            child: RepaintBoundary(
                              child: _buildPlayingCard(
                                card: hand[i],
                                width: cardW,
                                height: cardH,
                                isPlayable: _isHumanTurn &&
                                    playableCardIds.contains(hand[i].id),
                                isSelected: _selectedCard?.id == hand[i].id,
                                isBurnOnly: _humanMustBurnOnly,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _buildPlayingCard({
    required JackarooCard card,
    required double width,
    required double height,
    required bool isPlayable,
    required bool isSelected,
    required bool isBurnOnly,
  }) {
    final baseInk =
        card.isRed ? const Color(0xFFDC2626) : const Color(0xFF111827);
    // Tint directly instead of wrapping in `Opacity` (eliminates offscreen GPU saveLayer!)
    final ink = isPlayable ? baseInk : baseInk.withValues(alpha: 0.58);
    final borderColor = isSelected
        ? (isBurnOnly ? const Color(0xFFEF4444) : const Color(0xFFFACC15))
        : (isPlayable
            ? const Color(0xFFE2E8F0)
            : const Color(0xFF94A3B8).withValues(alpha: 0.55));

    return GestureDetector(
      onTap: isPlayable ? () => _onSelectCard(card) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: isPlayable
              ? const Color(0xFFFCFCFD)
              : const Color(0xFFD5DCE2),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: borderColor,
            width: isSelected ? 2.6 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? (isBurnOnly
                          ? const Color(0xFFEF4444)
                          : const Color(0xFFFACC15))
                      .withValues(alpha: 0.55)
                  : Colors.black.withValues(alpha: 0.34),
              blurRadius: isSelected ? 12 : 5,
              offset: Offset(0, isSelected ? 5 : 3),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(5, 4, 5, 5),
          child: _buildCardFaceContent(
            card,
            ink,
            compact: false,
            cardWidth: width,
          ),
        ),
      ),
    );
  }

  /// Authentic Yalla-Jackaroo card face iconography:
  /// Top-left stacked rank + suit, bold center rank + unmistakable rule graphic.
  Widget _buildCardFaceContent(
    JackarooCard card,
    Color ink, {
    required bool compact,
    required double cardWidth,
  }) {
    final topSize = (cardWidth * (compact ? 0.22 : 0.20)).clamp(10.0, 15.0);
    final suitSize = (cardWidth * (compact ? 0.20 : 0.18)).clamp(9.0, 13.5);
    final bigSize = (cardWidth * (compact ? 0.44 : 0.46)).clamp(18.0, 32.0);
    final subSize = (cardWidth * (compact ? 0.16 : 0.15)).clamp(8.0, 11.0);

    Widget centerGraphic() {
      switch (card.rank) {
        case JackarooRank.five:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '5',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: bigSize,
                  height: 0.95,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final c in const [
                    Color(0xFF22C55E),
                    Color(0xFFF59E0B),
                    Color(0xFFEF4444),
                    Color(0xFF3B82F6),
                  ])
                    Container(
                      width: compact ? 5 : 6.5,
                      height: compact ? 5 : 6.5,
                      margin: const EdgeInsets.symmetric(horizontal: 1.4),
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                ],
              ),
            ],
          );
        case JackarooRank.seven:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '7',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: bigSize,
                  height: 0.95,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '●+●=',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: subSize * 0.92,
                  height: 1.0,
                ),
              ),
            ],
          );
        case JackarooRank.four:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '4',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: bigSize,
                  height: 0.95,
                ),
              ),
              Text(
                '↩ -4',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: subSize,
                  height: 1.05,
                ),
              ),
            ],
          );
        case JackarooRank.ten:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                color: ink,
                size: bigSize * 0.85,
              ),
              Container(
                width: cardWidth * 0.56,
                height: 1.6,
                margin: const EdgeInsets.symmetric(vertical: 2),
                color: ink.withValues(alpha: 0.7),
              ),
              Text(
                '10',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: subSize * 1.15,
                  height: 1.0,
                ),
              ),
            ],
          );
        case JackarooRank.ace:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.arrow_circle_up_rounded,
                color: ink,
                size: bigSize * 0.82,
              ),
              const SizedBox(height: 2),
              Text(
                '1 • 11',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: subSize * 0.95,
                  height: 1.0,
                ),
              ),
            ],
          );
        case JackarooRank.king:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.gavel_rounded,
                color: ink,
                size: bigSize * 0.78,
              ),
              const SizedBox(height: 2),
              Text(
                '13►⚔',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: subSize * 0.95,
                  height: 1.0,
                ),
              ),
            ],
          );
        case JackarooRank.jack:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.swap_horiz_rounded,
                color: ink,
                size: bigSize * 0.92,
              ),
              Text(
                'SWAP',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: subSize * 0.92,
                  height: 1.0,
                ),
              ),
            ],
          );
        case JackarooRank.queen:
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Q',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: bigSize * 0.95,
                  height: 0.95,
                ),
              ),
              Text(
                '+12',
                style: TextStyle(
                  color: ink.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w900,
                  fontSize: subSize,
                  height: 1.05,
                ),
              ),
            ],
          );
        default:
          return Text(
            card.rankLabel,
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w900,
              fontSize: bigSize * 1.05,
              height: 1.0,
            ),
          );
      }
    }

    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                card.rankLabel,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: topSize,
                  height: 0.95,
                ),
              ),
              Text(
                card.suitSymbol,
                style: TextStyle(
                  color: ink,
                  fontSize: suitSize,
                  height: 0.95,
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: const Alignment(0.10, 0.35),
          child: centerGraphic(),
        ),
      ],
    );
  }

  /// Compact bottom utility bar floating over the emerald felt
  /// (Sound toggle, BGM toggle, Quick Emotes in MP / Solo status, Settings).
  Widget _buildBottomControlBar() {
    final myEmote = _activeEmotes[_mySeat];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Row(
        children: [
          _glassIconBtn(
            icon: _sfxMuted
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            tooltip: _sfxMuted ? 'Unmute Sound' : 'Mute Sound',
            iconColor: _sfxMuted ? const Color(0xFFFCA5A5) : Colors.white,
            onTap: () {
              setState(() {
                _sfxMuted = !_sfxMuted;
                _sfx.muted = _sfxMuted;
              });
              _sfx.syncBgm();
            },
          ),
          const SizedBox(width: 8),
          _glassIconBtn(
            icon: _bgmEnabled && widget.voiceRoomTitle == null
                ? Icons.music_note_rounded
                : Icons.music_off_rounded,
            tooltip: 'Toggle Lounge BGM',
            iconColor: (_bgmEnabled && widget.voiceRoomTitle == null)
                ? const Color(0xFF6EE7B7)
                : const Color(0xFF94A3B8),
            onTap: () {
              setState(() {
                _bgmEnabled = !_bgmEnabled;
                _sfx.bgmEnabled = _bgmEnabled;
              });
              _sfx.syncBgm();
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _isMp
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final e in _quickEmotes)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: InkWell(
                              onTap: () => _sendEmote(e),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: myEmote == e
                                      ? const Color(0xFFF59E0B)
                                          .withValues(alpha: 0.30)
                                      : Colors.black.withValues(alpha: 0.32),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: Text(
                                  e,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                : Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.30),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Jackaroo 2v2 • Tap a card to play',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.62),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          if (!_isMp)
            _glassIconBtn(
              icon: Icons.refresh_rounded,
              tooltip: 'New Solo Match',
              onTap: _startNewSoloGame,
            ),
        ],
      ),
    );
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
