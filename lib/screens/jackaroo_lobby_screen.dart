import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../games/jackaroo/jackaroo_assets.dart';
import '../games/jackaroo/jackaroo_multiplayer_models.dart';
import '../models/user.dart';
import '../services/feed_service.dart';
import 'jackaroo_game_screen.dart';

/// Real-time 2v2 Jackaroo Multiplayer Lobby & Waiting Table Room.
///
/// Supports:
/// - Quick Match & Open Tables list (Free / 50 / 200 Coins stakes)
/// - Interactive 4-seat 2v2 team selection (Team Red/Gold vs Blue/Green)
/// - Voice Room shared table mode (everyone inside a VR joins the same live table)
/// - Host "Start Match" with automatic Smart Persona Bot fill for empty seats
/// - One-tap fallback to Solo Offline vs Bots
class JackarooLobbyScreen extends StatefulWidget {
  const JackarooLobbyScreen({
    required this.user,
    this.voiceRoomId,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    super.key,
  });

  final User user;
  final String? voiceRoomId;
  final String? voiceRoomTitle;
  final List<JackarooPeerInfo> voiceRoomPeers;

  @override
  State<JackarooLobbyScreen> createState() => _JackarooLobbyScreenState();
}

class _JackarooLobbyScreenState extends State<JackarooLobbyScreen> {
  int _selectedStake = 0; // 0 = Free, 50, 200
  double _coinsBalance = 0;
  int _wins = 0;
  int _gamesPlayed = 0;
  bool _isConnecting = true;
  bool _launchedGame = false;

  List<JackarooTableSummary> _openTables = const [];
  JackarooTableSummary? _currentTable;
  String? _activeReconnectTableId;

  @override
  void initState() {
    super.initState();
    _bindSocket();
  }

