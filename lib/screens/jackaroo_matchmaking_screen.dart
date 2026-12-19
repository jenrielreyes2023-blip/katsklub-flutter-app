import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../games/jackaroo/jackaroo_lobby_background.dart';
import '../games/jackaroo/jackaroo_multiplayer_models.dart';
import '../models/user.dart';
import '../services/feed_service.dart';
import 'jackaroo_game_screen.dart';

/// Emerald radar matchmaking screen shown ONLY after the host presses Start
/// with fewer than 4 players (or for Solo AI quick launch).
///
/// Displays your team (you + seated partner) vs opponent slots on the radar,
/// animates concentric radar rings + VS orb + rotating tips, and automatically
/// enters the live game once opponents match or Persona Bots fill remaining slots.
class JackarooMatchmakingScreen extends StatefulWidget {
  const JackarooMatchmakingScreen({
    required this.user,
    required this.tierTitle,
    required this.stake,
    required this.modeLabel,
    this.initialTable,
    this.isSoloPractice = false,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    super.key,
  });

  final User user;
  final String tierTitle;
  final int stake;
  final String modeLabel;

  /// Active server table already in `'matching'` state after host tapped Start.
  final JackarooTableSummary? initialTable;

  final bool isSoloPractice;
  final String? voiceRoomTitle;
  final List<JackarooPeerInfo> voiceRoomPeers;

  @override
  State<JackarooMatchmakingScreen> createState() =>
      _JackarooMatchmakingScreenState();
}

