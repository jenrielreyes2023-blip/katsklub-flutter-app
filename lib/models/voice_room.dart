import 'couple_heart.dart';
import 'levels.dart';

class VoiceRoomUser {
  final int id;
  final String username;
  final String fullName;
  final String avatarUrl;
  final String? avatarFrame;
  final String? coverUrl;
  final String? location;
  final String roleTitle;
  final int charmPoints;
  final int? explicitCharmLevel;
  final String? gender;
  final int? couplePartnerId;
  final int coupleHeartPoints;
  final int coupleHeartLevel;

  VoiceRoomUser({
    required this.id,
    required this.username,
    required this.fullName,
    required this.avatarUrl,
    this.avatarFrame,
    this.coverUrl,
    this.location,
    this.roleTitle = '',
    this.charmPoints = 0,
    this.explicitCharmLevel,
    this.gender,
    this.couplePartnerId,
    this.coupleHeartPoints = 0,
    this.coupleHeartLevel = 0,
  });

  VoiceRoomUser copyWith({
    int? id,
    String? username,
    String? fullName,
    String? avatarUrl,
    String? avatarFrame,
    String? coverUrl,
    String? location,
    String? roleTitle,
    int? charmPoints,
    int? explicitCharmLevel,
    String? gender,
    int? couplePartnerId,
    int? coupleHeartPoints,
    int? coupleHeartLevel,
    bool clearCouple = false,
  }) {
    return VoiceRoomUser(
      id: id ?? this.id,
      username: username ?? this.username,
      fullName: fullName ?? this.fullName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      avatarFrame: avatarFrame ?? this.avatarFrame,
      coverUrl: coverUrl ?? this.coverUrl,
      location: location ?? this.location,
      roleTitle: roleTitle ?? this.roleTitle,
      charmPoints: charmPoints ?? this.charmPoints,
      explicitCharmLevel: explicitCharmLevel ?? this.explicitCharmLevel,
      gender: gender ?? this.gender,
      couplePartnerId: clearCouple ? null : (couplePartnerId ?? this.couplePartnerId),
      coupleHeartPoints: clearCouple ? 0 : (coupleHeartPoints ?? this.coupleHeartPoints),
      coupleHeartLevel: clearCouple ? 0 : (coupleHeartLevel ?? this.coupleHeartLevel),
    );
  }

  /// Some room events only carry the level, without the points.
  int get charmLevel {
    final explicit = explicitCharmLevel ?? 0;
    if (charmPoints <= 0 && explicit > 0) {
      return explicit.clamp(1, charmLevelStarts.length);
    }
    return charmLevelFor(charmPoints);
  }

  factory VoiceRoomUser.fromJson(Map<String, dynamic> json) {
    final rawFrame = json['avatarFrame'] ?? json['avatar_frame'] ?? json['author_avatar_frame'];
    final rawCover = json['coverUrl'] ?? json['cover_url'];
    final rawLocation = json['location'] ?? json['region'];
    final rawCharmLevel = json['charmLevel'] ?? json['charm_level'];
    final rawPartnerId = json['couplePartnerId'] ?? json['couple_partner_id'];
    final parsedPartnerId = rawPartnerId is int
        ? (rawPartnerId > 0 ? rawPartnerId : null)
        : () {
            final v = int.tryParse(rawPartnerId?.toString() ?? '');
            return (v != null && v > 0) ? v : null;
          }();
    final rawHeartPts = json['coupleHeartPoints'] ?? json['couple_heart_points'];
    final parsedHeartPts = parsedPartnerId == null
        ? 0
        : (rawHeartPts is int
                ? rawHeartPts
                : int.tryParse(rawHeartPts?.toString() ?? '') ?? 0)
            .clamp(0, 1 << 30);
    final rawHeartLevel = json['coupleHeartLevel'] ?? json['couple_heart_level'];
    final rawParsedLevel = rawHeartLevel is int
        ? rawHeartLevel
        : int.tryParse(rawHeartLevel?.toString() ?? '') ?? 0;
    final parsedHeartLevel = parsedPartnerId == null
        ? 0
        : (rawParsedLevel > 0
            ? rawParsedLevel.clamp(kMinCoupleHeartLevel, kMaxCoupleHeartLevel)
            : coupleHeartLevelForPoints(parsedHeartPts));

    return VoiceRoomUser(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? '') ?? 0,
      username: json['username']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? json['full_name']?.toString() ?? json['username']?.toString() ?? '',
      avatarUrl: json['avatarUrl']?.toString() ?? json['avatar_url']?.toString() ?? '',
      avatarFrame: rawFrame?.toString(),
      coverUrl: rawCover?.toString(),
      location: rawLocation?.toString(),
      roleTitle: json['roleTitle']?.toString() ?? json['role_title']?.toString() ?? '',
      charmPoints: json['charmPoints'] is int
          ? json['charmPoints']
          : int.tryParse(json['charm_points']?.toString() ?? '') ?? 0,
      explicitCharmLevel: rawCharmLevel is int
          ? rawCharmLevel
          : int.tryParse(rawCharmLevel?.toString() ?? ''),
      gender: json['gender']?.toString(),
      couplePartnerId: parsedPartnerId,
      coupleHeartPoints: parsedHeartPts,
      coupleHeartLevel: parsedHeartLevel,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'fullName': fullName,
        'avatarUrl': avatarUrl,
        'avatarFrame': avatarFrame,
        'coverUrl': coverUrl,
        'location': location,
        'roleTitle': roleTitle,
        'charmPoints': charmPoints,
        'charmLevel': charmLevel,
        'gender': gender,
        'couplePartnerId': couplePartnerId,
        'coupleHeartPoints': coupleHeartPoints,
        'coupleHeartLevel': coupleHeartLevel,
      };
}

