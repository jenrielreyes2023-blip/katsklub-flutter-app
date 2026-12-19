import 'package:flutter/material.dart';
import 'jackaroo_models.dart';

/// Seat metadata inside a live Socket.IO Jackaroo multiplayer table.
class JackarooRemoteSeat {
  const JackarooRemoteSeat({
    required this.seatIndex,
    required this.userId,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
    this.avatarFrame,
    required this.isBot,
    required this.isConnected,
  });

  final int seatIndex;
  final int userId;
  final String username;
  final String fullName;
  final String avatarUrl;
  final String? avatarFrame;
  final bool isBot;
  final bool isConnected;

  factory JackarooRemoteSeat.fromJson(Map<String, dynamic> j) =>
      JackarooRemoteSeat(
        seatIndex: (j['seatIndex'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        username: j['username']?.toString() ?? '',
        fullName: j['fullName']?.toString() ?? 'Player',
        avatarUrl: j['avatarUrl']?.toString() ?? '',
        avatarFrame: j['avatarFrame']?.toString(),
        isBot: j['isBot'] == true,
        isConnected: j['isConnected'] != false,
      );
}

/// Summary of an open or active Jackaroo multiplayer table.
class JackarooTableSummary {
  const JackarooTableSummary({
    required this.tableId,
    required this.title,
    required this.stake,
    required this.status,
    required this.hostUserId,
    required this.humanCount,
    required this.occupiedCount,
    required this.seats,
    this.voiceRoomId,
    this.voiceRoomTitle,
  });

  final String tableId;
  final String title;
  final int stake;
  final String status; // 'waiting' | 'playing' | 'finished'
  final int hostUserId;
  final int humanCount;
  final int occupiedCount;
  final List<JackarooRemoteSeat?> seats;
  final String? voiceRoomId;
  final String? voiceRoomTitle;

  factory JackarooTableSummary.fromJson(Map<String, dynamic> j) {
    final rawSeats = (j['seats'] as List<dynamic>? ?? []);
    final seats = List<JackarooRemoteSeat?>.generate(4, (i) {
      if (i < rawSeats.length && rawSeats[i] is Map) {
        return JackarooRemoteSeat.fromJson(
          Map<String, dynamic>.from(rawSeats[i] as Map),
        );
      }
      return null;
    });
    return JackarooTableSummary(
      tableId: j['tableId']?.toString() ?? '',
      title: j['title']?.toString() ?? 'Jackaroo Table',
      stake: (j['stake'] as num?)?.toInt() ?? 0,
      status: j['status']?.toString() ?? 'waiting',
      hostUserId: (j['hostUserId'] as num?)?.toInt() ?? 0,
      humanCount: (j['humanCount'] as num?)?.toInt() ?? 0,
      occupiedCount: (j['occupiedCount'] as num?)?.toInt() ?? 0,
      seats: seats,
      voiceRoomId: j['voiceRoomId']?.toString(),
      voiceRoomTitle: j['voiceRoomTitle']?.toString(),
    );
  }
}

/// Personalized server-authoritative game snapshot sent to a player.
class JackarooRemoteState {
  const JackarooRemoteState({
    required this.marbles,
    required this.currentPlayer,
    required this.roundStarter,
    required this.turnNumber,
    required this.mustBurnCurrentTurn,
    required this.winningTeam,
    required this.drawPileCount,
    required this.handCounts,
    required this.lastPlayedCard,
    required this.lastPlayedBy,
    required this.yourSeat,
    required this.yourHand,
    required this.legalMoves,
    this.turnDeadlineMs,
  });

  final List<JackarooMarble> marbles;
  final int currentPlayer;
  final int roundStarter;
  final int turnNumber;
  final bool mustBurnCurrentTurn;
  final int? winningTeam;
  final int drawPileCount;
  final List<int> handCounts;
  final JackarooCard? lastPlayedCard;
  final int? lastPlayedBy;
  final int yourSeat;
  final List<JackarooCard> yourHand;
  final List<JackarooMove> legalMoves;
  final int? turnDeadlineMs;

  factory JackarooRemoteState.fromJson(Map<String, dynamic> j) {
    final marbles = (j['marbles'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((m) => parseRemoteMarble(Map<String, dynamic>.from(m)))
        .toList();

    final handCountsRaw = (j['handCounts'] as List<dynamic>? ?? [0, 0, 0, 0]);
    final handCounts = List<int>.generate(
      4,
      (i) => i < handCountsRaw.length ? (handCountsRaw[i] as num).toInt() : 0,
    );

    final yourHand = (j['yourHand'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((c) => parseRemoteCard(Map<String, dynamic>.from(c)))
        .toList();

    final legalMoves = (j['legalMoves'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((mv) => parseRemoteMove(Map<String, dynamic>.from(mv)))
        .toList();

    final lastCardRaw = j['lastPlayedCard'];

    return JackarooRemoteState(
      marbles: marbles,
      currentPlayer: (j['currentPlayer'] as num?)?.toInt() ?? 0,
      roundStarter: (j['roundStarter'] as num?)?.toInt() ?? 0,
      turnNumber: (j['turnNumber'] as num?)?.toInt() ?? 0,
      mustBurnCurrentTurn: j['mustBurnCurrentTurn'] == true,
      winningTeam: (j['winningTeam'] as num?)?.toInt(),
      drawPileCount: (j['drawPileCount'] as num?)?.toInt() ?? 0,
      handCounts: handCounts,
      lastPlayedCard: lastCardRaw is Map
          ? parseRemoteCard(Map<String, dynamic>.from(lastCardRaw))
          : null,
      lastPlayedBy: (j['lastPlayedBy'] as num?)?.toInt(),
      yourSeat: (j['yourSeat'] as num?)?.toInt() ?? 0,
      yourHand: yourHand,
      legalMoves: legalMoves,
      turnDeadlineMs: (j['turnDeadlineMs'] as num?)?.toInt(),
    );
  }
}

/// Wire parsers matching `src/games/jackarooEngine.js`.
JackarooCard parseRemoteCard(Map<String, dynamic> j) {
  final suitIdx = (j['suitIndex'] as num?)?.toInt() ??
      JackarooSuit.values.indexWhere((s) => s.name == j['suit']).clamp(0, 3);
  final rankIdx = (j['rankIndex'] as num?)?.toInt() ??
      JackarooRank.values.indexWhere((r) => r.name == j['rank']).clamp(0, 12);
  return JackarooCard(
    id: (j['id'] as num?)?.toInt() ?? 0,
    suit: JackarooSuit.values[suitIdx.clamp(0, 3)],
    rank: JackarooRank.values[rankIdx.clamp(0, 12)],
  );
}

JackarooMarble parseRemoteMarble(Map<String, dynamic> j) {
  final zoneName = j['zone']?.toString() ?? 'kennel';
  final zone = zoneName == 'track'
      ? MarbleZone.track
      : (zoneName == 'home' ? MarbleZone.home : MarbleZone.kennel);
  return JackarooMarble(
    id: (j['id'] as num?)?.toInt() ?? 0,
    owner: (j['owner'] as num?)?.toInt() ?? 0,
    slotIndex: (j['slotIndex'] as num?)?.toInt() ?? 0,
    zone: zone,
    trackIndex: (j['trackIndex'] as num?)?.toInt() ?? -1,
    homeIndex: (j['homeIndex'] as num?)?.toInt() ?? -1,
    isBaseProtected: j['isBaseProtected'] == true,
  );
}

JackarooMove parseRemoteMove(Map<String, dynamic> j) {
  final typeName = j['type']?.toString() ?? 'burnCard';
  final type = JackarooMoveType.values.firstWhere(
    (t) => t.name == typeName,
    orElse: () => JackarooMoveType.burnCard,
  );
  return JackarooMove(
    type: type,
    playerIndex: (j['playerIndex'] as num?)?.toInt() ?? 0,
    card: parseRemoteCard(Map<String, dynamic>.from(j['card'] as Map)),
    marbleId: (j['marbleId'] as num?)?.toInt(),
    secondMarbleId: (j['secondMarbleId'] as num?)?.toInt(),
    steps: (j['steps'] as num?)?.toInt() ?? 0,
    secondSteps: (j['secondSteps'] as num?)?.toInt() ?? 0,
    targetTrackIndex: (j['targetTrackIndex'] as num?)?.toInt(),
    targetHomeIndex: (j['targetHomeIndex'] as num?)?.toInt(),
    secondTargetTrackIndex: (j['secondTargetTrackIndex'] as num?)?.toInt(),
    secondTargetHomeIndex: (j['secondTargetHomeIndex'] as num?)?.toInt(),
    capturedMarbleIds: (j['capturedMarbleIds'] as List<dynamic>? ?? [])
        .map((e) => (e as num).toInt())
        .toList(),
    pathTrackIndices: (j['pathTrackIndices'] as List<dynamic>? ?? [])
        .map((e) => (e as num).toInt())
        .toList(),
    secondPathTrackIndices: (j['secondPathTrackIndices'] as List<dynamic>? ?? [])
        .map((e) => (e as num).toInt())
        .toList(),
  );
}

/// Converts a move to the exact wire payload accepted by `jackaroo:play_move`.
Map<String, dynamic> encodeMoveForSocket(String tableId, JackarooMove mv) => {
      'tableId': tableId,
      'type': mv.type.name,
      'cardId': mv.card.id,
      'marbleId': mv.marbleId,
      'secondMarbleId': mv.secondMarbleId,
      'steps': mv.steps,
      'secondSteps': mv.secondSteps,
      'targetTrackIndex': mv.targetTrackIndex,
      'targetHomeIndex': mv.targetHomeIndex,
      'secondTargetTrackIndex': mv.secondTargetTrackIndex,
      'secondTargetHomeIndex': mv.secondTargetHomeIndex,
    };

/// Standard 4-seat color palette matching Team A (Red/Gold) vs Team B (Blue/Emerald).
const List<Color> kJackarooSeatColors = [
  Color(0xFFEF4444), // Seat 0: Red (Team A)
  Color(0xFF3B82F6), // Seat 1: Blue (Team B)
  Color(0xFFF59E0B), // Seat 2: Gold (Team A)
  Color(0xFF10B981), // Seat 3: Emerald (Team B)
];

const List<Color> kJackarooSeatAccents = [
  Color(0xFFFCA5A5),
  Color(0xFF93C5FD),
  Color(0xFFFDE68A),
  Color(0xFF6EE7B7),
];

List<JackarooSeatProfile> buildSeatProfilesFromRemote(
  JackarooTableSummary table,
  String? myUserId,
) {
  return List<JackarooSeatProfile>.generate(4, (i) {
    final s = table.seats[i];
    if (s == null) {
      return JackarooSeatProfile(
        seatIndex: i,
        name: 'Seat ${i + 1}',
        isHuman: false,
        color: kJackarooSeatColors[i],
        accentColor: kJackarooSeatAccents[i],
      );
    }
    return JackarooSeatProfile(
      seatIndex: i,
      name: s.fullName,
      isHuman: !s.isBot && myUserId != null && s.userId.toString() == myUserId,
      color: kJackarooSeatColors[i],
      accentColor: kJackarooSeatAccents[i],
      avatarUrl: s.avatarUrl,
      avatarFrame: s.avatarFrame,
    );
  });
}
