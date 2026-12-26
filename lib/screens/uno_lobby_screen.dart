import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../games/uno/uno_assets.dart';
import '../games/uno/uno_lobby_background.dart';
import '../games/uno/uno_multiplayer_models.dart';
import '../models/user.dart';
import '../services/feed_service.dart';
import 'uno_game_screen.dart';
import 'uno_matchmaking_screen.dart';
import 'wallet_screen.dart';

enum _UnoModeTab { oneVsOne, fourPlayers, soloAi }

class _UnoTierBannerConfig {
  const _UnoTierBannerConfig({
    required this.title1v1,
    required this.title4p,
    required this.titleSolo,
    required this.stake,
    required this.bannerUrl,
    required this.fallbackGradient,
    required this.pillTextColor,
    required this.soloMaxPlayers,
    required this.soloSmartAi,
  });

  final String title1v1;
  final String title4p;
  final String titleSolo;
  final int stake;
  final String bannerUrl;
  final List<Color> fallbackGradient;
  final Color pillTextColor;
  final int soloMaxPlayers;
  final bool soloSmartAi;
}

/// Studio-polished Kats UNO Lobby + Pre-Match Party Room mirroring JackarooLobbyScreen.
///
/// Flow:
/// 1. Pick Mode (`1 v 1`, `4 Players`, or `Solo AI`) and tap any Tier Banner.
/// 2. Enters Pre-Match Party Room — invite friends from your KatsKlub friendlist first!
/// 3. Host presses **Start**:
///    - Full (`2/2` in 1v1 or `4/4` in 4P) -> enters live match immediately!
///    - Open seats -> enters Radar Matchmaking (merges with real players or fills Persona Bots).
class UnoLobbyScreen extends StatefulWidget {
  const UnoLobbyScreen({
    required this.user,
    this.voiceRoomId,
    this.voiceRoomTitle,
    this.voiceRoomPeers = const [],
    this.acceptInviteTableId,
    this.acceptInvitePreferredSeat,
    super.key,
  });

  final User user;
  final String? voiceRoomId;
  final String? voiceRoomTitle;
  final List<UnoPeerInfo> voiceRoomPeers;
  final String? acceptInviteTableId;
  final int? acceptInvitePreferredSeat;

  @override
  State<UnoLobbyScreen> createState() => _UnoLobbyScreenState();
}

class _UnoLobbyScreenState extends State<UnoLobbyScreen> {
  _UnoModeTab _selectedMode = _UnoModeTab.oneVsOne;
  double _coinsBalance = 0;
  int _wins = 0;
  int _gamesPlayed = 0;
  bool _launchedChild = false;

  List<UnoTableSummary> _openTables = const [];
  UnoTableSummary? _waitingTable;
  String? _activeReconnectTableId;
  List<Map<String, dynamic>> _leaders = const [];

  List<Map<String, dynamic>> _friends = const [];
  bool _loadingFriends = false;
  final Set<int> _invitedUserIds = {};
  StateSetter? _inviteSheetSetState;