  void _bindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) {
      setState(() => _isConnecting = false);
      return;
    }

    socket.off('jackaroo:lobby_state');
    socket.off('jackaroo:tables_updated');
    socket.off('jackaroo:table_state');
    socket.off('jackaroo:game_started');
    socket.off('jackaroo:error');

    socket.on('jackaroo:lobby_state', _onLobbyState);
    socket.on('jackaroo:tables_updated', _onTablesUpdated);
    socket.on('jackaroo:table_state', _onTableState);
    socket.on('jackaroo:game_started', _onGameStarted);
    socket.on('jackaroo:error', _onError);

    socket.emit('jackaroo:join_lobby');

    // If launched from a Voice Room, automatically join or open that VR's shared table!
    if (widget.voiceRoomId != null && widget.voiceRoomId!.isNotEmpty) {
      socket.emit('jackaroo:create_table', {
        'stake': 0,
        'voiceRoomId': widget.voiceRoomId,
        'voiceRoomTitle': widget.voiceRoomTitle,
      });
    }
  }

  void _unbindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('jackaroo:lobby_state', _onLobbyState);
    socket.off('jackaroo:tables_updated', _onTablesUpdated);
    socket.off('jackaroo:table_state', _onTableState);
    socket.off('jackaroo:game_started', _onGameStarted);
    socket.off('jackaroo:error', _onError);
    socket.emit('jackaroo:leave_lobby');
  }

  @override
  void dispose() {
    if (!_launchedGame && _currentTable != null && _currentTable!.status == 'waiting') {
      FeedService.getSocket()?.emit('jackaroo:leave_table', {
        'tableId': _currentTable!.tableId,
      });
    }
    _unbindSocket();
    super.dispose();
  }

  void _onLobbyState(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    final rawTables = (data['tables'] as List<dynamic>? ?? []);
    final stats = data['stats'] is Map
        ? Map<String, dynamic>.from(data['stats'] as Map)
        : const <String, dynamic>{};
    setState(() {
      _isConnecting = false;
      _coinsBalance = (data['coinsBalance'] as num?)?.toDouble() ?? 0;
      _wins = (stats['wins'] as num?)?.toInt() ?? 0;
      _gamesPlayed = (stats['gamesPlayed'] as num?)?.toInt() ?? 0;
      _activeReconnectTableId = data['activeTableId']?.toString();
      _openTables = rawTables
          .whereType<Map>()
          .map((m) => JackarooTableSummary.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    });
  }

  void _onTablesUpdated(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final rawTables = (raw['tables'] as List<dynamic>? ?? []);
    setState(() {
      _openTables = rawTables
          .whereType<Map>()
          .map((m) => JackarooTableSummary.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    });
  }

  void _onTableState(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    if (data['table'] is! Map) return;
    final table = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(data['table'] as Map),
    );
    final stateRaw = data['state'];
    if (table.status == 'playing' && stateRaw is Map) {
      final remoteState = JackarooRemoteState.fromJson(
        Map<String, dynamic>.from(stateRaw),
      );
      _openLiveGame(table, remoteState);
      return;
    }
    setState(() {
      _isConnecting = false;
      _currentTable = table;
    });
  }

  void _onGameStarted(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final data = Map<String, dynamic>.from(raw);
    if (data['table'] is! Map || data['state'] is! Map) return;
    final table = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(data['table'] as Map),
    );
    final remoteState = JackarooRemoteState.fromJson(
      Map<String, dynamic>.from(data['state'] as Map),
    );
    _openLiveGame(table, remoteState);
  }

  void _onError(dynamic raw) {
    if (!mounted) return;
    final msg = (raw is Map ? raw['message']?.toString() : null) ??
        'Jackaroo connection error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openLiveGame(
    JackarooTableSummary table,
    JackarooRemoteState initialState,
  ) {
    if (_launchedGame) return;
    _launchedGame = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context)
        .push(
      MaterialPageRoute(
        builder: (_) => JackarooGameScreen(
          user: widget.user,
          voiceRoomTitle: table.voiceRoomTitle ?? widget.voiceRoomTitle,
          multiplayerTable: table,
          initialRemoteState: initialState,
        ),
      ),
    )
        .then((_) {
      if (!mounted) return;
      _launchedGame = false;
      _currentTable = null;
      _bindSocket();
    });
  }

  void _openSoloOffline() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => JackarooGameScreen(
          user: widget.user,
          voiceRoomTitle: widget.voiceRoomTitle,
          voiceRoomPeers: widget.voiceRoomPeers,
        ),
      ),
    );
  }

  void _emitQuickMatch() {
    HapticFeedback.lightImpact();
    FeedService.getSocket()?.emit('jackaroo:quick_match', {
      'stake': _selectedStake,
    });
  }

  void _emitCreateTable() {
    HapticFeedback.lightImpact();
    FeedService.getSocket()?.emit('jackaroo:create_table', {
      'stake': _selectedStake,
      if (widget.voiceRoomId != null) 'voiceRoomId': widget.voiceRoomId,
      if (widget.voiceRoomTitle != null) 'voiceRoomTitle': widget.voiceRoomTitle,
    });
  }

  void _emitJoinTable(String tableId) {
    HapticFeedback.lightImpact();
    FeedService.getSocket()?.emit('jackaroo:join_table', {'tableId': tableId});
  }

  void _emitSwitchSeat(int seatIdx) {
    if (_currentTable == null) return;
    HapticFeedback.selectionClick();
    FeedService.getSocket()?.emit('jackaroo:switch_seat', {
      'tableId': _currentTable!.tableId,
      'seatIndex': seatIdx,
    });
  }

  void _emitStartMatch() {
    if (_currentTable == null) return;
    HapticFeedback.mediumImpact();
    FeedService.getSocket()?.emit('jackaroo:start_game', {
      'tableId': _currentTable!.tableId,
      'fillWithBots': true,
    });
  }

  void _leaveWaitingTable() {
    if (_currentTable == null) return;
    FeedService.getSocket()?.emit('jackaroo:leave_table', {
      'tableId': _currentTable!.tableId,
    });
    setState(() => _currentTable = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0E1118),
      body: SafeArea(
        child: _currentTable != null
            ? _buildWaitingTableView(_currentTable!)
            : _buildLobbyHomeView(),
      ),
    );
  }

  Widget _buildLobbyHomeView() {
    return Column(
      children: [
        // Top Header
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: Colors.white, size: 20),
              ),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.6)),
                ),
                clipBehavior: Clip.antiAlias,
                child: CachedNetworkImage(
                  imageUrl: JackarooAssets.iconUrl,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const Icon(Icons.casino_rounded,
                      color: Color(0xFFF59E0B)),
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'JACKAROO 2v2',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      'Live Multiplayer Lounge',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              // Wallet Coins Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2433),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.monetization_on_rounded,
                        color: Color(0xFFFACC15), size: 15),
                    const SizedBox(width: 4),
                    Text(
                      _coinsBalance.toStringAsFixed(0),
                      style: const TextStyle(
                        color: Color(0xFFFDE68A),
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              FeedService.getSocket()?.emit('jackaroo:join_lobby');
              await Future.delayed(const Duration(milliseconds: 300));
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
              children: [
                // Active Reconnect Banner
                if (_activeReconnectTableId != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1E3A8A), Color(0xFF312E81)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFF38BDF8)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.play_circle_fill_rounded,
                            color: Color(0xFF7DD3FC), size: 30),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Active Match in Progress',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                'Table $_activeReconnectTableId • Tap to resume',
                                style: const TextStyle(
                                  color: Color(0xFFBAE6FD),
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () =>
                              _emitJoinTable(_activeReconnectTableId!),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF38BDF8),
                            foregroundColor: const Color(0xFF0F172A),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Resume',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                  ),

                // Stats & Stakes Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161B26),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Select Table Stake',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            '🏆 $_wins Wins • $_gamesPlayed Matches',
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _stakePill(0, 'Free Play', 'No entry fee'),
                          const SizedBox(width: 8),
                          _stakePill(50, '50 Coins', 'Win 100'),
                          const SizedBox(width: 8),
                          _stakePill(200, '200 Coins', 'Win 400'),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _emitQuickMatch,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFF59E0B),
                                foregroundColor: const Color(0xFF111827),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.flash_on_rounded, size: 19),
                              label: const Text(
                                'Quick Match',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 14),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _emitCreateTable,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(
                                    color: Color(0xFF38BDF8), width: 1.5),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.add_circle_outline_rounded,
                                  size: 18, color: Color(0xFF38BDF8)),
                              label: const Text(
                                'Create Table',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 14),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: TextButton.icon(
                          onPressed: _openSoloOffline,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF94A3B8),
                          ),
                          icon: const Icon(Icons.smart_toy_outlined, size: 16),
                          label: const Text(
                            'Practice Solo vs AI Bots (Offline)',
                            style: TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 12.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'OPEN TABLES',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      '${_openTables.length} live',
                      style: const TextStyle(
                        color: Color(0xFF34D399),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (_isConnecting)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                  )
                else if (_openTables.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        vertical: 30, horizontal: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161B26),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: const Column(
                      children: [
                        Icon(Icons.table_bar_rounded,
                            color: Color(0xFF475569), size: 40),
                        SizedBox(height: 8),
                        Text(
                          'No open tables right now',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Tap Quick Match or Create Table — you can start anytime and auto-fill empty seats with Smart Persona Bots!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  for (final t in _openTables) _buildOpenTableRow(t),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _stakePill(int stake, String label, String sub) {
    final active = _selectedStake == stake;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _selectedStake = stake);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFFF59E0B).withValues(alpha: 0.2)
                : const Color(0xFF0E1118),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? const Color(0xFFF59E0B)
                  : Colors.white.withValues(alpha: 0.1),
              width: active ? 1.8 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: active ? const Color(0xFFFDE68A) : Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOpenTableRow(JackarooTableSummary t) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF161B26),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        t.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (t.voiceRoomTitle != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'VR',
                          style: TextStyle(
                            color: Color(0xFF6EE7B7),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Text(
                      t.stake > 0 ? '🪙 ${t.stake} Coins' : '🆓 Free Play',
                      style: TextStyle(
                        color: t.stake > 0
                            ? const Color(0xFFFACC15)
                            : const Color(0xFF38BDF8),
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${t.occupiedCount}/4 Seated',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed:
                t.occupiedCount < 4 ? () => _emitJoinTable(t.tableId) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF38BDF8),
              foregroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Join',
                style: TextStyle(fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  Widget _buildWaitingTableView(JackarooTableSummary table) {
    final isHost = table.hostUserId.toString() == widget.user.id.toString();
    final emptyCount = table.seats.where((s) => s == null).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 14, 6),
          child: Row(
            children: [
              IconButton(
                onPressed: _leaveWaitingTable,
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: Colors.white, size: 20),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      table.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'Code: ${table.tableId} • ${table.stake > 0 ? "${table.stake} Coins (Win ${table.stake * 2})" : "Free Play"}',
                      style: const TextStyle(
                        color: Color(0xFFFDE68A),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Tap any empty seat to pick your Team!\nOpposite seats play together as Partners (2v2).',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
          ),
        ),
        const SizedBox(height: 18),

        // 2v2 Team Seat Cards
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                _buildTeamSection(
                  title: 'TEAM A • RED & GOLD',
                  color: const Color(0xFFF59E0B),
                  seats: [
                    (0, 'Red', table.seats[0]),
                    (2, 'Gold', table.seats[2]),
                  ],
                ),
                const SizedBox(height: 16),
                _buildTeamSection(
                  title: 'TEAM B • BLUE & GREEN',
                  color: const Color(0xFF38BDF8),
                  seats: [
                    (1, 'Blue', table.seats[1]),
                    (3, 'Green', table.seats[3]),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Bottom Start / Waiting Footer
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
          child: isHost
              ? SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _emitStartMatch,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: const Color(0xFF111827),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 22),
                    label: Text(
                      emptyCount > 0
                          ? 'Start Match (+$emptyCount Persona ${emptyCount == 1 ? "Bot" : "Bots"})'
                          : 'Start 4-Player Match!',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ),
                )
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161B26),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Waiting for Table Host to start...',
                    style: TextStyle(
                      color: Color(0xFF94A3B8),
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTeamSection({
    required String title,
    required Color color,
    required List<(int, String, JackarooRemoteSeat?)> seats,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF161B26),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (int i = 0; i < seats.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _buildSeatSlot(
                    seatIndex: seats[i].$1,
                    colorName: seats[i].$2,
                    seat: seats[i].$3,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSeatSlot({
    required int seatIndex,
    required String colorName,
    required JackarooRemoteSeat? seat,
  }) {
    final c = kJackarooSeatColors[seatIndex];
    final isMe = seat != null &&
        !seat.isBot &&
        seat.userId.toString() == widget.user.id.toString();

    return GestureDetector(
      onTap: seat == null ? () => _emitSwitchSeat(seatIndex) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: seat != null
              ? c.withValues(alpha: 0.16)
              : const Color(0xFF0E1118),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isMe
                ? Colors.white
                : (seat != null ? c : Colors.white.withValues(alpha: 0.12)),
            width: isMe ? 2.0 : 1.2,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.withValues(alpha: 0.28),
                border: Border.all(color: c, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: seat != null && seat.avatarUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: seat.avatarUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Icon(
                        Icons.person_rounded,
                        color: c,
                      ),
                    )
                  : Icon(
                      seat == null
                          ? Icons.add_rounded
                          : Icons.person_rounded,
                      color: seat == null ? const Color(0xFF64748B) : c,
                      size: 26,
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              seat != null ? seat.fullName : 'Empty ($colorName)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: seat != null ? Colors.white : const Color(0xFF64748B),
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              isMe
                  ? 'You'
                  : (seat == null ? 'Tap to sit' : colorName),
              style: TextStyle(
                color: isMe ? const Color(0xFFFDE68A) : const Color(0xFF94A3B8),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
