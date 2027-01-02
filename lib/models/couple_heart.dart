import 'dart:math' as math;

import 'voice_room.dart';

class CoupleHeartTier {
  final int level;
  final int minPoints;

  const CoupleHeartTier(this.level, this.minPoints);
}

/// Centralized Couple Heart evolution thresholds (`love_pts + protection_pts`).
/// Mirrors `COUPLE_HEART_THRESHOLDS` on the backend.
const List<CoupleHeartTier> kCoupleHeartThresholds = [
  CoupleHeartTier(1, 0),
  CoupleHeartTier(2, 1000),
  CoupleHeartTier(3, 5000),
  CoupleHeartTier(4, 15000),
  CoupleHeartTier(5, 50000),
  CoupleHeartTier(6, 150000),
];

const int kMinCoupleHeartLevel = 1;
const int kMaxCoupleHeartLevel = 6;

int coupleHeartLevelForPoints(int points) {
  final safePoints = points < 0 ? 0 : points;
  for (int i = kCoupleHeartThresholds.length - 1; i >= 0; i--) {
    if (safePoints >= kCoupleHeartThresholds[i].minPoints) {
      return kCoupleHeartThresholds[i].level;
    }
  }
  return kMinCoupleHeartLevel;
}

class CoupleHeartPair {
  final String slotId;
  final String pairKey;
  final int points;
  final int level;

  const CoupleHeartPair({
    required this.slotId,
    required this.pairKey,
    required this.points,
    required this.level,
  });

  String get instanceKey => '$slotId:$pairKey';

  @override
  bool operator ==(Object other) {
    return other is CoupleHeartPair &&
        other.slotId == slotId &&
        other.pairKey == pairKey &&
        other.points == points &&
        other.level == level;
  }

  @override
  int get hashCode => Object.hash(slotId, pairKey, points, level);
}

/// Returns a [CoupleHeartPair] only when both [left] and [right] are occupied,
/// active (not away/OUT), and mutually linked as active couple partners.
CoupleHeartPair? resolveCoupleHeartPair({
  required String slotId,
  required VoiceRoomUser? left,
  required VoiceRoomUser? right,
  bool leftAway = false,
  bool rightAway = false,
}) {
  if (left == null || right == null || leftAway || rightAway) return null;
  if (left.id <= 0 || right.id <= 0 || left.id == right.id) return null;
  if (left.couplePartnerId != right.id || right.couplePartnerId != left.id) {
    return null;
  }

  final points = math.max(
    0,
    math.max(left.coupleHeartPoints, right.coupleHeartPoints),
  );
  final rawLevel = math.max(left.coupleHeartLevel, right.coupleHeartLevel);
  final level = rawLevel > 0
      ? rawLevel.clamp(kMinCoupleHeartLevel, kMaxCoupleHeartLevel)
      : coupleHeartLevelForPoints(points);

  final low = math.min(left.id, right.id);
  final high = math.max(left.id, right.id);

  return CoupleHeartPair(
    slotId: slotId,
    pairKey: '${low}_$high',
    points: points,
    level: level,
  );
}

/// Resolves all active couple pairs for the defined seat pairs in a [VoiceRoom].
Map<String, CoupleHeartPair> resolveRoomCoupleHeartPairs(
  VoiceRoom room, {
  bool? isHostInRoom,
}) {
  final hostPresent = isHostInRoom ?? room.isHostInRoom;
  final seatByIndex = <int, VoiceSeat>{
    for (final s in room.seats) s.seatIndex: s,
  };
  VoiceRoomUser? userAt(int seatIndex) => seatByIndex[seatIndex]?.user;

  final result = <String, CoupleHeartPair>{};
  void check(
    String slotId,
    VoiceRoomUser? left,
    VoiceRoomUser? right, {
    bool leftAway = false,
  }) {
    final pair = resolveCoupleHeartPair(
      slotId: slotId,
      left: left,
      right: right,
      leftAway: leftAway,
    );
    if (pair != null) {
      result[slotId] = pair;
    }
  }

  if (room.isVideoMode) {
    check('video_host_0', room.host, userAt(0), leftAway: !hostPresent);
    check('video_1_2', userAt(1), userAt(2));
    check('video_3_4', userAt(3), userAt(4));
    check('video_5_6', userAt(5), userAt(6));
    check('video_7_8', userAt(7), userAt(8));
    check('video_9_10', userAt(9), userAt(10));
  } else {
    if (room.partnerSeatForOwner) {
      check('normal_host_8', room.host, userAt(8), leftAway: !hostPresent);
    }
    check('normal_0_1', userAt(0), userAt(1));
    check('normal_2_3', userAt(2), userAt(3));
    check('normal_4_5', userAt(4), userAt(5));
    check('normal_6_7', userAt(6), userAt(7));
  }

  return result;
}