  static const List<_UnoTierBannerConfig> _tiers = [
    _UnoTierBannerConfig(
      title1v1: 'Practice Duel',
      title4p: 'Practice Table',
      titleSolo: '1v1 Casual AI',
      stake: 0,
      bannerUrl: UnoAssets.bannerFreeUrl,
      fallbackGradient: [Color(0xFF2EA7F2), Color(0xFF1D82D8)],
      pillTextColor: Color(0xFF1A5E9E),
      soloMaxPlayers: 2,
      soloSmartAi: false,
    ),
    _UnoTierBannerConfig(
      title1v1: 'Classic Duel',
      title4p: 'Classic Table',
      titleSolo: '1v1 Smart AI',
      stake: 50,
      bannerUrl: UnoAssets.banner50Url,
      fallbackGradient: [Color(0xFF9A6BFF), Color(0xFF7344E6)],
      pillTextColor: Color(0xFF5B2BC4),
      soloMaxPlayers: 2,
      soloSmartAi: true,
    ),
    _UnoTierBannerConfig(
      title1v1: 'High Stakes Duel',
      title4p: 'High Stakes',
      titleSolo: '4P Casual AI',
      stake: 200,
      bannerUrl: UnoAssets.banner200Url,
      fallbackGradient: [Color(0xFFF7B733), Color(0xFFEF9318)],
      pillTextColor: Color(0xFF9A5000),
      soloMaxPlayers: 4,
      soloSmartAi: false,
    ),
    _UnoTierBannerConfig(
      title1v1: 'Big Pot Duel',
      title4p: 'Big Pot Table',
      titleSolo: '4P Master AI',
      stake: 500,
      bannerUrl: UnoAssets.banner500Url,
      fallbackGradient: [Color(0xFFF45D7E), Color(0xFFE23D64)],
      pillTextColor: Color(0xFFB31D46),
      soloMaxPlayers: 4,
      soloSmartAi: true,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _bindSocket();

    if (widget.acceptInviteTableId != null &&
        widget.acceptInviteTableId!.isNotEmpty) {
      FeedService.getSocket()?.emit('uno:respond_invite', {
        'tableId': widget.acceptInviteTableId,
        'accept': true,
        if (widget.acceptInvitePreferredSeat != null)
          'preferredSeat': widget.acceptInvitePreferredSeat,
      });
    }
  }

  void _bindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;

    socket.off('uno:lobby_state');
    socket.off('uno:tables_updated');
    socket.off('uno:table_state');
    socket.off('uno:matching_started');
    socket.off('uno:game_started');
    socket.off('uno:leaderboard');
    socket.off('uno:friends_list');
    socket.off('uno:invite_sent');
    socket.off('uno:invite_declined');
    socket.off('uno:error');

    socket.on('uno:lobby_state', _onLobbyState);
    socket.on('uno:tables_updated', _onTablesUpdated);
    socket.on('uno:table_state', _onTableState);
    socket.on('uno:matching_started', _onMatchingStarted);
    socket.on('uno:game_started', _onGameStarted);
    socket.on('uno:leaderboard', _onLeaderboard);
    socket.on('uno:friends_list', _onFriendsList);
    socket.on('uno:invite_sent', _onInviteSent);
    socket.on('uno:invite_declined', _onInviteDeclined);
    socket.on('uno:error', _onError);

    socket.emit('uno:join_lobby');
    socket.emit('uno:get_leaderboard');
  }

  void _unbindSocket() {
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('uno:lobby_state', _onLobbyState);
    socket.off('uno:tables_updated', _onTablesUpdated);
    socket.off('uno:table_state', _onTableState);
    socket.off('uno:matching_started', _onMatchingStarted);
    socket.off('uno:game_started', _onGameStarted);
    socket.off('uno:leaderboard', _onLeaderboard);
    socket.off('uno:friends_list', _onFriendsList);
    socket.off('uno:invite_sent', _onInviteSent);
    socket.off('uno:invite_declined', _onInviteDeclined);
    socket.off('uno:error', _onError);
    socket.emit('uno:leave_lobby');
  }

