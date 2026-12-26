import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../games/uno/uno_lobby_background.dart';
import '../games/uno/uno_multiplayer_models.dart';
import '../models/user.dart';
import '../services/feed_service.dart';
import 'uno_game_screen.dart';

/// Animated radar matchmaking screen shown after host presses Start
/// with open seats (or for Solo AI quick launch).
class UnoMatchmakingScreen extends StatefulWidget {
  const UnoMatchmakingScreen({
    required this.user,
    required this.tierTitle,
    required this.stake,
    required this.modeLabel,
    this.maxPlayers = 2,
    this.initialTable,
    this.isSoloPractice = false,
    this.soloSmartAi = true,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    super.key,
  });

  final User user;
  final String tierTitle;
  final int stake;
  final String modeLabel;
  final int maxPlayers;
  final UnoTableSummary? initialTable;
  final bool isSoloPractice;
  final bool soloSmartAi;
  final String? voiceRoomTitle;
  final List<UnoPeerInfo> voiceRoomPeers;

  @override
  State<UnoMatchmakingScreen> createState() => _UnoMatchmakingScreenState();
}

class _UnoMatchmakingScreenState extends State<UnoMatchmakingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _radarController;
  Timer? _elapsedTimer;
  Timer? _tipTimer;
  Timer? _soloTimer;

  int _elapsedSec = 0;
  int _tipIndex = 0;
  bool _launched = false;
  bool _poppedBack = false;
  UnoTableSummary? _table;

  static const List<String> _tips = [
    'Stack +2 on +2 and +4 on +4 to pass a massive penalty to your rival!',
    'In 1v1 duels, Reverse acts like Skip — you play again right away!',
    'Tap the glowing UNO! button before playing down to 1 card so you stay safe.',
    'Spot a rival at 1 card who forgot UNO? Smash CATCH! to deal them +2 cards!',
    'Drew a playable card? Play it immediately or tap Keep & Pass to save it.',
    'Save Wild and Wild +4 cards for moments when your rival is almost out!',
  ];

  @override
  void initState() {
    super.initState();
    _table = widget.initialTable;
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();

    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSec++);
    });

    _tipTimer = Timer.periodic(const Duration(milliseconds: 3400), (_) {
      if (mounted) setState(() => _tipIndex = (_tipIndex + 1) % _tips.length);
    });

    if (widget.isSoloPractice) {
      _soloTimer = Timer(const Duration(milliseconds: 1450), () {
        if (!mounted || _launched) return;
        _launched = true;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => UnoGameScreen(
              user: widget.user,
              soloMaxPlayers: widget.maxPlayers,
              soloSmartAi: widget.soloSmartAi,
              voiceRoomTitle: widget.voiceRoomTitle,
              voiceRoomPeers: widget.voiceRoomPeers,
            ),
          ),
        );
      });
    } else {
      _bindSocket();
    }
  }

  void _bindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.on('uno:table_state', _onTableState);
    socket.on('uno:matching_started', _onMatchingUpdated);
    socket.on('uno:game_started', _onGameStarted);
    socket.on('uno:error', _onError);
  }

  void _unbindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('uno:table_state', _onTableState);
    socket.off('uno:matching_started', _onMatchingUpdated);
    socket.off('uno:game_started', _onGameStarted);
    socket.off('uno:error', _onError);
  }

  void _onMatchingUpdated(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final t = UnoTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    setState(() => _table = t);
  }

  void _onTableState(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final t = UnoTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    if (t.status == 'playing' && raw['state'] is Map) {
      final state = UnoRemoteState.fromJson(
        Map<String, dynamic>.from(raw['state'] as Map),
      );
      _enterLiveGame(t, state);
      return;
    }
    if (t.status == 'waiting' && !_poppedBack && !_launched) {
      _poppedBack = true;
      Navigator.of(context).pop(t);
      return;
    }
    setState(() => _table = t);
  }

  void _onGameStarted(dynamic raw) {
    if (!mounted || raw is! Map) return;
    if (raw['table'] is! Map || raw['state'] is! Map) return;
    final t = UnoTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    final s = UnoRemoteState.fromJson(
      Map<String, dynamic>.from(raw['state'] as Map),
    );
    _enterLiveGame(t, s);
  }

  void _onError(dynamic raw) {
    if (!mounted) return;
    final msg = (raw is Map ? raw['message']?.toString() : null) ??
        'Matchmaking error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
    if (!_poppedBack) {
      _poppedBack = true;
      Navigator.of(context).pop();
    }
  }

  void _enterLiveGame(UnoTableSummary t, UnoRemoteState state) {
    if (_launched || !mounted) return;
    _launched = true;
    HapticFeedback.mediumImpact();
    _unbindSocket();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => UnoGameScreen(
          user: widget.user,
          voiceRoomTitle: t.voiceRoomTitle ?? widget.voiceRoomTitle,
          multiplayerTable: t,
          initialRemoteState: state,
        ),
      ),
    );
  }

  void _cancelMatchmaking() {
    HapticFeedback.selectionClick();
    if (!widget.isSoloPractice && _table != null) {
      FeedService.getSocket()?.emit('uno:cancel_matching', {
        'tableId': _table!.tableId,
      });
    }
    if (!_poppedBack) {
      _poppedBack = true;
      Navigator.of(context).pop();
    }
  }

  void _startNowWithBots() {
    if (_table == null || _launched) return;
    HapticFeedback.mediumImpact();
    FeedService.getSocket()?.emit('uno:start_game', {
      'tableId': _table!.tableId,
      'fillWithBots': true,
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _tipTimer?.cancel();
    _soloTimer?.cancel();
    _radarController.dispose();
    _unbindSocket();
    super.dispose();
  }

  String _formatClock(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isHost = _table != null &&
        _table!.hostUserId.toString() == widget.user.id.toString();
    final maxP = _table?.maxPlayers ?? widget.maxPlayers;

    UnoRemoteSeat? mySeat;
    final others = <UnoRemoteSeat?>[];
    if (_table != null) {
      for (final s in _table!.seats) {
        if (s != null &&
            !s.isBot &&
            s.userId.toString() == widget.user.id.toString()) {
          mySeat = s;
        } else {
          others.add(s);
        }
      }
    } else {
      mySeat = UnoRemoteSeat(
        seatIndex: 0,
        userId: int.tryParse(widget.user.id ?? '0') ?? 0,
        username: widget.user.username ?? 'You',
        fullName: widget.user.fullName ?? widget.user.username ?? 'You',
        avatarUrl: widget.user.avatarUrl ?? '',
        isBot: false,
        isConnected: true,
      );
      for (int i = 1; i < maxP; i++) {
        others.add(null);
      }
    }

    return Scaffold(
      body: UnoRoyalBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _cancelMatchmaking,
                      icon: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        widget.tierTitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (isHost)
                      GestureDetector(
                        onTap: _startNowWithBots,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.32),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xFFFACC15)
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.bolt_rounded,
                                  color: Color(0xFFFACC15), size: 14),
                              SizedBox(width: 3),
                              Text(
                                'Fill Now',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 48),
                  ],
                ),
              ),

              const SizedBox(height: 14),
              const Text(
                'Matching...',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 12),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.24),
                  border: Border.symmetric(
                    horizontal: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      _formatClock(_elapsedSec),
                      style: const TextStyle(
                        color: Color(0xFFF5B237),
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.2,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.isSoloPractice
                          ? 'Estimated Time 00:02 • ${widget.modeLabel}'
                          : 'Estimated Time 00:06 • ${widget.modeLabel} (${_table?.occupiedCount ?? 1}/$maxP)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: Center(
                  child: SizedBox(
                    width: 300,
                    height: 290,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _radarController,
                          builder: (_, __) => CustomPaint(
                            size: const Size(276, 276),
                            painter: _UnoRadarPainter(_radarController.value),
                          ),
                        ),
                        if (maxP == 2)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _buildPlayerOrb(
                                name: mySeat?.username ??
                                    widget.user.username ??
                                    'You',
                                avatarUrl: mySeat?.avatarUrl ??
                                    widget.user.avatarUrl ??
                                    '',
                                isFilled: true,
                                ringColor: const Color(0xFFF5B237),
                                size: 68,
                              ),
                              const SizedBox(width: 18),
                              _buildVsOrb(),
                              const SizedBox(width: 18),
                              _buildPlayerOrb(
                                name: others.isNotEmpty && others[0] != null
                                    ? others[0]!.username
                                    : 'Searching',
                                avatarUrl: others.isNotEmpty && others[0] != null
                                    ? others[0]!.avatarUrl
                                    : '',
                                isFilled: others.isNotEmpty && others[0] != null,
                                ringColor:
                                    others.isNotEmpty && others[0] != null
                                        ? const Color(0xFF38BDF8)
                                        : Colors.white.withValues(alpha: 0.45),
                                size: 68,
                              ),
                            ],
                          )
                        else
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildPlayerOrb(
                                    name: mySeat?.username ?? 'You',
                                    avatarUrl: mySeat?.avatarUrl ?? '',
                                    isFilled: true,
                                    ringColor: const Color(0xFFF5B237),
                                    size: 54,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildPlayerOrb(
                                    name: others.length > 1 && others[1] != null
                                        ? others[1]!.username
                                        : 'Empty',
                                    avatarUrl:
                                        others.length > 1 && others[1] != null
                                            ? others[1]!.avatarUrl
                                            : '',
                                    isFilled:
                                        others.length > 1 && others[1] != null,
                                    ringColor:
                                        others.length > 1 && others[1] != null
                                            ? const Color(0xFF34D399)
                                            : Colors.white
                                                .withValues(alpha: 0.45),
                                    size: 54,
                                  ),
                                ],
                              ),
                              const SizedBox(width: 14),
                              _buildVsOrb(),
                              const SizedBox(width: 14),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildPlayerOrb(
                                    name: others.isNotEmpty && others[0] != null
                                        ? others[0]!.username
                                        : 'Empty',
                                    avatarUrl:
                                        others.isNotEmpty && others[0] != null
                                            ? others[0]!.avatarUrl
                                            : '',
                                    isFilled:
                                        others.isNotEmpty && others[0] != null,
                                    ringColor:
                                        others.isNotEmpty && others[0] != null
                                            ? const Color(0xFF38BDF8)
                                            : Colors.white
                                                .withValues(alpha: 0.45),
                                    size: 54,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildPlayerOrb(
                                    name: others.length > 2 && others[2] != null
                                        ? others[2]!.username
                                        : 'Empty',
                                    avatarUrl:
                                        others.length > 2 && others[2] != null
                                            ? others[2]!.avatarUrl
                                            : '',
                                    isFilled:
                                        others.length > 2 && others[2] != null,
                                    ringColor:
                                        others.length > 2 && others[2] != null
                                            ? const Color(0xFFF472B6)
                                            : Colors.white
                                                .withValues(alpha: 0.45),
                                    size: 54,
                                  ),
                                ],
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF140D24).withValues(alpha: 0.84),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFFF5B237).withValues(alpha: 0.30),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFF6B5B), Color(0xFFF59E0B)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Icon(
                              Icons.lightbulb_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'UNO TIP',
                                  style: TextStyle(
                                    color: Color(0xFFF5B237),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 280),
                                  child: Text(
                                    _tips[_tipIndex],
                                    key: ValueKey(_tipIndex),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (int i = 0; i < _tips.length; i++)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 240),
                              margin: const EdgeInsets.only(right: 4),
                              width: i == _tipIndex ? 16 : 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: i == _tipIndex
                                    ? const Color(0xFFF5B237)
                                    : Colors.white.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVsOrb() {
    return Container(
      width: 66,
      height: 66,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(-0.2, -0.25),
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFFDE68A),
            Color(0xFFEF4444),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFEF4444).withValues(alpha: 0.48),
            blurRadius: 22,
            spreadRadius: 2,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: const Text(
        'VS',
        style: TextStyle(
          color: Color(0xFF450A0A),
          fontSize: 23,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
  }

  Widget _buildPlayerOrb({
    required String name,
    required String avatarUrl,
    required bool isFilled,
    required Color ringColor,
    double size = 64,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: isFilled ? 0.12 : 0.08),
            border: Border.all(color: ringColor, width: isFilled ? 2.4 : 1.4),
          ),
          clipBehavior: Clip.antiAlias,
          child: isFilled && avatarUrl.isNotEmpty
              ? CachedNetworkImage(
                  imageUrl: avatarUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Center(
                    child: Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 20,
                      ),
                    ),
                  ),
                )
              : Center(
                  child: isFilled
                      ? Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                          ),
                        )
                      : const Icon(Icons.more_horiz_rounded,
                          color: Colors.white70, size: 26),
                ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 78),
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _UnoRadarPainter extends CustomPainter {
  const _UnoRadarPainter(this.phase);

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width * 0.48;

    for (final frac in [0.46, 0.72, 0.98]) {
      canvas.drawCircle(
        center,
        maxR * frac,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.14),
      );
    }

    final sweepStart = phase * 2 * math.pi;
    final rect = Rect.fromCircle(center: center, radius: maxR * 0.98);
    canvas.drawArc(
      rect,
      sweepStart,
      math.pi * 0.36,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: sweepStart,
          endAngle: sweepStart + math.pi * 0.36,
          colors: [
            Colors.transparent,
            const Color(0xFFF5B237).withValues(alpha: 0.90),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _UnoRadarPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