class _JackarooMatchmakingScreenState extends State<JackarooMatchmakingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _radarController;
  Timer? _elapsedTimer;
  Timer? _tipTimer;
  Timer? _soloTimer;

  int _elapsedSec = 0;
  int _tipIndex = 0;
  bool _launched = false;
  bool _poppedBack = false;
  JackarooTableSummary? _table;

  static const List<String> _tips = [
    'Tap a card, then tap a glowing marble to move it.',
    'Play a 4 right from your Base for a fast shortcut behind your Home gate!',
    'Card 7 lets you split 7 steps across two of your marbles.',
    'King (13) eliminates every unprotected marble in its path!',
    'Use Card 5 to push an opponent right past their Home gate.',
    'Play a 10 to force the next player to burn a card on their turn.',
    'Card J swaps your marble with any unprotected marble on the track!',
    'Once all 4 of your marbles reach Home, you play for your Partner!',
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
      _soloTimer = Timer(const Duration(milliseconds: 1600), () {
        if (!mounted || _launched) return;
        _launched = true;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => JackarooGameScreen(
              user: widget.user,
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
    socket.on('jackaroo:table_state', _onTableState);
    socket.on('jackaroo:matching_started', _onMatchingUpdated);
    socket.on('jackaroo:game_started', _onGameStarted);
    socket.on('jackaroo:error', _onError);
  }

  void _unbindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('jackaroo:table_state', _onTableState);
    socket.off('jackaroo:matching_started', _onMatchingUpdated);
    socket.off('jackaroo:game_started', _onGameStarted);
    socket.off('jackaroo:error', _onError);
  }

  void _onMatchingUpdated(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final t = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    setState(() => _table = t);
  }

  void _onTableState(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final t = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    if (t.status == 'playing' && raw['state'] is Map) {
      final state = JackarooRemoteState.fromJson(
        Map<String, dynamic>.from(raw['state'] as Map),
      );
      _enterLiveGame(t, state);
      return;
    }
    if (t.status == 'waiting' && !_poppedBack && !_launched) {
      // Host cancelled matchmaking -> return cleanly to Pre-Match Party Room
      _poppedBack = true;
      Navigator.of(context).pop(t);
      return;
    }
    setState(() => _table = t);
  }

  void _onGameStarted(dynamic raw) {
    if (!mounted || raw is! Map) return;
    if (raw['table'] is! Map || raw['state'] is! Map) return;
    final t = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    final s = JackarooRemoteState.fromJson(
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

  void _enterLiveGame(JackarooTableSummary t, JackarooRemoteState state) {
    if (_launched || !mounted) return;
    _launched = true;
    HapticFeedback.mediumImpact();
    _unbindSocket();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => JackarooGameScreen(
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
      FeedService.getSocket()?.emit('jackaroo:cancel_matching', {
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
    FeedService.getSocket()?.emit('jackaroo:start_game', {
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

    // Determine my team seats (Team A = 0 & 2, Team B = 1 & 3)
    int myTeam = 0;
    if (_table != null) {
      for (final s in _table!.seats) {
        if (s != null &&
            !s.isBot &&
            s.userId.toString() == widget.user.id.toString()) {
          myTeam = s.seatIndex % 2;
          break;
        }
      }
    }

    final myTeamSeats = _table != null
        ? [
            _table!.seats[myTeam == 0 ? 0 : 1],
            _table!.seats[myTeam == 0 ? 2 : 3],
          ]
        : <JackarooRemoteSeat?>[
            JackarooRemoteSeat(
              seatIndex: 0,
              userId: int.tryParse(widget.user.id ?? '0') ?? 0,
              username: widget.user.username ?? 'You',
              fullName: widget.user.fullName ?? widget.user.username ?? 'You',
              avatarUrl: widget.user.avatarUrl ?? '',
              isBot: false,
              isConnected: true,
            ),
            null,
          ];

    final oppTeamSeats = _table != null
        ? [
            _table!.seats[myTeam == 0 ? 1 : 0],
            _table!.seats[myTeam == 0 ? 3 : 2],
          ]
        : const <JackarooRemoteSeat?>[null, null];

    final leftPrimary = myTeamSeats[0] ?? myTeamSeats[1];
    final leftPartner = myTeamSeats[0] != null ? myTeamSeats[1] : null;
    final rightPrimary = oppTeamSeats[0] ?? oppTeamSeats[1];
    final rightPartner = oppTeamSeats[0] != null ? oppTeamSeats[1] : null;

    return Scaffold(
      body: JackarooEmeraldBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              // Top bar: Back/Cancel | Tier Title | Start Now (Host)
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
                            color: Colors.black.withValues(alpha: 0.30),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xFFFACC15)
                                  .withValues(alpha: 0.45),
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

              // Translucent dark emerald timer strip
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.22),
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
                          ? 'Estimated Time 00:02 • Solo AI'
                          : 'Estimated Time 00:06 • ${widget.modeLabel} (${_table?.occupiedCount ?? 1}/4)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Center Animated Radar Rings + Teams + VS Orb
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
                            painter: _RadarRingPainter(_radarController.value),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Left side: Your Team (1 or 2 avatars stacked cleanly!)
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildPlayerOrb(
                                  name: leftPrimary?.username ??
                                      widget.user.username ??
                                      'You',
                                  avatarUrl: leftPrimary?.avatarUrl ??
                                      widget.user.avatarUrl ??
                                      '',
                                  isFilled: true,
                                  ringColor: const Color(0xFFF5B237),
                                  size: leftPartner != null ? 54 : 64,
                                ),
                                if (leftPartner != null) ...[
                                  const SizedBox(height: 10),
                                  _buildPlayerOrb(
                                    name: leftPartner.username,
                                    avatarUrl: leftPartner.avatarUrl,
                                    isFilled: true,
                                    ringColor: const Color(0xFFFDE047),
                                    size: 54,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(width: 14),
                            // Luminous VS Orb
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const RadialGradient(
                                  center: Alignment(-0.2, -0.25),
                                  colors: [
                                    Color(0xFFFFFFFF),
                                    Color(0xFFD8CCFF),
                                    Color(0xFF9F8CE8),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFA78BFA)
                                        .withValues(alpha: 0.45),
                                    blurRadius: 22,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: const Text(
                                'VS',
                                style: TextStyle(
                                  color: Color(0xFF4C1D95),
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            // Right side: Opponent Team slots
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildPlayerOrb(
                                  name: rightPrimary?.username ?? 'Empty',
                                  avatarUrl: rightPrimary?.avatarUrl ?? '',
                                  isFilled: rightPrimary != null,
                                  ringColor: rightPrimary != null
                                      ? const Color(0xFF38BDF8)
                                      : Colors.white.withValues(alpha: 0.45),
                                  size: leftPartner != null ? 54 : 64,
                                ),
                                if (leftPartner != null) ...[
                                  const SizedBox(height: 10),
                                  _buildPlayerOrb(
                                    name: rightPartner?.username ?? 'Empty',
                                    avatarUrl: rightPartner?.avatarUrl ?? '',
                                    isFilled: rightPartner != null,
                                    ringColor: rightPartner != null
                                        ? const Color(0xFF34D399)
                                        : Colors.white.withValues(alpha: 0.45),
                                    size: 54,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Bottom Rotating Gameplay Tips Card
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101926).withValues(alpha: 0.80),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.30),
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
                                colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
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
                                  'TIP',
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
            constraints: const BoxConstraints(maxWidth: 74),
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

class _RadarRingPainter extends CustomPainter {
  const _RadarRingPainter(this.phase);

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
            const Color(0xFFA78BFA).withValues(alpha: 0.88),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _RadarRingPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