  @override
  void dispose() {
    if (!_launchedChild &&
        _waitingTable != null &&
        _waitingTable!.status == 'waiting') {
      FeedService.getSocket()?.emit('uno:leave_table', {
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
          .map((m) => UnoTableSummary.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    });
  }

  void _onTablesUpdated(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final rawTables = (raw['tables'] as List<dynamic>? ?? []);
    setState(() {
      _openTables = rawTables
          .whereType<Map>()
          .map((m) => UnoTableSummary.fromJson(Map<String, dynamic>.from(m)))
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

  void _onFriendsList(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final list = (raw['friends'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    _friends = list;
    _loadingFriends = false;
    _inviteSheetSetState?.call(() {});
    if (mounted) setState(() {});
  }

  void _onInviteSent(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final targetId = (raw['targetUserId'] as num?)?.toInt();
    final targetName = raw['targetName']?.toString() ?? 'Friend';
    final status = raw['status']?.toString() ?? 'sent';
    if (targetId != null) {
      _invitedUserIds.add(targetId);
      _inviteSheetSetState?.call(() {});
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          status == 'joined'
              ? '$targetName joined your UNO table!'
              : 'UNO invite sent to $targetName!',
        ),
        backgroundColor: const Color(0xFF15803D),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _onInviteDeclined(dynamic raw) {
    if (!mounted || raw is! Map) return;
    final byName = raw['byName']?.toString() ?? 'Friend';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$byName declined the UNO invite'),
        backgroundColor: const Color(0xFF475569),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _onTableState(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final table = UnoTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    if (table.status == 'playing' && raw['state'] is Map) {
      final state = UnoRemoteState.fromJson(
        Map<String, dynamic>.from(raw['state'] as Map),
      );
      _openLiveGame(table, state);
      return;
    }
    if (table.status == 'matching') {
      _openMatchmakingRadar(table);
      return;
    }
    setState(() => _waitingTable = table);
  }

  void _onMatchingStarted(dynamic raw) {
    if (!mounted || raw is! Map || raw['table'] is! Map) return;
    final table = UnoTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    _openMatchmakingRadar(table);
  }

  void _onGameStarted(dynamic raw) {
    if (!mounted || raw is! Map) return;
    if (raw['table'] is! Map || raw['state'] is! Map) return;
    final table = UnoTableSummary.fromJson(
      Map<String, dynamic>.from(raw['table'] as Map),
    );
    final state = UnoRemoteState.fromJson(
      Map<String, dynamic>.from(raw['state'] as Map),
    );
    _openLiveGame(table, state);
  }

  void _onError(dynamic raw) {
    if (!mounted) return;
    final msg = (raw is Map ? raw['message']?.toString() : null) ??
        'UNO connection error';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFFDC2626),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openMatchmakingRadar(UnoTableSummary table) {
    if (_launchedChild) return;
    _launchedChild = true;
    HapticFeedback.mediumImpact();
    _unbindSocket();

    Navigator.of(context)
        .push<UnoTableSummary?>(
      MaterialPageRoute(
        builder: (_) => UnoMatchmakingScreen(
          user: widget.user,
          tierTitle: table.title,
          stake: table.stake,
          modeLabel: table.isOneVsOne ? '1 v 1' : '4 Players',
          maxPlayers: table.maxPlayers,
          initialTable: table,
          voiceRoomTitle: table.voiceRoomTitle ?? widget.voiceRoomTitle,
          voiceRoomPeers: widget.voiceRoomPeers,
        ),
      ),
    )
        .then((returnedTable) {
      if (!mounted) return;
      _launchedChild = false;
      if (returnedTable != null && returnedTable.status == 'waiting') {
        setState(() => _waitingTable = returnedTable);
      } else if (_waitingTable != null && _waitingTable!.status == 'matching') {
        setState(() => _waitingTable = null);
      }
      _bindSocket();
    });
  }

  void _openLiveGame(UnoTableSummary table, UnoRemoteState initialState) {
    if (_launchedChild) return;
    _launchedChild = true;
    HapticFeedback.mediumImpact();
    _unbindSocket();
    Navigator.of(context)
        .push(
      MaterialPageRoute(
        builder: (_) => UnoGameScreen(
          user: widget.user,
          voiceRoomTitle: table.voiceRoomTitle ?? widget.voiceRoomTitle,
          multiplayerTable: table,
          initialRemoteState: initialState,
        ),
      ),
    )
        .then((_) {
      if (!mounted) return;
      _launchedChild = false;
      _waitingTable = null;
      _invitedUserIds.clear();
      _bindSocket();
    });
  }

  void _onTapTierBanner(_UnoTierBannerConfig tier) {
    HapticFeedback.lightImpact();

    if (_selectedMode == _UnoModeTab.soloAi) {
      _launchedChild = true;
      _unbindSocket();
      Navigator.of(context)
          .push(
        MaterialPageRoute(
          builder: (_) => UnoMatchmakingScreen(
            user: widget.user,
            tierTitle: tier.titleSolo,
            stake: 0,
            modeLabel: tier.soloMaxPlayers == 4 ? 'Solo 4P AI' : 'Solo 1v1 AI',
            maxPlayers: tier.soloMaxPlayers,
            isSoloPractice: true,
            soloSmartAi: tier.soloSmartAi,
            voiceRoomTitle: widget.voiceRoomTitle,
            voiceRoomPeers: widget.voiceRoomPeers,
          ),
        ),
      )
          .then((_) {
        if (!mounted) return;
        _launchedChild = false;
        _bindSocket();
      });
      return;
    }

    if (tier.stake > 0 && _coinsBalance < tier.stake) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Need ${tier.stake} coins for ${_tierTitleForMode(tier)} (you have ${_coinsBalance.toStringAsFixed(0)}).',
          ),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    _invitedUserIds.clear();
    final modeKey = _selectedMode == _UnoModeTab.fourPlayers ? '4p' : '1v1';
    FeedService.getSocket()?.emit('uno:create_table', {
      'mode': modeKey,
      'stake': tier.stake,
      'title': _tierTitleForMode(tier),
      if (widget.voiceRoomId != null) 'voiceRoomId': widget.voiceRoomId,
      if (widget.voiceRoomTitle != null) 'voiceRoomTitle': widget.voiceRoomTitle,
    });
  }

  String get _modeBadgeLabel {
    switch (_selectedMode) {
      case _UnoModeTab.oneVsOne:
        return '1 v 1';
      case _UnoModeTab.fourPlayers:
        return '4 Players';
      case _UnoModeTab.soloAi:
        return 'Solo AI';
    }
  }

  String _tierTitleForMode(_UnoTierBannerConfig tier) {
    switch (_selectedMode) {
      case _UnoModeTab.oneVsOne:
        return tier.title1v1;
      case _UnoModeTab.fourPlayers:
        return tier.title4p;
      case _UnoModeTab.soloAi:
        return tier.titleSolo;
    }
  }

  int _winAmountForMode(_UnoTierBannerConfig tier) {
    if (_selectedMode == _UnoModeTab.soloAi || tier.stake == 0) return 0;
    return tier.stake * (_selectedMode == _UnoModeTab.fourPlayers ? 4 : 2);
  }

  ({String name, int stars, Color color}) _computeRank() {
    if (_wins >= 30) {
      return (name: 'Master', stars: 5, color: const Color(0xFFC084FC));
    }
    if (_wins >= 15) {
      return (
        name: 'Gold ${_wins >= 22 ? "II" : "I"}',
        stars: (_wins - 15).clamp(1, 5),
        color: const Color(0xFFFACC15),
      );
    }
    if (_wins >= 6) {
      return (
        name: 'Silver ${_wins >= 10 ? "II" : "I"}',
        stars: (_wins - 6).clamp(1, 5),
        color: const Color(0xFF94A3B8),
      );
    }
    if (_wins >= 2) {
      return (
        name: 'Bronze I',
        stars: _wins.clamp(1, 5),
        color: const Color(0xFFD97706),
      );
    }
    return (
      name: 'Iron I',
      stars: _wins.clamp(0, 5),
      color: const Color(0xFF9CA3AF),
    );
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
      body: UnoRoyalBackdrop(
        child: SafeArea(
          child: _waitingTable != null
              ? _buildPreMatchRoomView(_waitingTable!)
              : _buildMainLobby(),
        ),
      ),
    );
  }

  // ---------- Main Royal UNO Lobby ----------

  Widget _buildMainLobby() {
    final winRate =
        _gamesPlayed > 0 ? ((_wins / _gamesPlayed) * 100).round() : 0;
    final rank = _computeRank();
    final weeklyPos = _myWeeklyRank();

    return Stack(
      children: [
        Column(
          children: [
            // Header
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
                          color: Colors.white.withValues(alpha: 0.14),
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
                    'Kats UNO',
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
                  GestureDetector(
                    onTap: () {
                      Navigator.of(context)
                          .push(
                            MaterialPageRoute(
                              builder: (_) => WalletScreen(user: widget.user),
                            ),
                          )
                          .then((_) =>
                              FeedService.getSocket()?.emit('uno:join_lobby'));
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

            Expanded(
              child: RefreshIndicator(
                color: const Color(0xFFF5B237),
                onRefresh: () async {
                  FeedService.getSocket()?.emit('uno:join_lobby');
                  FeedService.getSocket()?.emit('uno:get_leaderboard');
                  await Future.delayed(const Duration(milliseconds: 300));
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 96),
                  children: [
                    // Player Stats & Rank Glass Card
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF211036).withValues(alpha: 0.80),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10),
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
                          InkWell(
                            onTap: _showRankingSheet,
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(14, 9, 12, 9),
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
                                        color:
                                            Colors.white.withValues(alpha: 0.45),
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
                                'Live UNO Match $_activeReconnectTableId in progress',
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
                                  'uno:join_table',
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

                    // Mode Tabs: 1 v 1 (default), 4 Players, Solo AI
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 12),
                      child: Row(
                        children: [
                          _modeTabPill(_UnoModeTab.oneVsOne, '1 v 1'),
                          const SizedBox(width: 8),
                          _modeTabPill(_UnoModeTab.fourPlayers, '4 Players'),
                          const SizedBox(width: 8),
                          _modeTabPill(_UnoModeTab.soloAi, 'Solo AI'),
                        ],
                      ),
                    ),

                    // 4 Illustrated Tier Banner Cards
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

  // ---------- Pre-Match Party Room (1v1 VS or 4P Seats + Friend Invites) ----------

  Widget _buildPreMatchRoomView(UnoTableSummary table) {
    final isHost = table.hostUserId.toString() == widget.user.id.toString();
    final occupied = table.seats.where((s) => s != null).length;
    final maxP = table.maxPlayers;
    final isFull = occupied >= maxP;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 12, 6),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  FeedService.getSocket()?.emit('uno:leave_table', {
                    'tableId': table.tableId,
                  });
                  setState(() => _waitingTable = null);
                },
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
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
                        fontSize: 16.5,
                      ),
                    ),
                    Text(
                      'Room ${table.tableId} • ${table.isOneVsOne ? "1v1" : "4P"} • ${table.stake > 0 ? "🪙 ${table.stake} (Win ${table.winAmount})" : "Free Play"} • $occupied/$maxP',
                      style: const TextStyle(
                        color: Color(0xFFFDE68A),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isFull)
                GestureDetector(
                  onTap: () => _openInviteFriendsSheet(table),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF34D399), Color(0xFF059669)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.person_add_alt_1_rounded,
                            color: Colors.white, size: 15),
                        SizedBox(width: 5),
                        Text(
                          'Invite',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Text(
              isFull
                  ? 'All $maxP seats ready! Press Start to jump straight into the UNO match.'
                  : 'Invite your friends first — matching only starts when you press Start!',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFFDE68A),
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),

        Expanded(
          child: table.isOneVsOne
              ? _buildOneVsOneSeats(table, isHost)
              : _buildFourPlayerSeats(table, isHost),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
          child: Column(
            children: [
              if (!isFull)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _openInviteFriendsSheet(table),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(
                          color: Color(0xFF34D399),
                          width: 1.5,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                      icon: const Icon(Icons.group_add_rounded,
                          color: Color(0xFF6EE7B7), size: 19),
                      label: const Text(
                        'Invite from Friendlist',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),
                ),
              if (isHost)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      FeedService.getSocket()?.emit('uno:begin_match', {
                        'tableId': table.tableId,
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF5B237),
                      foregroundColor: const Color(0xFF2D1B02),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: Icon(
                      isFull ? Icons.play_arrow_rounded : Icons.radar_rounded,
                      size: 22,
                    ),
                    label: Text(
                      isFull
                          ? 'Start UNO Match! ($maxP/$maxP Ready)'
                          : 'Start & Matchmaking ($occupied/$maxP)',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Ready! Waiting for Host to press Start...',
                    style: TextStyle(
                      color: Color(0xFFFDE68A),
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOneVsOneSeats(UnoTableSummary table, bool isHost) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: const Color(0xFFF5B237).withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '1v1 HEAD-TO-HEAD DUEL',
                style: TextStyle(
                  color: Color(0xFFF5B237),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _buildWaitingSeat(
                      seatIndex: 0,
                      label: 'Seat 1',
                      seat: table.seats[0],
                      table: table,
                      isHost: isHost,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xFFEF4444), Color(0xFFF59E0B)],
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'VS',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: _buildWaitingSeat(
                      seatIndex: 1,
                      label: 'Rival',
                      seat: table.seats.length > 1 ? table.seats[1] : null,
                      table: table,
                      isHost: isHost,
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

  Widget _buildFourPlayerSeats(UnoTableSummary table, bool isHost) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.28),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFFF5B237).withValues(alpha: 0.40),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '4-PLAYER CLASSIC TABLE (WINNER TAKES POT)',
                style: TextStyle(
                  color: Color(0xFFF5B237),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildWaitingSeat(
                      seatIndex: 0,
                      label: 'Seat 1',
                      seat: table.seats[0],
                      table: table,
                      isHost: isHost,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildWaitingSeat(
                      seatIndex: 1,
                      label: 'Seat 2',
                      seat: table.seats.length > 1 ? table.seats[1] : null,
                      table: table,
                      isHost: isHost,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildWaitingSeat(
                      seatIndex: 2,
                      label: 'Seat 3',
                      seat: table.seats.length > 2 ? table.seats[2] : null,
                      table: table,
                      isHost: isHost,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildWaitingSeat(
                      seatIndex: 3,
                      label: 'Seat 4',
                      seat: table.seats.length > 3 ? table.seats[3] : null,
                      table: table,
                      isHost: isHost,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWaitingSeat({
    required int seatIndex,
    required String label,
    required UnoRemoteSeat? seat,
    required UnoTableSummary table,
    required bool isHost,
  }) {
    final c = kUnoSeatAccents[seatIndex % kUnoSeatAccents.length];
    final isMe = seat != null &&
        !seat.isBot &&
        seat.userId.toString() == widget.user.id.toString();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: seat == null
              ? () {
                  HapticFeedback.selectionClick();
                  FeedService.getSocket()?.emit('uno:switch_seat', {
                    'tableId': table.tableId,
                    'seatIndex': seatIndex,
                  });
                }
              : null,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
            decoration: BoxDecoration(
              color: seat != null
                  ? c.withValues(alpha: 0.16)
                  : Colors.black.withValues(alpha: 0.24),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isMe
                    ? Colors.white
                    : (seat != null
                        ? c
                        : Colors.white.withValues(alpha: 0.15)),
                width: isMe ? 2.0 : 1.2,
              ),
            ),
            child: Column(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.withValues(alpha: 0.25),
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
                          seat == null
                              ? Icons.person_add_rounded
                              : Icons.person_rounded,
                          color: seat == null ? Colors.white54 : c,
                          size: 25,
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
                const SizedBox(height: 5),
                if (seat == null)
                  GestureDetector(
                    onTap: () => _openInviteFriendsSheet(
                      table,
                      preferredSeat: seatIndex,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF34D399).withValues(alpha: 0.65),
                        ),
                      ),
                      child: const Text(
                        '+ Invite',
                        style: TextStyle(
                          color: Color(0xFF6EE7B7),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  )
                else
                  Text(
                    isMe
                        ? 'You'
                        : (seat.isBot ? 'Persona Bot' : 'Ready ✓'),
                    style: TextStyle(
                      color: isMe ? const Color(0xFFFDE68A) : Colors.white70,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (isHost && seat != null && seat.isBot)
          Positioned(
            right: 6,
            top: 6,
            child: GestureDetector(
              onTap: () {
                FeedService.getSocket()?.emit('uno:kick_bot', {
                  'tableId': table.tableId,
                  'seatIndex': seatIndex,
                });
              },
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close_rounded,
                    color: Colors.white70, size: 14),
              ),
            ),
          ),
      ],
    );
  }

  // ---------- Friendlist Invite Bottom Sheet ----------

  void _openInviteFriendsSheet(
    UnoTableSummary table, {
    int? preferredSeat,
  }) {
    HapticFeedback.selectionClick();
    _loadingFriends = true;
    FeedService.getSocket()?.emit('uno:get_friends');
    String query = '';

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C0F30),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          _inviteSheetSetState = setSheetState;
          final seatedIds = {
            for (final s in (_waitingTable ?? table).seats)
              if (s != null) s.userId.toString(),
          };

          final filtered = _friends.where((f) {
            if (query.trim().isEmpty) return true;
            final q = query.trim().toLowerCase();
            final name = (f['fullName'] ?? '').toString().toLowerCase();
            final uname = (f['username'] ?? '').toString().toLowerCase();
            return name.contains(q) || uname.contains(q);
          }).toList();

          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.group_add_rounded,
                        color: Color(0xFF34D399), size: 22),
                    const SizedBox(width: 8),
                    const Text(
                      'Invite Friends to UNO',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 16.5,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white60, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Search friends...',
                    hintStyle: const TextStyle(color: Colors.white54),
                    prefixIcon:
                        const Icon(Icons.search_rounded, color: Colors.white54),
                    filled: true,
                    fillColor: Colors.black.withValues(alpha: 0.28),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => setSheetState(() => query = v),
                ),
                const SizedBox(height: 12),
                if (_loadingFriends)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child:
                          CircularProgressIndicator(color: Color(0xFFF5B237)),
                    ),
                  )
                else if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 30),
                    child: Center(
                      child: Text(
                        'No friends found yet.\nFollow friends on KatsKlub to invite them here!',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => Divider(
                        color: Colors.white.withValues(alpha: 0.07),
                        height: 1,
                      ),
                      itemBuilder: (_, i) {
                        final f = filtered[i];
                        final uid = (f['userId'] as num?)?.toInt() ?? 0;
                        final name = f['fullName']?.toString() ?? 'User';
                        final uname = f['username']?.toString() ?? '';
                        final avatar = f['avatarUrl']?.toString() ?? '';
                        final isOnline = f['isOnline'] == true;
                        final isPersona = f['isPersona'] == true;
                        final alreadySeated = seatedIds.contains(uid.toString());
                        final alreadyInvited = _invitedUserIds.contains(uid);

                        return ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 2),
                          leading: Stack(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: const Color(0xFF3A1A52),
                                backgroundImage: avatar.isNotEmpty
                                    ? CachedNetworkImageProvider(avatar)
                                    : null,
                                child: avatar.isEmpty
                                    ? Text(name[0].toUpperCase(),
                                        style: const TextStyle(
                                            color: Colors.white))
                                    : null,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: isOnline
                                        ? const Color(0xFF22C55E)
                                        : const Color(0xFF64748B),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFF1C0F30),
                                      width: 1.8,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          title: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          subtitle: Text(
                            '@$uname • ${isPersona ? "Ready Bot" : (isOnline ? "Online" : "Offline")}',
                            style: TextStyle(
                              color: isOnline
                                  ? const Color(0xFF6EE7B7)
                                  : Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                          trailing: alreadySeated
                              ? const Text(
                                  'Seated ✓',
                                  style: TextStyle(
                                    color: Color(0xFFFDE68A),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                )
                              : ElevatedButton(
                                  onPressed: (!isOnline || alreadyInvited)
                                      ? null
                                      : () {
                                          HapticFeedback.lightImpact();
                                          FeedService.getSocket()?.emit(
                                            'uno:invite_friend',
                                            {
                                              'tableId': table.tableId,
                                              'targetUserId': uid,
                                              if (preferredSeat != null)
                                                'preferredSeat': preferredSeat,
                                            },
                                          );
                                          setSheetState(
                                            () => _invitedUserIds.add(uid),
                                          );
                                        },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF5B237),
                                    foregroundColor: const Color(0xFF2D1B02),
                                    disabledBackgroundColor:
                                        Colors.white.withValues(alpha: 0.12),
                                    disabledForegroundColor: Colors.white54,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 6),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: Text(
                                    alreadyInvited ? 'Invited' : 'Invite',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() => _inviteSheetSetState = null);
  }

  // ---------- Helper UI Widgets ----------

  Widget _avatarInitial() {
    final ch = (widget.user.fullName?.isNotEmpty == true
            ? widget.user.fullName![0]
            : (widget.user.username?.isNotEmpty == true
                ? widget.user.username![0]
                : 'K'))
        .toUpperCase();
    return Container(
      color: const Color(0xFF3A1A52),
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

  Widget _modeTabPill(_UnoModeTab tab, String label) {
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

  Widget _buildTierBannerCard(_UnoTierBannerConfig tier) {
    final displayTitle = _tierTitleForMode(tier);
    final isFree = tier.stake == 0 || _selectedMode == _UnoModeTab.soloAi;
    final winAmt = _winAmountForMode(tier);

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
            CachedNetworkImage(
              imageUrl: tier.bannerUrl,
              fit: BoxFit.cover,
              alignment: Alignment.centerRight,
              errorWidget: (_, __, ___) => const SizedBox.shrink(),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 1.5,
              child: ColoredBox(color: Colors.white.withValues(alpha: 0.35)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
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
                  _outlinedGameText(
                    displayTitle,
                    fontSize: 22,
                    strokeWidth: 3.6,
                  ),
                  const SizedBox(height: 5),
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
                          isFree
                              ? (_selectedMode == _UnoModeTab.soloAi
                                  ? 'Offline AI'
                                  : 'No coins')
                              : 'Win $winAmt',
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

  void _showRankingSheet() {
    FeedService.getSocket()?.emit('uno:get_leaderboard');
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C0F30),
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
                  'UNO Weekly Ranking',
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
                    color: Color(0xFFFDE68A),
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
                    'No ranked UNO matches yet this week.\nPlay a match to claim #1!',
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
                            backgroundColor: const Color(0xFF3A1A52),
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

  void _showCreateOrBrowseSheet() {
    int chosenStake = 0;
    String chosenMode =
        _selectedMode == _UnoModeTab.fourPlayers ? '4p' : '1v1';

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C0F30),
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
                'Create Private / Open UNO Table',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final entry in [('1v1', '1 v 1 Duel'), ('4p', '4 Players')])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: GestureDetector(
                          onTap: () =>
                              setSheetState(() => chosenMode = entry.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              color: chosenMode == entry.$1
                                  ? const Color(0xFFEF4444)
                                  : Colors.black.withValues(alpha: 0.30),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: chosenMode == entry.$1
                                    ? const Color(0xFFFDE68A)
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              entry.$2,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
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
                    _invitedUserIds.clear();
                    FeedService.getSocket()?.emit('uno:create_table', {
                      'mode': chosenMode,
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
                  label: Text(
                    'Create ${chosenMode == '4p' ? '4-Player' : '1v1'} UNO Table',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14),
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
                                    '${t.isOneVsOne ? "1v1" : "4P"} • ${t.stake > 0 ? "🪙 ${t.stake}" : "Free"} • ${t.occupiedCount}/${t.maxPlayers} seated',
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              onPressed: t.occupiedCount < t.maxPlayers
                                  ? () {
                                      Navigator.pop(ctx);
                                      FeedService.getSocket()?.emit(
                                        'uno:join_table',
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
                                  style:
                                      TextStyle(fontWeight: FontWeight.w900)),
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
}
