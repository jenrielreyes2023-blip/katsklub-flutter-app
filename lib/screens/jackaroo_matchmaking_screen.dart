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

/// Emerald radar matchmaking screen modeled after pro mobile Jackaroo lobbies.
///
/// Connects to a live Socket.IO table (`jackaroo:quick_match` or `create_table`),
/// animates concentric radar rings + VS orb + rotating gameplay tips, and
/// automatically fills remaining seats with KatsKlub Smart Persona Bots after
/// a short wait so players never get stuck waiting!
class JackarooMatchmakingScreen extends StatefulWidget {
  const JackarooMatchmakingScreen({
    required this.user,
    required this.tierTitle,
    required this.stake,
    required this.modeLabel,
    this.isSoloPractice = false,
    this.voiceRoomId,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    super.key,
  });

  final User user;
  final String tierTitle;
  final int stake;
  final String modeLabel;
  final bool isSoloPractice;
  final String? voiceRoomId;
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
  Timer? _autoFillTimer;

  int _elapsedSec = 0;
  int _tipIndex = 0;
  bool _launched = false;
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
      // Short dramatic 1.8s matchmaking beat then launch Solo AI match
      _autoFillTimer = Timer(const Duration(milliseconds: 1800), () {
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
      _bindAndQueueLiveMatch();
    }
  }

  void _bindAndQueueLiveMatch() {
    final socket = FeedService.getSocket();
    if (socket == null) {
      // Offline fallback -> launch Solo practice after 1.5s
      _autoFillTimer = Timer(const Duration(milliseconds: 1500), () {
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
      return;
    }

    socket.on('jackaroo:table_state', _onTableState);
    socket.on('jackaroo:game_started', _onGameStarted);
    socket.on('jackaroo:error', _onError);

    if (widget.voiceRoomId != null && widget.voiceRoomId!.isNotEmpty) {
      socket.emit('jackaroo:create_table', {
        'stake': widget.stake,
        'title': '${widget.voiceRoomTitle ?? "Voice Room"} • ${widget.tierTitle}',
        'voiceRoomId': widget.voiceRoomId,
        'voiceRoomTitle': widget.voiceRoomTitle,
      });
    } else {
      socket.emit('jackaroo:quick_match', {'stake': widget.stake});
    }

    // After 4.5s, if we're host and seats aren't full yet, auto-start filling with Persona Bots!
    _autoFillTimer = Timer(const Duration(milliseconds: 4500), () {
      _tryStartWithBots();
    });
  }

  void _tryStartWithBots() {
    if (!mounted || _launched || _table == null) return;
    if (_table!.status != 'waiting') return;
    if (_table!.hostUserId.toString() == widget.user.id.toString()) {
      FeedService.getSocket()?.emit('jackaroo:start_game', {
        'tableId': _table!.tableId,
        'fillWithBots': true,
      });
    }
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
    setState(() => _table = t);
    // If all 4 human seats filled up immediately, start right away!
    if (t.occupiedCount >= 4 &&
        t.hostUserId.toString() == widget.user.id.toString()) {
      _tryStartWithBots();
    }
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
        'Could not join table';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.of(context).pop();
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

  void _unbindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('jackaroo:table_state', _onTableState);
    socket.off('jackaroo:game_started', _onGameStarted);
    socket.off('jackaroo:error', _onError);
  }

  void _cancelMatchmaking() {
    HapticFeedback.selectionClick();
    if (_table != null && _table!.status == 'waiting') {
      FeedService.getSocket()?.emit('jackaroo:leave_table', {
        'tableId': _table!.tableId,
      });
    }
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _tipTimer?.cancel();
    _autoFillTimer?.cancel();
    _radarController.dispose();
    if (!_launched && _table != null && _table!.status == 'waiting') {
      FeedService.getSocket()?.emit('jackaroo:leave_table', {
        'tableId': _table!.tableId,
      });
    }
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
    final myName = (widget.user.username?.trim().isNotEmpty == true)
        ? widget.user.username!.trim()
        : (widget.user.fullName ?? 'You');

    // Find opponent seat if someone already joined
    JackarooRemoteSeat? otherHuman;
    if (_table != null) {
      for (final s in _table!.seats) {
        if (s != null && s.userId.toString() != widget.user.id.toString()) {
          otherHuman = s;
          break;
        }
      }
    }

    final isHost = _table != null &&
        _table!.hostUserId.toString() == widget.user.id.toString();

    return Scaffold(
      body: JackarooEmeraldBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              // Top bar: Back | Tier Title | Start Now / Hide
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
                    GestureDetector(
                      onTap: isHost ? _tryStartWithBots : _cancelMatchmaking,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.30),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isHost ? Icons.bolt_rounded : Icons.home_rounded,
                              color: isHost
                                  ? const Color(0xFFFACC15)
                                  : Colors.white,
                              size: 14,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isHost ? 'Start' : 'Hide',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
                          : 'Estimated Time 00:05 • ${widget.modeLabel}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Center Animated Radar Rings + Avatars + VS Orb
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: 280,
                    height: 280,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _radarController,
                          builder: (_, __) => CustomPaint(
                            size: const Size(270, 270),
                            painter: _RadarRingPainter(_radarController.value),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildPlayerOrb(
                              name: myName,
                              avatarUrl: widget.user.avatarUrl ?? '',
                              isFilled: true,
                              ringColor: const Color(0xFFF5B237),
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
                            _buildPlayerOrb(
                              name: otherHuman?.username ?? 'Empty',
                              avatarUrl: otherHuman?.avatarUrl ?? '',
                              isFilled: otherHuman != null,
                              ringColor: otherHuman != null
                                  ? const Color(0xFF38BDF8)
                                  : Colors.white.withValues(alpha: 0.45),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Bottom Rotating Gameplay Tips Card (exact Yappi style!)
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
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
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
                        fontSize: 22,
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
                            fontSize: 22,
                          ),
                        )
                      : const Icon(Icons.more_horiz_rounded,
                          color: Colors.white70, size: 28),
                ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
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
                fontSize: 11.5,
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

    // 3 concentric translucent radar rings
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

    // Rotating glowing lavender sweep arc on outer ring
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