class VoiceSeat {
  final int seatIndex;
  VoiceRoomUser? user;
  bool isMuted;
  bool isForceMuted;
  bool isLocked;
  double soundLevel;

  VoiceSeat({
    required this.seatIndex,
    this.user,
    this.isMuted = false,
    this.isForceMuted = false,
    this.isLocked = false,
    this.soundLevel = 0.0,
  });

  factory VoiceSeat.fromJson(Map<String, dynamic> json) {
    return VoiceSeat(
      seatIndex: json['seatIndex'] is int
          ? json['seatIndex']
          : int.tryParse(json['seat_index']?.toString() ?? '') ?? 0,
      user: json['user'] != null && json['user'] is Map
          ? VoiceRoomUser.fromJson(Map<String, dynamic>.from(json['user']))
          : null,
      isMuted: json['isMuted'] == true || json['is_muted'] == true,
      isForceMuted: json['isForceMuted'] == true || json['is_force_muted'] == true,
      isLocked: json['isLocked'] == true || json['is_locked'] == true,
    );
  }

  VoiceSeat copyWith({
    VoiceRoomUser? user,
    bool? isMuted,
    bool? isForceMuted,
    bool? isLocked,
    double? soundLevel,
    bool clearUser = false,
  }) {
    return VoiceSeat(
      seatIndex: seatIndex,
      user: clearUser ? null : (user ?? this.user),
      isMuted: isMuted ?? this.isMuted,
      isForceMuted: isForceMuted ?? this.isForceMuted,
      isLocked: isLocked ?? this.isLocked,
      soundLevel: clearUser ? 0.0 : (soundLevel ?? this.soundLevel),
    );
  }
}

class VoiceRoomGuard {
  final VoiceRoomUser user;
  final int guardPoints;
  final DateTime? updatedAt;

  const VoiceRoomGuard({
    required this.user,
    required this.guardPoints,
    this.updatedAt,
  });

