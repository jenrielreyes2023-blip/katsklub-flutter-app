import 'package:flutter/material.dart';
import 'uno_models.dart';

/// Optional lightweight peer descriptor when launching Solo UNO from a Voice Room.
class UnoPeerInfo {
  const UnoPeerInfo({
    required this.name,
    this.avatarUrl = '',
    this.avatarFrame,
  });

  final String name;
  final String avatarUrl;
  final String? avatarFrame;
}

class UnoRemoteSeat {
  const UnoRemoteSeat({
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

  factory UnoRemoteSeat.fromJson(Map<String, dynamic> j) => UnoRemoteSeat(
        seatIndex: (j['seatIndex'] as num?)?.toInt() ?? 0,
        userId: (j['userId'] as num?)?.toInt() ?? 0,
        username: j['username']?.toString() ?? 'player',
        fullName: j['fullName']?.toString() ?? 'Player',
        avatarUrl: j['avatarUrl']?.toString() ?? '',
        avatarFrame: j['avatarFrame']?.toString(),
        isBot: j['isBot'] == true,
        isConnected: j['isConnected'] != false,
      );
}

class UnoTableSummary {
  const UnoTableSummary({
    required this.tableId,
    required this.title,
    required this.mode,
    required this.maxPlayers,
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
  final String mode; // '1v1' | '4p'
  final int maxPlayers; // 2 | 4
  final int stake;
  final String status; // waiting | matching | playing | finished
  final int hostUserId;
  final int humanCount;
  final int occupiedCount;
  final List<UnoRemoteSeat?> seats;
  final String? voiceRoomId;
  final String? voiceRoomTitle;

  bool get isOneVsOne => maxPlayers == 2;
  int get winMultiplier => maxPlayers == 4 ? 4 : 2;
  int get winAmount => stake * winMultiplier;

  factory UnoTableSummary.fromJson(Map<String, dynamic> j) {
    final maxP = (j['maxPlayers'] as num?)?.toInt() == 4 ? 4 : 2;
    final rawSeats = (j['seats'] as List<dynamic>? ?? []);
    final seats = List<UnoRemoteSeat?>.generate(maxP, (i) {
      if (i < rawSeats.length && rawSeats[i] is Map) {
        return UnoRemoteSeat.fromJson(
            Map<String, dynamic>.from(rawSeats[i] as Map));
      }
      return null;
    });
    return UnoTableSummary(
      tableId: j['tableId']?.toString() ?? '',
      title: j['title']?.toString() ?? 'UNO Table',
      mode: j['mode']?.toString() ?? (maxP == 4 ? '4p' : '1v1'),
      maxPlayers: maxP,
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

class UnoRemoteState {
  const UnoRemoteState({
    required this.maxPlayers,
    required this.yourSeat,
    required this.currentPlayer,
    required this.direction,
    required this.activeColor,
    required this.pendingDrawCount,
    this.pendingDrawType,
    this.drawnCardId,
    required this.canPassAfterDraw,
    required this.unoCalled,
    this.unoVulnerableSeat,
    this.winnerSeat,
    required this.winnerPoints,
    required this.turnNumber,
    required this.drawPileCount,
    required this.discardPileCount,
    this.topDiscard,
    required this.recentDiscards,
    this.lastPlayedCard,
    this.lastPlayedBy,
    required this.lastActionSummary,
    required this.handCounts,
    required this.yourHand,
    required this.playableCardIds,
    this.turnDeadlineMs,
  });

  final int maxPlayers;
  final int yourSeat;
  final int currentPlayer;
  final int direction;
  final UnoColor activeColor;
  final int pendingDrawCount;
  final UnoCardType? pendingDrawType;
  final int? drawnCardId;
  final bool canPassAfterDraw;
  final List<bool> unoCalled;
  final int? unoVulnerableSeat;
  final int? winnerSeat;
  final int winnerPoints;
  final int turnNumber;
  final int drawPileCount;
  final int discardPileCount;
  final UnoCard? topDiscard;
  final List<UnoCard> recentDiscards;
  final UnoCard? lastPlayedCard;
  final int? lastPlayedBy;
  final String lastActionSummary;
  final List<int> handCounts;
  final List<UnoCard> yourHand;
  final Set<int> playableCardIds;
  final int? turnDeadlineMs;

  factory UnoRemoteState.fromJson(Map<String, dynamic> j) {
    final maxP = (j['maxPlayers'] as num?)?.toInt() == 4 ? 4 : 2;
    final rawDiscards = (j['recentDiscards'] as List<dynamic>? ?? []);
    final rawHand = (j['yourHand'] as List<dynamic>? ?? []);
    final rawPlayable = (j['playableCardIds'] as List<dynamic>? ?? []);
    final rawCounts = (j['handCounts'] as List<dynamic>? ?? []);
    final rawUno = (j['unoCalled'] as List<dynamic>? ?? []);

    return UnoRemoteState(
      maxPlayers: maxP,
      yourSeat: (j['yourSeat'] as num?)?.toInt() ?? 0,
      currentPlayer: (j['currentPlayer'] as num?)?.toInt() ?? 0,
      direction: (j['direction'] as num?)?.toInt() == -1 ? -1 : 1,
      activeColor: parseUnoColor(j['activeColor']?.toString()),
      pendingDrawCount: (j['pendingDrawCount'] as num?)?.toInt() ?? 0,
      pendingDrawType: j['pendingDrawType'] != null
          ? parseUnoCardType(j['pendingDrawType']?.toString())
          : null,
      drawnCardId: (j['drawnCardId'] as num?)?.toInt(),
      canPassAfterDraw: j['canPassAfterDraw'] == true,
      unoCalled: List<bool>.generate(
        maxP,
        (i) => i < rawUno.length && rawUno[i] == true,
      ),
      unoVulnerableSeat: (j['unoVulnerableSeat'] as num?)?.toInt(),
      winnerSeat: (j['winnerSeat'] as num?)?.toInt(),
      winnerPoints: (j['winnerPoints'] as num?)?.toInt() ?? 0,
      turnNumber: (j['turnNumber'] as num?)?.toInt() ?? 0,
      drawPileCount: (j['drawPileCount'] as num?)?.toInt() ?? 0,
      discardPileCount: (j['discardPileCount'] as num?)?.toInt() ?? 0,
      topDiscard: j['topDiscard'] is Map
          ? UnoCard.fromJson(Map<String, dynamic>.from(j['topDiscard'] as Map))
          : null,
      recentDiscards: rawDiscards
          .whereType<Map>()
          .map((m) => UnoCard.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      lastPlayedCard: j['lastPlayedCard'] is Map
          ? UnoCard.fromJson(
              Map<String, dynamic>.from(j['lastPlayedCard'] as Map))
          : null,
      lastPlayedBy: (j['lastPlayedBy'] as num?)?.toInt(),
      lastActionSummary: j['lastActionSummary']?.toString() ?? '',
      handCounts: List<int>.generate(
        maxP,
        (i) => i < rawCounts.length ? (rawCounts[i] as num?)?.toInt() ?? 0 : 0,
      ),
      yourHand: rawHand
          .whereType<Map>()
          .map((m) => UnoCard.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      playableCardIds: rawPlayable.map((e) => (e as num).toInt()).toSet(),
      turnDeadlineMs: (j['turnDeadlineMs'] as num?)?.toInt(),
    );
  }
}

const List<Color> kUnoSeatAccents = [
  Color(0xFFF5B237), // Seat 0 - Gold
  Color(0xFF38BDF8), // Seat 1 - Sky Blue
  Color(0xFF34D399), // Seat 2 - Emerald
  Color(0xFFF472B6), // Seat 3 - Rose
];

List<UnoSeatProfile> buildUnoSeatProfilesFromRemote(
  UnoTableSummary table,
  String? myUserId,
) {
  return List<UnoSeatProfile>.generate(table.maxPlayers, (i) {
    final s = i < table.seats.length ? table.seats[i] : null;
    if (s == null) {
      return UnoSeatProfile(
        seatIndex: i,
        name: 'Player ${i + 1}',
        avatarUrl: '',
        isBot: true,
        accentColor: kUnoSeatAccents[i % kUnoSeatAccents.length],
      );
    }
    final isMe = !s.isBot && myUserId != null && s.userId.toString() == myUserId;
    return UnoSeatProfile(
      seatIndex: i,
      name: isMe ? 'You' : s.fullName,
      avatarUrl: s.avatarUrl,
      avatarFrame: s.avatarFrame,
      isHuman: isMe,
      isBot: s.isBot,
      isConnected: s.isConnected,
      accentColor: kUnoSeatAccents[i % kUnoSeatAccents.length],
    );
  });
}
