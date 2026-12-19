import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../games/jackaroo/jackaroo_assets.dart';
import '../games/jackaroo/jackaroo_lobby_background.dart';
import '../games/jackaroo/jackaroo_multiplayer_models.dart';
import '../models/user.dart';
import '../services/feed_service.dart';
import 'jackaroo_game_screen.dart';
import 'jackaroo_matchmaking_screen.dart';
import 'wallet_screen.dart';

enum _JackarooModeTab { twoVsTwo, oneVsOne, soloAi }

class _TierBannerConfig {
  const _TierBannerConfig({
    required this.title,
    required this.stake,
    required this.winAmount,
    required this.bannerUrl,
    required this.fallbackGradient,
    required this.pillTextColor,
  });

  final String title;
  final int stake;
  final int winAmount;
  final String bannerUrl;
  final List<Color> fallbackGradient;
  final Color pillTextColor;
}

/// Studio-polished Emerald Felt Jackaroo Lobby modeled after flagship mobile
/// Jackaroo games: player rank card, mode pills, 4 illustrated tier banners,
/// animated radar matchmaking, live Ranking leaderboard, and Custom Table room.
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
  _JackarooModeTab _selectedMode = _JackarooModeTab.twoVsTwo;
  double _coinsBalance = 0;
  int _wins = 0;
  int _gamesPlayed = 0;
  bool _launchedGame = false;

  List<JackarooTableSummary> _openTables = const [];
  JackarooTableSummary? _waitingTable;
  String? _activeReconnectTableId;
  List<Map<String, dynamic>> _leaders = const [];

  static const List<_TierBannerConfig> _tiers = [
    _TierBannerConfig(
      title: 'Practice Table',
      stake: 0,
      winAmount: 0,
      bannerUrl: JackarooAssets.bannerFreeUrl,
      fallbackGradient: [Color(0xFF2EA7F2), Color(0xFF1D82D8)],
      pillTextColor: Color(0xFF1A5E9E),
    ),
    _TierBannerConfig(
      title: 'Classic Table',
      stake: 50,
      winAmount: 100,
      bannerUrl: JackarooAssets.banner50Url,
      fallbackGradient: [Color(0xFF9A6BFF), Color(0xFF7344E6)],
      pillTextColor: Color(0xFF5B2BC4),
    ),
    _TierBannerConfig(
      title: 'High Stakes',
      stake: 200,
      winAmount: 400,
      bannerUrl: JackarooAssets.banner200Url,
      fallbackGradient: [Color(0xFFF7B733), Color(0xFFEF9318)],
      pillTextColor: Color(0xFF9A5000),
    ),
    _TierBannerConfig(
      title: 'Big Pot Table',
      stake: 500,
      winAmount: 1000,
      bannerUrl: JackarooAssets.banner500Url,
      fallbackGradient: [Color(0xFFF45D7E), Color(0xFFE23D64)],
      pillTextColor: Color(0xFFB31D46),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _bindSocket();
  }

  void _bindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;

    socket.off('jackaroo:lobby_state');
    socket.off('jackaroo:tables_updated');
    socket.off('jackaroo:table_state');
    socket.off('jackaroo:game_started');
    socket.off('jackaroo:leaderboard');
    socket.off('jackaroo:error');

    socket.on('jackaroo:lobby_state', _onLobbyState);
    socket.on('jackaroo:tables_updated', _onTablesUpdated);
    socket.on('jackaroo:table_state', _onTableState);
    socket.on('jackaroo:game_started', _onGameStarted);
    socket.on('jackaroo:leaderboard', _onLeaderboard);
    socket.on('jackaroo:error', _onError);

    socket.emit('jackaroo:join_lobby');
    socket.emit('jackaroo:get_leaderboard');
  }

  void _unbindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('jackaroo:lobby_state', _onLobbyState);
    socket.off('jackaroo:tables_updated', _onTablesUpdated);
    socket.off('jackaroo:table_state', _onTableState);
    socket.off('jackaroo:game_started', _onGameStarted);
    socket.off('jackaroo:leaderboard', _onLeaderboard);
    socket.off('jackaroo:error', _onError);
    socket.emit('jackaroo:leave_lobby');
  }

  @override
  void dispose() {
    if (!_launchedGame &&
        _waitingTable != null &&
        _waitingTable!.status == 'waiting') {
      FeedService.getSocket()?.emit('jackaroo:leave_table', {
        'tableId': _waitingTable!.tableId,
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

  void _onLeaderboard(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final list = (raw['leaders'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    setState(() => _leaders = list);
  }

  void _onTableState(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final table = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    if (table.status == 'playing' && raw['state'] is Map) {
      final state = JackarooRemoteState.fromJson(
        Map<String, dynamic>.from(raw['state'] as Map),
      );
      _openLiveGame(table, state);
      return;
    }
    setState(() => _waitingTable = table);
  }

  void _onGameStarted(dynamic raw) {
    if (!mounted || raw is! Map) return;
    if (raw['table'] is! Map || raw['state'] is! Map) return;
    final table = JackarooTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    final state = JackarooRemoteState.fromJson(
      Map<String, dynamic>.from(raw['state'] as Map),
    );
    _openLiveGame(table, state);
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
      _waitingTable = null;
      _bindSocket();
    });
  }

  void _onTapTierBanner(_TierBannerConfig tier) {
    HapticFeedback.lightImpact();

    final isSolo = _selectedMode == _JackarooModeTab.soloAi;
    if (!isSolo && tier.stake > 0 && _coinsBalance < tier.stake) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Need ${tier.stake} coins for ${tier.title} (you have ${_coinsBalance.toStringAsFixed(0)}).',
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    _unbindSocket();
    Navigator.of(context)
        .push(
      MaterialPageRoute(
        builder: (_) => JackarooMatchmakingScreen(
          user: widget.user,
          tierTitle: _tierTitleForMode(tier),
          stake: isSolo ? 0 : tier.stake,
          modeLabel: _modeBadgeLabel,
          isSoloPractice: isSolo,
          voiceRoomId: widget.voiceRoomId,
          voiceRoomTitle: widget.voiceRoomTitle,
          voiceRoomPeers: widget.voiceRoomPeers,
        ),
      ),
    )
        .then((_) {
      if (mounted) _bindSocket();
    });
  }

  String get _modeBadgeLabel {
    switch (_selectedMode) {
      case _JackarooModeTab.twoVsTwo:
        return '2 v 2';
      case _JackarooModeTab.oneVsOne:
        return '1 v 1';
      case _JackarooModeTab.soloAi:
        return 'Solo AI';
    }
  }

  String _tierTitleForMode(_TierBannerConfig tier) {
    if (_selectedMode == _JackarooModeTab.oneVsOne) {
      if (tier.stake == 0) return 'Practice Duel';
      if (tier.stake == 50) return 'Duel Table';
      if (tier.stake == 200) return 'High Duel';
      return 'Big Pot Duel';
    }
    return tier.title;
  }

  ({String name, int stars, Color color}) _computeRank() {
    if (_wins >= 30) {
      return (name: 'Master', stars: 5, color: const Color(0xFFC084FC));
    }
    if (_wins >= 15) {
      return (name: 'Gold ${_wins >= 22 ? "II" : "I"}', stars: (_wins - 15).clamp(1, 5), color: const Color(0xFFFACC15));
    }
    if (_wins >= 6) {
      return (name: 'Silver ${_wins >= 10 ? "II" : "I"}', stars: (_wins - 6).clamp(1, 5), color: const Color(0xFF94A3B8));
    }
    if (_wins >= 2) {
      return (name: 'Bronze I', stars: _wins.clamp(1, 5), color: const Color(0xFFD97706));
    }
    return (name: 'Iron I', stars: _wins.clamp(0, 5), color: const Color(0xFF9CA3AF));
  }

  int? _myWeeklyRank() {
    for (final l in _leaders) {
      if (l['userId']?.toString() == widget.user.id.toString()) {
        return (l['rank'] as num?)?.toInt();
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: JackarooEmeraldBackdrop(
        child: SafeArea(
          child: _waitingTable != null
              ? _buildWaitingTableView(_waitingTable!)
              : _buildMainLobby(),
        ),
      ),
    );
  }

  Widget _buildMainLobby() {
    final winRate =
        _gamesPlayed > 0 ? ((_wins / _gamesPlayed) * 100).round() : 0;
    final rank = _computeRank();
    final weeklyPos = _myWeeklyRank();

    return Stack(
      children: [
        Column(
          children: [
            // 1. Top Header Bar: (<) Jackaroo  ...  [🪙 82 (+)]
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 10),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.28),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: const Icon(
                        Icons.chevron_left_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Jackaroo',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                    ),
                  ),
                  if (widget.voiceRoomTitle != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF34D399).withValues(alpha: 0.5),
                        ),
                      ),
                      child: const Text(
                        'VR LIVE',
                        style: TextStyle(
                          color: Color(0xFF6EE7B7),
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  // Gold Coin Balance Pill + (+) Button
                  GestureDetector(
                    onTap: () {
                      Navigator.of(context)
                          .push(
                            MaterialPageRoute(
                              builder: (_) => WalletScreen(user: widget.user),
                            ),
                          )
                          .then((_) => FeedService.getSocket()
                              ?.emit('jackaroo:join_lobby'));
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.36),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _goldStarCoin(size: 19),
                          const SizedBox(width: 6),
                          Text(
                            _coinsBalance.toStringAsFixed(0),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 21,
                            height: 21,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [Color(0xFFFDE047), Color(0xFFF59E0B)],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.add_rounded,
                              color: Color(0xFF3F2305),
                              size: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. Scrollable Content (Player Stats Card + Mode Tabs + 4 Illustrated Banners)
            Expanded(
              child: RefreshIndicator(
                color: const Color(0xFFF5B237),
                onRefresh: () async {
                  FeedService.getSocket()?.emit('jackaroo:join_lobby');
                  FeedService.getSocket()?.emit('jackaroo:get_leaderboard');
                  await Future.delayed(const Duration(milliseconds: 300));
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 96),
                  children: [
                    // Player Stats & Rank Glass Card
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A3224).withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.09),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFFF5B237),
                                      width: 2.0,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: (widget.user.avatarUrl ?? '').isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: widget.user.avatarUrl!,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) =>
                                              _avatarInitial(),
                                        )
                                      : _avatarInitial(),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        'Total matches',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.76),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$_gamesPlayed',
                                        style: const TextStyle(
                                          color: Color(0xFFF5C963),
                                          fontSize: 22,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 30,
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                                Expanded(
                                  child: Column(
                                    children: [
                                      Text(
                                        'Win rate',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.76),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$winRate%',
                                        style: const TextStyle(
                                          color: Color(0xFFF5C963),
                                          fontSize: 22,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Bottom Rank Strip
                          InkWell(
                            onTap: _showRankingSheet,
                            child: Container(
                              padding:
                                  const EdgeInsets.fromLTRB(14, 9, 12, 9),
                              color: Colors.black.withValues(alpha: 0.24),
                              child: Row(
                                children: [
                                  Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: [
                                          Colors.white.withValues(alpha: 0.8),
                                          rank.color,
                                        ],
                                      ),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.45),
                                        width: 1.5,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.star_rounded,
                                      color: Color(0xFF1F2937),
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              rank.name,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            for (int i = 0; i < 5; i++)
                                              Icon(
                                                Icons.star_rounded,
                                                size: 13,
                                                color: i < rank.stars
                                                    ? const Color(0xFFFACC15)
                                                    : Colors.white
                                                        .withValues(alpha: 0.28),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          'This week: ${weeklyPos != null ? "#$weeklyPos" : "–"} · Ranking',
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.62),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.white.withValues(alpha: 0.65),
                                    size: 20,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Active Reconnect Pill if player left a live match
                    if (_activeReconnectTableId != null)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E3A8A).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF38BDF8)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.play_circle_fill_rounded,
                                color: Color(0xFF7DD3FC), size: 22),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Live Match $_activeReconnectTableId in progress',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () {
                                FeedService.getSocket()?.emit(
                                  'jackaroo:join_table',
                                  {'tableId': _activeReconnectTableId},
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF38BDF8),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  'Resume',
                                  style: TextStyle(
                                    color: Color(0xFF0F172A),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // 3. Mode Selector Pills: [2 v 2]  [1 v 1]  [Solo AI]
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 12),
                      child: Row(
                        children: [
                          _modeTabPill(_JackarooModeTab.twoVsTwo, '2 v 2'),
                          const SizedBox(width: 8),
                          _modeTabPill(_JackarooModeTab.oneVsOne, '1 v 1'),
                          const SizedBox(width: 8),
                          _modeTabPill(_JackarooModeTab.soloAi, 'Solo AI'),
                        ],
                      ),
                    ),

                    // 4. Four Studio-Illustrated Tier Banner Cards
                    for (final tier in _tiers) ...[
                      _buildTierBannerCard(tier),
                      const SizedBox(height: 11),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),

        // 5. Bottom-Left Floating Glossy Ranking Orb
        Positioned(
          left: 16,
          bottom: 12,
          child: _buildFloatingOrb(
            label: 'Ranking',
            icon: Icons.emoji_events_rounded,
            topColor: const Color(0xFFFFDF6B),
            bottomColor: const Color(0xFFEA940B),
            onTap: _showRankingSheet,
          ),
        ),

        // 6. Bottom-Right Floating Glossy Create/Tables Orb
        Positioned(
          right: 16,
          bottom: 12,
          child: _buildFloatingOrb(
            label: 'Create',
            icon: Icons.add_home_rounded,
            topColor: const Color(0xFF7BE882),
            bottomColor: const Color(0xFF28A745),
            badgeCount: _openTables.length,
            onTap: _showCreateOrBrowseSheet,
          ),
        ),
      ],
    );
  }

  Widget _avatarInitial() {
    final ch = (widget.user.fullName?.isNotEmpty == true
            ? widget.user.fullName![0]
            : (widget.user.username?.isNotEmpty == true
                ? widget.user.username![0]
                : 'K'))
        .toUpperCase();
    return Container(
      color: const Color(0xFF14533C),
      alignment: Alignment.center,
      child: Text(
        ch,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: 18,
        ),
      ),
    );
  }

  Widget _modeTabPill(_JackarooModeTab tab, String label) {
    final active = _selectedMode == tab;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selectedMode = tab);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFFF3BA3F)
              : Colors.black.withValues(alpha: 0.34),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active
                ? const Color(0xFFFDE68A)
                : Colors.white.withValues(alpha: 0.12),
            width: active ? 1.2 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active
                ? const Color(0xFF2D1B02)
                : Colors.white.withValues(alpha: 0.85),
            fontWeight: FontWeight.w800,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }

  Widget _buildTierBannerCard(_TierBannerConfig tier) {
    final displayTitle = _tierTitleForMode(tier);
    final isFree = tier.stake == 0 || _selectedMode == _JackarooModeTab.soloAi;

    return GestureDetector(
      onTap: () => _onTapTierBanner(tier),
      child: Container(
        height: 114,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            colors: tier.fallbackGradient,
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Full-bleed studio-illustrated R2 banner artwork
            CachedNetworkImage(
              imageUrl: tier.bannerUrl,
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              errorWidget: (_, __, ___) => const SizedBox.shrink(),
            ),
            // Subtle top glossy highlight edge
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 1.5,
              child: ColoredBox(
                color: Colors.white.withValues(alpha: 0.35),
              ),
            ),
            // Crisp Game Typography Overlay on Left Side
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Compact mode pill ("2 v 2" / "1 v 1" / "Solo AI")
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _modeBadgeLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  // Outlined bold mobile-game headline
                  _outlinedGameText(
                    displayTitle,
                    fontSize: 23,
                    strokeWidth: 3.6,
                  ),
                  const SizedBox(height: 5),
                  // Entry + Win Pill Row
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _outlinedGameText(
                        isFree ? 'Entry Free' : 'Entry',
                        fontSize: 13.5,
                        strokeWidth: 2.6,
                      ),
                      if (!isFree) ...[
                        const SizedBox(width: 5),
                        _goldStarCoin(size: 16),
                        const SizedBox(width: 3),
                        _outlinedGameText(
                          '${tier.stake}',
                          fontSize: 14,
                          strokeWidth: 2.6,
                        ),
                      ],
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          isFree ? 'No coins' : 'Win ${tier.winAmount}',
                          style: TextStyle(
                            color: tier.pillTextColor,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _outlinedGameText(
    String text, {
    required double fontSize,
    required double strokeWidth,
  }) {
    return Stack(
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            height: 1.05,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF1F162A).withValues(alpha: 0.85),
          ),
        ),
        Text(
          text,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w900,
            height: 1.05,
          ),
        ),
      ],
    );
  }

  Widget _goldStarCoin({double size = 18}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(-0.3, -0.3),
          colors: [Color(0xFFFFF59D), Color(0xFFF59E0B), Color(0xFFB45309)],
        ),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.0),
      ),
      child: Icon(
        Icons.star_rounded,
        size: size * 0.65,
        color: const Color(0xFFFFFBEB),
      ),
    );
  }

  Widget _buildFloatingOrb({
    required String label,
    required IconData icon,
    required Color topColor,
    required Color bottomColor,
    required VoidCallback onTap,
    int badgeCount = 0,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [topColor, bottomColor],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: 2.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 26),
              ),
              if (badgeCount > 0)
                Positioned(
                  right: -2,
                  top: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 5.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white, width: 1.2),
                    ),
                    child: Text(
                      '$badgeCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              shadows: [
                Shadow(
                  color: Colors.black54,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Ranking Leaderboard Sheet ----------

  void _showRankingSheet() {
    FeedService.getSocket()?.emit('jackaroo:get_leaderboard');
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0C2A1F),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.emoji_events_rounded,
                    color: Color(0xFFFACC15), size: 24),
                const SizedBox(width: 8),
                const Text(
                  'Jackaroo Weekly Ranking',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                  ),
                ),
                const Spacer(),
                Text(
                  'Top ${_leaders.length}',
                  style: const TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_leaders.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'No ranked matches yet this week.\nPlay a match to claim #1!',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _leaders.length,
                  separatorBuilder: (_, __) => Divider(
                    color: Colors.white.withValues(alpha: 0.08),
                    height: 1,
                  ),
                  itemBuilder: (_, i) {
                    final l = _leaders[i];
                    final rankNum = (l['rank'] as num?)?.toInt() ?? (i + 1);
                    final avatar = l['avatarUrl']?.toString() ?? '';
                    final name = l['fullName']?.toString() ?? 'Player';
                    final wins = (l['wins'] as num?)?.toInt() ?? 0;
                    final coins = (l['coinsWon'] as num?)?.toInt() ?? 0;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text(
                              '#$rankNum',
                              style: TextStyle(
                                color: rankNum <= 3
                                    ? const Color(0xFFFACC15)
                                    : const Color(0xFF94A3B8),
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: const Color(0xFF14533C),
                            backgroundImage: avatar.isNotEmpty
                                ? CachedNetworkImageProvider(avatar)
                                : null,
                            child: avatar.isEmpty
                                ? Text(name[0].toUpperCase(),
                                    style: const TextStyle(color: Colors.white))
                                : null,
                          ),
                        ],
                      ),
                      title: Text(
                        name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        '$wins wins • 🪙 $coins won',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 11.5,
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---------- Create Custom Table / Browse Open Tables Sheet ----------

  void _showCreateOrBrowseSheet() {
    int chosenStake = 0;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF0C2A1F),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Create Private / Open Table',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final s in [0, 50, 200, 500])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: GestureDetector(
                          onTap: () => setSheetState(() => chosenStake = s),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: chosenStake == s
                                  ? const Color(0xFFF5B237)
                                  : Colors.black.withValues(alpha: 0.30),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: chosenStake == s
                                    ? const Color(0xFFFDE68A)
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              s == 0 ? 'Free' : '🪙 $s',
                              style: TextStyle(
                                color: chosenStake == s
                                    ? const Color(0xFF2D1B02)
                                    : Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    FeedService.getSocket()?.emit('jackaroo:create_table', {
                      'stake': chosenStake,
                      if (widget.voiceRoomId != null)
                        'voiceRoomId': widget.voiceRoomId,
                      if (widget.voiceRoomTitle != null)
                        'voiceRoomTitle': widget.voiceRoomTitle,
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF28A745),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.add_home_rounded, size: 19),
                  label: const Text(
                    'Create 2v2 Table',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ),
              ),
              if (_openTables.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  'JOIN OPEN TABLES (${_openTables.length})',
                  style: const TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _openTables.length,
                    itemBuilder: (_, i) {
                      final t = _openTables[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.title,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    '${t.stake > 0 ? "🪙 ${t.stake}" : "Free"} • ${t.occupiedCount}/4 seated',
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              onPressed: t.occupiedCount < 4
                                  ? () {
                                      Navigator.pop(ctx);
                                      FeedService.getSocket()?.emit(
                                        'jackaroo:join_table',
                                        {'tableId': t.tableId},
                                      );
                                    }
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFF5B237),
                                foregroundColor: const Color(0xFF2D1B02),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                              child: const Text('Join',
                                  style: TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---------- Custom Waiting Table Seat Picker (when user tapped Create) ----------

  Widget _buildWaitingTableView(JackarooTableSummary table) {
    final isHost = table.hostUserId.toString() == widget.user.id.toString();
    final emptyCount = table.seats.where((s) => s == null).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 6),
          child: Row(
            children: [
              IconButton(
                onPressed: () {
                  FeedService.getSocket()?.emit('jackaroo:leave_table', {
                    'tableId': table.tableId,
                  });
                  setState(() => _waitingTable = null);
                },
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
                      'Code: ${table.tableId} • ${table.stake > 0 ? "🪙 ${table.stake} (Win ${table.stake * 2})" : "Free Play"}',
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
        const SizedBox(height: 10),
        const Text(
          'Tap any empty seat to choose your Team (2v2)',
          style: TextStyle(color: Color(0xFFA7F3D0), fontSize: 12.5),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                _buildTeamCard(
                  'TEAM A • RED & GOLD',
                  const Color(0xFFF5B237),
                  [(0, 'Red', table.seats[0]), (2, 'Gold', table.seats[2])],
                  table.tableId,
                ),
                const SizedBox(height: 14),
                _buildTeamCard(
                  'TEAM B • BLUE & GREEN',
                  const Color(0xFF38BDF8),
                  [(1, 'Blue', table.seats[1]), (3, 'Green', table.seats[3])],
                  table.tableId,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
          child: isHost
              ? SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      FeedService.getSocket()?.emit('jackaroo:start_game', {
                        'tableId': table.tableId,
                        'fillWithBots': true,
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF5B237),
                      foregroundColor: const Color(0xFF2D1B02),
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
                          fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                  ),
                )
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Waiting for Table Host to start...',
                    style: TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTeamCard(
    String title,
    Color color,
    List<(int, String, JackarooRemoteSeat?)> seats,
    String tableId,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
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
                  child: _buildWaitingSeat(
                    seatIndex: seats[i].$1,
                    label: seats[i].$2,
                    seat: seats[i].$3,
                    tableId: tableId,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWaitingSeat({
    required int seatIndex,
    required String label,
    required JackarooRemoteSeat? seat,
    required String tableId,
  }) {
    final c = kJackarooSeatColors[seatIndex];
    final isMe = seat != null &&
        !seat.isBot &&
        seat.userId.toString() == widget.user.id.toString();

    return GestureDetector(
      onTap: seat == null
          ? () {
              HapticFeedback.selectionClick();
              FeedService.getSocket()?.emit('jackaroo:switch_seat', {
                'tableId': tableId,
                'seatIndex': seatIndex,
              });
            }
          : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: seat != null
              ? c.withValues(alpha: 0.18)
              : Colors.black.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isMe
                ? Colors.white
                : (seat != null ? c : Colors.white.withValues(alpha: 0.15)),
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
                      errorWidget: (_, __, ___) =>
                          Icon(Icons.person_rounded, color: c),
                    )
                  : Icon(
                      seat == null ? Icons.add_rounded : Icons.person_rounded,
                      color: seat == null ? Colors.white54 : c,
                      size: 26,
                    ),
            ),
            const SizedBox(height: 8),
            Text(
              seat != null ? seat.fullName : 'Empty ($label)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: seat != null ? Colors.white : Colors.white60,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              isMe ? 'You' : (seat == null ? 'Tap to sit' : label),
              style: TextStyle(
                color: isMe ? const Color(0xFFFDE68A) : Colors.white60,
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