  factory VoiceRoomGuard.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'] is Map
        ? VoiceRoomUser.fromJson(Map<String, dynamic>.from(json['user']))
        : VoiceRoomUser.fromJson(json);
    final rawPoints = json['guardPoints'] ?? json['guard_points'] ?? 0;
    final parsedPoints = rawPoints is int
        ? rawPoints
        : int.tryParse(rawPoints.toString()) ?? 0;
    DateTime? parsedUpdatedAt;
    final rawUpdated = json['updatedAt'] ?? json['updated_at'];
    if (rawUpdated is String && rawUpdated.isNotEmpty) {
      parsedUpdatedAt = DateTime.tryParse(rawUpdated)?.toLocal();
    }
    return VoiceRoomGuard(
      user: rawUser,
      guardPoints: parsedPoints,
      updatedAt: parsedUpdatedAt,
    );
  }

  VoiceRoomGuard copyWith({
    VoiceRoomUser? user,
    int? guardPoints,
    DateTime? updatedAt,
  }) {
    return VoiceRoomGuard(
      user: user ?? this.user,
      guardPoints: guardPoints ?? this.guardPoints,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class VoiceRoom {
  final int id;
  final String roomCode;
  final String title;
  final int level;
  final int roomExp;
  final String description;
  final String announcement;
  final String roomMode;
  final String category;
  final String theme;
  final String partnerSeatMode;
  final bool partnerSeatForOwner;
  final bool normalPartnerSeat;
  final bool highQualityMode;
  final bool banTextChat;
  final bool noImages;
  final String coverUrl;
  final String roomType;
  final DateTime? expiresAt;
  final double costPaid;
  final int maxSeats;
  final int occupiedSeatsCount;
  final bool isLocked;
  final bool hasPin;
  final String? viewerRole;
  final String? activeVideoTitle;
  final String? activeVideoSourceType;
  final bool activeVideoIsPrivate;
  final bool isActive;
  final bool? _isHostInRoom;
  bool get isHostInRoom => _isHostInRoom ?? true;
  final VoiceRoomUser host;
  final List<VoiceRoomUser>? _admins;
  List<VoiceRoomUser> get admins => _admins ?? const [];
  final List<VoiceRoomGuard>? _guards;
  List<VoiceRoomGuard> get guards => _guards ?? const [];
  final int fansCount;
  final bool isRoomFan;
  final List<VoiceSeat> seats;
  final bool hasSeatsSnapshot;
  int audienceCount;

  VoiceRoom({
    required this.id,
    required this.roomCode,
    required this.title,
    int level = 1,
    this.roomExp = 0,
    required this.description,
    this.announcement = '',
    this.roomMode = 'Normal',
    required this.category,
    required this.theme,
    this.partnerSeatMode = 'enable_all',
    this.partnerSeatForOwner = false,
    this.normalPartnerSeat = false,
    this.highQualityMode = true,
    this.banTextChat = false,
    this.noImages = false,
    required this.coverUrl,
    this.roomType = 'temporary',
    this.expiresAt,
    this.costPaid = 0.0,
    this.isLocked = false,
    this.hasPin = false,
    this.viewerRole,
    this.activeVideoTitle,
    this.activeVideoSourceType,
    this.activeVideoIsPrivate = false,
    required this.maxSeats,
    required this.occupiedSeatsCount,
    this.isActive = true,
    bool? isHostInRoom,
    required this.host,
    List<VoiceRoomUser>? admins,
    List<VoiceRoomGuard>? guards,
    this.fansCount = 0,
    this.isRoomFan = false,
    required this.seats,
    this.hasSeatsSnapshot = false,
    this.audienceCount = 0,
  })  : level = level.clamp(1, 10),
        _isHostInRoom = isHostInRoom ?? true,
        _admins = admins ?? const [],
        _guards = guards ?? const [];

  String get levelBadgeUrl {
    final padded = level.clamp(1, 10).toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }

  bool get isPermanent => roomType.toLowerCase() == 'permanent';
  bool get isVideoMode => roomMode.trim().toLowerCase() == 'video';
  bool get hasActiveVideo => (activeVideoTitle ?? '').trim().isNotEmpty;
  bool get isExpired => expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// Total active people currently in the room (works for both lobby summary
  /// cards where `seats` isn't populated and full room payloads).
  /// Returns `0` when nobody (neither host, seated speaker, nor listener) is in the room.
  int get activeMemberCount {
    final effectiveSeats = hasSeatsSnapshot
        ? seats.where((s) => s.user != null && s.user!.id != host.id).length
        : occupiedSeatsCount;
    final knownCount = (isHostInRoom ? 1 : 0) + effectiveSeats;
    return audienceCount > knownCount ? audienceCount : knownCount;
  }

  /// Total participants in the voice room (Host + Seated Speakers + Audience).
  /// Guarantees that an open, active room never shows 0 participants.
  int get participantCount {
    final count = activeMemberCount;
    return count > 0 ? count : 1;
  }

  bool isUserAdmin(int? userId) {
    if (userId == null) return false;
    try {
      return admins.any((a) => a.id == userId);
    } catch (_) {
      return false;
    }
  }

  bool isUserHostOrAdmin(int? userId) {
    if (userId == null) return false;
    return host.id == userId || isUserAdmin(userId);
  }

  String get durationBadgeText {
    if (isPermanent) return 'Permanent';
    if (expiresAt == null) return '24h Temp';
    final diff = expiresAt!.difference(DateTime.now());
    if (diff.isNegative) return 'Expired';
    if (diff.inHours >= 1) return '${diff.inHours}h left';
    if (diff.inMinutes >= 1) return '${diff.inMinutes}m left';
    return 'Ending soon';
  }

  VoiceRoom copyWith({
    int? id,
    String? roomCode,
    String? title,
    int? level,
    int? roomExp,
    String? description,
    String? announcement,
    String? roomMode,
    String? category,
    String? theme,
    String? partnerSeatMode,
    bool? partnerSeatForOwner,
    bool? normalPartnerSeat,
    bool? highQualityMode,
    bool? banTextChat,
    bool? noImages,
    String? coverUrl,
    String? roomType,
    DateTime? expiresAt,
    double? costPaid,
    bool? isLocked,
    bool? hasPin,
    String? viewerRole,
    String? activeVideoTitle,
    String? activeVideoSourceType,
    bool? activeVideoIsPrivate,
    int? maxSeats,
    int? occupiedSeatsCount,
    bool? isActive,
    bool? isHostInRoom,
    VoiceRoomUser? host,
    List<VoiceRoomUser>? admins,
    List<VoiceRoomGuard>? guards,
    int? fansCount,
    bool? isRoomFan,
    List<VoiceSeat>? seats,
    bool? hasSeatsSnapshot,
    int? audienceCount,
  }) {
    return VoiceRoom(
      id: id ?? this.id,
      roomCode: roomCode ?? this.roomCode,
      title: title ?? this.title,
      level: level ?? this.level,
      roomExp: roomExp ?? this.roomExp,
      description: description ?? this.description,
      announcement: announcement ?? this.announcement,
      roomMode: roomMode ?? this.roomMode,
      category: category ?? this.category,
      theme: theme ?? this.theme,
      partnerSeatMode: partnerSeatMode ?? this.partnerSeatMode,
      partnerSeatForOwner: partnerSeatForOwner ?? this.partnerSeatForOwner,
      normalPartnerSeat: normalPartnerSeat ?? this.normalPartnerSeat,
      highQualityMode: highQualityMode ?? this.highQualityMode,
      banTextChat: banTextChat ?? this.banTextChat,
      noImages: noImages ?? this.noImages,
      coverUrl: coverUrl ?? this.coverUrl,
      roomType: roomType ?? this.roomType,
      expiresAt: expiresAt ?? this.expiresAt,
      costPaid: costPaid ?? this.costPaid,
      isLocked: isLocked ?? this.isLocked,
      hasPin: hasPin ?? this.hasPin,
      viewerRole: viewerRole ?? this.viewerRole,
      activeVideoTitle: activeVideoTitle ?? this.activeVideoTitle,
      activeVideoSourceType: activeVideoSourceType ?? this.activeVideoSourceType,
      activeVideoIsPrivate: activeVideoIsPrivate ?? this.activeVideoIsPrivate,
      maxSeats: maxSeats ?? this.maxSeats,
      occupiedSeatsCount: occupiedSeatsCount ?? this.occupiedSeatsCount,
      isActive: isActive ?? this.isActive,
      isHostInRoom: isHostInRoom ?? _isHostInRoom ?? true,
      host: host ?? this.host,
      admins: admins ?? _admins ?? const [],
      guards: guards ?? _guards ?? const [],
      fansCount: fansCount ?? this.fansCount,
      isRoomFan: isRoomFan ?? this.isRoomFan,
      seats: seats ?? this.seats,
      hasSeatsSnapshot: hasSeatsSnapshot ?? (seats != null ? true : this.hasSeatsSnapshot),
      audienceCount: audienceCount ?? this.audienceCount,
    );
  }

  factory VoiceRoom.fromJson(Map<String, dynamic> json) {
    final hasDetailedSeats = json['seats'] is List;
    List<VoiceSeat> parsedSeats = [];
    if (hasDetailedSeats) {
      parsedSeats = (json['seats'] as List)
          .map((s) => VoiceSeat.fromJson(Map<String, dynamic>.from(s)))
          .toList();
    } else {
      // default 11 empty guest seats (0..7 normal, 8 owner's partner seat, 9..10 video mode)
      parsedSeats = List.generate(11, (i) => VoiceSeat(seatIndex: i));
    }

    List<VoiceRoomUser> parsedAdmins = [];
    if (json['admins'] is List) {
      parsedAdmins = (json['admins'] as List)
          .map((a) => VoiceRoomUser.fromJson(Map<String, dynamic>.from(a)))
          .toList();
    }

    List<VoiceRoomGuard> parsedGuards = [];
    if (json['guards'] is List) {
      parsedGuards = (json['guards'] as List)
          .whereType<Map>()
          .map((g) => VoiceRoomGuard.fromJson(Map<String, dynamic>.from(g)))
          .where((g) => g.guardPoints > 0)
          .toList()
        ..sort((a, b) => b.guardPoints.compareTo(a.guardPoints));
    }

    DateTime? parsedExpiresAt;
    if (json['expiresAt'] != null || json['expires_at'] != null) {
      final raw = json['expiresAt'] ?? json['expires_at'];
      if (raw is String && raw.isNotEmpty) {
        parsedExpiresAt = DateTime.tryParse(raw)?.toLocal();
      }
    }

    final parsedCost = (json['costPaid'] as num?)?.toDouble() ??
        (json['cost_paid'] as num?)?.toDouble() ??
        0.0;

    final parsedIsActive = json['isActive'] == true ||
        json['is_active'] == true ||
        (json['isActive'] == null && json['is_active'] == null);

    final parsedIsLocked = json['isLocked'] == true || json['is_locked'] == true;
    final parsedHasPin = json['hasPin'] == true || json['has_pin'] == true;
    final parsedIsHostInRoom = json['isHostInRoom'] == true || json['is_host_in_room'] == true;

    final parsedHost = json['host'] != null
        ? VoiceRoomUser.fromJson(Map<String, dynamic>.from(json['host']))
        : VoiceRoomUser(id: 0, username: 'Host', fullName: 'Host', avatarUrl: '');

    // Defense-in-depth: Host belongs on stage (seat 99), never in guest seats (0..7)
    if (parsedHost.id != 0) {
      for (int i = 0; i < parsedSeats.length; i++) {
        if (parsedSeats[i].user != null &&
            parsedSeats[i].user!.id.toString() == parsedHost.id.toString()) {
          parsedSeats[i] = parsedSeats[i].copyWith(clearUser: true, user: null);
        }
      }
    }

    final parsedLevel = (json['level'] is int
            ? json['level'] as int
            : int.tryParse(json['level']?.toString() ?? '') ?? 1)
        .clamp(1, 10);
    final parsedRoomExp = json['roomExp'] is int
        ? json['roomExp'] as int
        : int.tryParse((json['roomExp'] ?? json['room_exp'] ?? '0').toString()) ?? 0;

    final rawActiveVideo = json['activeVideo'] ?? json['active_video'];
    String? parsedActiveVideoTitle;
    String? parsedActiveVideoSourceType;
    bool parsedActiveVideoIsPrivate = false;
    if (rawActiveVideo is Map && rawActiveVideo['isActive'] == true) {
      final t = (rawActiveVideo['title'] ?? '').toString().trim();
      if (t.isNotEmpty) {
        parsedActiveVideoTitle = t;
        parsedActiveVideoSourceType =
            (rawActiveVideo['sourceType'] ?? rawActiveVideo['source_type'] ?? 'hls')
                .toString()
                .trim()
                .toLowerCase();
        parsedActiveVideoIsPrivate = rawActiveVideo['isPrivate'] == true;
      }
    }

    final rawViewerRole = (json['viewerRole'] ?? json['viewer_role'])?.toString().trim().toLowerCase();
    final parsedViewerRole = (rawViewerRole == 'owner' || rawViewerRole == 'admin')
        ? rawViewerRole
        : null;

    return VoiceRoom(
      id: json['id'] is int ? json['id'] : int.tryParse(json['id']?.toString() ?? '') ?? 0,
      roomCode: json['roomCode']?.toString() ?? json['room_code']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Voice Room',
      level: parsedLevel,
      roomExp: parsedRoomExp,
      description: json['description']?.toString() ?? '',
      announcement: (json['announcement']?.toString() ?? '').isNotEmpty
          ? json['announcement'].toString()
          : (json['description']?.toString() ?? ''),
      roomMode: (json['roomMode'] ?? json['room_mode'] ?? 'Normal').toString(),
      category: json['category']?.toString() ?? 'Chat',
      theme: json['theme']?.toString() ?? 'cosmic_night',
      partnerSeatMode:
          (json['partnerSeatMode'] ?? json['partner_seat_mode'] ?? 'enable_all')
              .toString(),
      partnerSeatForOwner: json['partnerSeatForOwner'] == true ||
          json['partner_seat_for_owner'] == true,
      normalPartnerSeat: json['normalPartnerSeat'] == true ||
          json['normal_partner_seat'] == true,
      highQualityMode: json['highQualityMode'] != null
          ? json['highQualityMode'] == true
          : (json['high_quality_mode'] != null
              ? json['high_quality_mode'] == true
              : true),
      banTextChat:
          json['banTextChat'] == true || json['ban_text_chat'] == true,
      noImages: json['noImages'] == true || json['no_images'] == true,
      coverUrl: json['coverUrl']?.toString() ?? json['cover_url']?.toString() ?? '',
      roomType: json['roomType']?.toString() ?? json['room_type']?.toString() ?? 'temporary',
      expiresAt: parsedExpiresAt,
      costPaid: parsedCost,
      isLocked: parsedIsLocked,
      hasPin: parsedHasPin,
      viewerRole: parsedViewerRole,
      activeVideoTitle: parsedActiveVideoTitle,
      activeVideoSourceType: parsedActiveVideoSourceType,
      activeVideoIsPrivate: parsedActiveVideoIsPrivate,
      maxSeats: json['maxSeats'] is int ? json['maxSeats'] : 8,
      occupiedSeatsCount: json['occupiedSeatsCount'] is int ? json['occupiedSeatsCount'] : 0,
      isActive: parsedIsActive,
      isHostInRoom: parsedIsHostInRoom,
      host: parsedHost,
      admins: parsedAdmins,
      guards: parsedGuards,
      fansCount: json['fansCount'] is int
          ? json['fansCount']
          : int.tryParse((json['fansCount'] ?? json['fans_count'] ?? '0').toString()) ?? 0,
      isRoomFan: json['isRoomFan'] == true || json['is_room_fan'] == true,
      seats: parsedSeats,
      hasSeatsSnapshot: hasDetailedSeats,
      audienceCount: json['audienceCount'] is int ? json['audienceCount'] : 0,
    );
  }
}

class VoiceRoomMessage {
  final String id;
  final String message;
  final VoiceRoomUser sender;
  final DateTime createdAt;
  final bool isSystem;
  final VoiceRoomGift? gift;
  final VoiceRoomUser? giftReceiver;
  final int giftQuantity;
  final int giftComboCount;
  final int charmGained;
  final int rebateCoins;

  bool get isGiftMessage => gift != null && giftReceiver != null;

  VoiceRoomMessage({
    required this.id,
    required this.message,
    required this.sender,
    required this.createdAt,
    this.isSystem = false,
    this.gift,
    this.giftReceiver,
    this.giftQuantity = 1,
    this.giftComboCount = 1,
    this.charmGained = 0,
    this.rebateCoins = 0,
  });

  factory VoiceRoomMessage.fromJson(Map<String, dynamic> json) {
    final rawMessage = json['message'] ?? json['content'] ?? json['text'] ?? '';
    final rawSender = json['sender'] ?? json['user'];
    return VoiceRoomMessage(
      id: json['id']?.toString() ?? '',
      message: rawMessage.toString(),
      sender: rawSender != null
          ? VoiceRoomUser.fromJson(Map<String, dynamic>.from(rawSender))
          : VoiceRoomUser(id: 0, username: 'System', fullName: 'System', avatarUrl: ''),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      isSystem: json['isSystem'] == true,
    );
  }
}

class VoiceRoomGift {
  final String id;
  final String name;
  final double coins;
  final String icon;
  final String emoji;
  final String imageUrl;
  final String svgaUrl;

  /// Short video for the full-screen scene of a big gift.
  final String filmUrl;
  final String desc;

  const VoiceRoomGift({
    required this.id,
    required this.name,
    required this.coins,
    required this.icon,
    this.emoji = '🎁',
    this.imageUrl = '',
    required this.svgaUrl,
    this.filmUrl = '',
    required this.desc,
  });

  String get chatCaption {
    switch (id) {
      case 'gift_rose':
        return 'This flower represents my love for you.';
      case 'gift_boba':
        return 'Sweet boba treat just for you!';
      case 'gift_heart':
        return 'My heart beats for you.';
      case 'gift_crown':
        return 'A royal crown for someone truly special.';
      case 'gift_kings_crown':
        return 'All hail! This crown was made for you.';
      case 'gift_royal_watch':
        return 'Every second with you is golden.';
      case 'gift_forever_ring':
        return 'Say yes to forever with me.';
      case 'gift_golden_mic':
        return 'Your voice is pure gold.';
      case 'gift_champion_cup':
        return 'You are the champion of this room!';
      case 'gift_treasure_chest':
        return 'You are the real treasure here.';
      case 'gift_crystal_rose':
        return 'A rose that will never fade, just for you.';
      case 'gift_cat_fish':
        return 'You caught my heart, hook, line, and sinker.';
      case 'gift_surprise_box':
        return "May sorpresa ako para sa'yo!";
      case 'gift_unicorn':
        return 'Ikaw ang magic sa araw ko.';
      case 'gift_love_rocket':
        return 'My love for you is out of this world.';
      case 'gift_blue_diamond':
        return 'You shine brighter than any diamond.';
      case 'gift_dream_castle':
        return 'You deserve your own fairytale.';
      case 'gift_fireworks':
        return 'Lighting up the sky just for you!';
      case 'gift_rocket':
        return 'Sending my love all the way to the stars!';
      case 'gift_super_car':
        return 'Cruising in style, all for you!';
      case 'gift_enchanted_castle':
        return 'A floating castle under the moon, just for you.';
      case 'gift_grand_fireworks':
        return 'Tonight, the whole sky is for you!';
      case 'gift_galaxy':
        return 'You mean the whole universe to me.';
      case 'gift_blue_whale':
        return 'My love for you is as big as the ocean.';
      case 'gift_moonlit_waltz':
        return 'In every lifetime, I would still choose this dance with you.';
      case 'gift_eternal_vow':
        return 'With this rose, I give you my forever.';
      case 'gift_moonlight_blade':
        return 'Under this moon, my sword protects only you.';
      default:
        return desc.isNotEmpty ? desc : 'A special gift for you!';
    }
  }

  static const List<VoiceRoomGift> availableGifts = [
    VoiceRoomGift(
      id: 'gift_cat_fish',
      name: 'Cat Fish',
      coins: 200.0,
      icon: '',
      emoji: '🐟',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/cat-fish.webp',
      svgaUrl: '',
      desc: 'Playful Cat Fish gift with a splash of charm!',
    ),
    VoiceRoomGift(
      id: 'gift_surprise_box',
      name: 'Surprise Gift Box',
      coins: 200.0,
      icon: '',
      emoji: '🎁',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/gift-box.webp',
      svgaUrl: '',
      desc: "May sorpresa ako para sa'yo!",
    ),
    VoiceRoomGift(
      id: 'gift_unicorn',
      name: 'Rainbow Unicorn',
      coins: 200.0,
      icon: '',
      emoji: '🦄',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/unicorn.webp',
      svgaUrl: '',
      desc: 'Ikaw ang magic sa araw ko.',
    ),
    VoiceRoomGift(
      id: 'gift_love_rocket',
      name: 'Love Rocket',
      coins: 200.0,
      icon: '',
      emoji: '🚀',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/rocket.webp',
      svgaUrl: '',
      desc: 'My love for you is out of this world.',
    ),
    VoiceRoomGift(
      id: 'gift_blue_diamond',
      name: 'Blue Diamond',
      coins: 200.0,
      icon: '',
      emoji: '💎',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/diamond.webp',
      svgaUrl: '',
      desc: 'You shine brighter than any diamond.',
    ),
    VoiceRoomGift(
      id: 'gift_dream_castle',
      name: 'Dream Castle',
      coins: 200.0,
      icon: '',
      emoji: '🏰',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/castle.webp',
      svgaUrl: '',
      desc: 'You deserve your own fairytale.',
    ),
    VoiceRoomGift(
      id: 'gift_rose',
      name: 'Red Rose',
      coins: 5.0,
      icon: '',
      emoji: '🌹',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/red-rose-3d.png',
      svgaUrl: '',
      desc: 'Delicate blooming red rose with soft glowing petals',
    ),
    VoiceRoomGift(
      id: 'gift_kings_crown',
      name: "King's Crown",
      coins: 1200.0,
      icon: '',
      emoji: '👑',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/kings-crown-v2.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/kings-crown-film-v2.mp4',
      desc: 'A golden crown set with rubies, sapphires and diamonds',
    ),
    VoiceRoomGift(
      id: 'gift_royal_watch',
      name: 'Royal Watch',
      coins: 1200.0,
      icon: '',
      emoji: '⌚',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/royal-watch-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/royal-watch-film-v1.mp4',
      desc: 'A gold watch with a royal blue dial and a diamond bezel',
    ),
    VoiceRoomGift(
      id: 'gift_forever_ring',
      name: 'Forever Ring',
      coins: 1200.0,
      icon: '',
      emoji: '💍',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/forever-ring-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/forever-ring-film-v1.mp4',
      desc: 'A diamond ring that rises out of a velvet box',
    ),
    VoiceRoomGift(
      id: 'gift_golden_mic',
      name: 'Golden Mic',
      coins: 1200.0,
      icon: '',
      emoji: '🎤',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/golden-mic-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/golden-mic-film-v1.mp4',
      desc: 'A golden microphone that lights up the stage',
    ),
    VoiceRoomGift(
      id: 'gift_champion_cup',
      name: 'Champion Cup',
      coins: 1200.0,
      icon: '',
      emoji: '🏆',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/champion-cup-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/champion-cup-film-v1.mp4',
      desc: 'A golden trophy under the lights and confetti',
    ),
    VoiceRoomGift(
      id: 'gift_treasure_chest',
      name: 'Treasure Chest',
      coins: 1200.0,
      icon: '',
      emoji: '💰',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/treasure-chest-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/treasure-chest-film-v1.mp4',
      desc: 'A chest bursting with gold coins and jewels',
    ),
    VoiceRoomGift(
      id: 'gift_crystal_rose',
      name: 'Crystal Rose',
      coins: 1200.0,
      icon: '',
      emoji: '🌹',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/crystal-rose-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/crystal-rose-film-v1.mp4',
      desc: 'A crystal rose that blooms and glitters',
    ),
    VoiceRoomGift(
      id: 'gift_enchanted_castle',
      name: 'Enchanted Castle',
      coins: 1200.0,
      icon: '',
      emoji: '🏰',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/enchanted-castle-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/enchanted-castle-film-v1.mp4',
      desc: 'An enchanted floating castle with waterfalls and a shooting star, with sound',
    ),
    VoiceRoomGift(
      id: 'gift_grand_fireworks',
      name: 'Grand Fireworks',
      coins: 2000.0,
      icon: '',
      emoji: '🎆',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/grand-fireworks-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/grand-fireworks-film-v2.mp4',
      desc: 'A fireworks show over the bay, with sound',
    ),
    VoiceRoomGift(
      id: 'gift_super_car',
      name: 'Supercar',
      coins: 10000.0,
      icon: '',
      emoji: '🏎️',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/supercar-v2.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/supercar-film-v2.mp4',
      desc: 'A red supercar racing through a neon tunnel',
    ),
    VoiceRoomGift(
      id: 'gift_galaxy',
      name: 'Celestial Galaxy',
      coins: 20000.0,
      icon: '',
      emoji: '🪐',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/galaxy-v2.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/galaxy-film-v2.mp4',
      desc: 'A flight past a ringed planet into the heart of a galaxy',
    ),
    VoiceRoomGift(
      id: 'gift_blue_whale',
      name: 'Blue Whale',
      coins: 20000.0,
      icon: '',
      emoji: '🐋',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/blue-whale-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/blue-whale-film-v2.mp4',
      desc: 'A blue whale leaps from the sea under a giant moon, with sound',
    ),
    VoiceRoomGift(
      id: 'gift_moonlit_waltz',
      name: 'Moonlit Waltz',
      coins: 20000.0,
      icon: '',
      emoji: '💞',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/moonlit-waltz-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/moonlit-waltz-film-v1.mp4',
      desc: 'An anime couple dances under a giant moon and shares a kiss, with sound',
    ),
    VoiceRoomGift(
      id: 'gift_eternal_vow',
      name: 'Eternal Vow',
      coins: 25000.0,
      icon: '',
      emoji: '💍',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/eternal-vow-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/eternal-vow-film-v1.mp4',
      desc: 'An anime bride and groom among feathers, roses and crystals, with sound',
    ),
    VoiceRoomGift(
      id: 'gift_moonlight_blade',
      name: 'Moonlight Blade',
      coins: 30000.0,
      icon: '',
      emoji: '🌙',
      imageUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/moonlight-blade-v1.webp',
      svgaUrl: '',
      filmUrl: 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/gifts/moonlight-blade-film-v1.mp4',
      desc: 'An anime swordswoman draws her blade under a giant moon, with sound',
    ),
  ];
}