/// Tracks when each adjacent couple pair first appeared so the 1.5s entrance
/// animation plays once on becoming adjacent and never replays on rebuilds,
/// socket refreshes, point upgrades, or returning from background.
class CoupleHeartEntranceTracker {
  static const Duration entranceDuration = Duration(milliseconds: 1500);

  final Map<String, DateTime> _startedAt = <String, DateTime>{};

  void syncActivePairs(
    Map<String, CoupleHeartPair> activePairs, {
    DateTime? now,
  }) {
    final currentTime = now ?? DateTime.now();
    final activeKeys = activePairs.values.map((p) => p.instanceKey).toSet();

    _startedAt.removeWhere((key, _) => !activeKeys.contains(key));
    for (final key in activeKeys) {
      _startedAt.putIfAbsent(key, () => currentTime);
    }
  }

  double progressFor(
    CoupleHeartPair pair, {
    DateTime? now,
  }) {
    final started = _startedAt[pair.instanceKey];
    if (started == null) return 1.0;
    final elapsedMs = (now ?? DateTime.now()).difference(started).inMilliseconds;
    if (elapsedMs <= 0) return 0.0;
    if (elapsedMs >= entranceDuration.inMilliseconds) return 1.0;
    return elapsedMs / entranceDuration.inMilliseconds;
  }

  bool isAnimatingEntrance(CoupleHeartPair pair, {DateTime? now}) {
    return progressFor(pair, now: now) < 1.0;
  }

  bool hasAnyActiveEntrance({DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    for (final started in _startedAt.values) {
      if (currentTime.difference(started) < entranceDuration) {
        return true;
      }
    }
    return false;
  }

  void clear() {
    _startedAt.clear();
  }
}

/// Applies couple heart metadata from a backend payload onto [user], preserving
/// every unrelated user field.
VoiceRoomUser applyCouplePayloadToUser(
  VoiceRoomUser user,
  Map<String, dynamic> payload,
) {
  final rawPartner = payload['couplePartnerId'] ?? payload['couple_partner_id'];
  final partnerId = rawPartner is int
      ? (rawPartner > 0 ? rawPartner : null)
      : () {
          final parsed = int.tryParse(rawPartner?.toString() ?? '');
          return (parsed != null && parsed > 0) ? parsed : null;
        }();
  if (partnerId == null) {
    return user.copyWith(clearCouple: true);
  }
  final rawPoints =
      payload['coupleHeartPoints'] ?? payload['couple_heart_points'];
  final points = (rawPoints is int
          ? rawPoints
          : int.tryParse(rawPoints?.toString() ?? '') ?? 0)
      .clamp(0, 1 << 30);
  final rawLevel =
      payload['coupleHeartLevel'] ?? payload['couple_heart_level'];
  final parsedLevel = rawLevel is int
      ? rawLevel
      : int.tryParse(rawLevel?.toString() ?? '') ?? 0;
  final level = parsedLevel > 0
      ? parsedLevel.clamp(kMinCoupleHeartLevel, kMaxCoupleHeartLevel)
      : coupleHeartLevelForPoints(points);
  return user.copyWith(
    couplePartnerId: partnerId,
    coupleHeartPoints: points,
    coupleHeartLevel: level,
  );
}

/// Applies a `voice_room:couple_updated` socket payload to [room].
/// Returns the updated [VoiceRoom] if any seated user or the host changed, or null otherwise.
VoiceRoom? applyCoupleUpdatesToRoom(
  VoiceRoom room,
  Map<String, dynamic> data,
) {
  final roomId = data['roomId'];
  if (roomId != null && roomId.toString() != room.id.toString()) {
    return null;
  }
  final rawUsers = data['users'];
  if (rawUsers is! List || rawUsers.isEmpty) return null;

  final updatesByUserId = <int, Map<String, dynamic>>{};
  for (final entry in rawUsers) {
    if (entry is! Map) continue;
    final map = Map<String, dynamic>.from(entry);
    final uid = map['userId'] is int
        ? map['userId'] as int
        : int.tryParse((map['userId'] ?? map['id'] ?? '').toString());
    if (uid != null && uid > 0) {
      updatesByUserId[uid] = map;
    }
  }
  if (updatesByUserId.isEmpty) return null;

  bool changed = false;
  var nextHost = room.host;
  final hostUpdate = updatesByUserId[nextHost.id];
  if (hostUpdate != null) {
    nextHost = applyCouplePayloadToUser(nextHost, hostUpdate);
    changed = true;
  }

  final nextSeats = List<VoiceSeat>.from(room.seats);
  for (int i = 0; i < nextSeats.length; i++) {
    final seatUser = nextSeats[i].user;
    if (seatUser == null) continue;
    final seatUpdate = updatesByUserId[seatUser.id];
    if (seatUpdate != null) {
      nextSeats[i] = nextSeats[i].copyWith(
        user: applyCouplePayloadToUser(seatUser, seatUpdate),
      );
      changed = true;
    }
  }

  if (!changed) return null;
  return room.copyWith(host: nextHost, seats: nextSeats);
}
