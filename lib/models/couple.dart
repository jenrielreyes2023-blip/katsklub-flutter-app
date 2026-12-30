import 'gift_wall.dart';

class CoupleRing {
  const CoupleRing({
    required this.key,
    required this.name,
    required this.price,
    this.charmPts = 36666,
    this.protectionPts = 36666,
    this.story = 'Story: Ice and Fire.\nWe are evenly matched.',
    this.effect =
        'Increases Charm of the proposed by 36,666 and Protection Pts by 36,666.',
  });

  factory CoupleRing.fromJson(Map<String, dynamic> json) => CoupleRing(
        key: json['key'] as String,
        name: json['name'] as String,
        price: (json['price'] as num).toInt(),
        charmPts: (json['charmPts'] as num?)?.toInt() ?? 36666,
        protectionPts: (json['protectionPts'] as num?)?.toInt() ?? 36666,
        story: json['story'] as String? ??
            'Story: Ice and Fire.\nWe are evenly matched.',
        effect: json['effect'] as String? ??
            'Increases Charm of the proposed by 36,666 and Protection Pts by 36,666.',
      );

  final String key;
  final String name;
  final int price;
  final int charmPts;
  final int protectionPts;
  final String story;
  final String effect;
}

class CoupleBlessingGift {
  const CoupleBlessingGift({
    required this.key,
    required this.name,
    required this.price,
    required this.lovePts,
    required this.blessingPts,
  });

  factory CoupleBlessingGift.fromJson(Map<String, dynamic> json) =>
      CoupleBlessingGift(
        key: json['key'] as String? ?? 'rose',
        name: json['name'] as String? ?? 'Warm Rose',
        price: (json['price'] as num?)?.toInt() ?? 50,
        lovePts: (json['lovePts'] as num?)?.toInt() ?? 50,
        blessingPts: (json['blessingPts'] as num?)?.toInt() ?? 50,
      );

  final String key;
  final String name;
  final int price;
  final int lovePts;
  final int blessingPts;

  static const defaults = [
    CoupleBlessingGift(
      key: 'rose',
      name: 'Warm Rose',
      price: 50,
      lovePts: 50,
      blessingPts: 50,
    ),
    CoupleBlessingGift(
      key: 'bouquet',
      name: 'Love Bouquet',
      price: 200,
      lovePts: 200,
      blessingPts: 200,
    ),
    CoupleBlessingGift(
      key: 'fireworks',
      name: 'Star Fireworks',
      price: 1000,
      lovePts: 1000,
      blessingPts: 1000,
    ),
    CoupleBlessingGift(
      key: 'castle',
      name: 'Dream Castle',
      price: 5000,
      lovePts: 5000,
      blessingPts: 5000,
    ),
  ];
}

class CoupleOwnedRing {
  const CoupleOwnedRing({
    required this.key,
    required this.name,
    required this.price,
    required this.count,
    this.charmPts = 36666,
    this.protectionPts = 36666,
    this.story = 'Story: Ice and Fire.\nWe are evenly matched.',
    this.effect =
        'Increases Charm of the proposed by 36,666 and Protection Pts by 36,666.',
    this.equipped = false,
  });

  factory CoupleOwnedRing.fromJson(Map<String, dynamic> json) =>
      CoupleOwnedRing(
        key: json['key'] as String? ?? 'diamond',
        name: json['name'] as String? ?? 'Ice and Fire Ring',
        price: (json['price'] as num?)?.toInt() ?? 5000,
        count: (json['count'] as num?)?.toInt() ?? 1,
        charmPts: (json['charmPts'] as num?)?.toInt() ?? 36666,
        protectionPts: (json['protectionPts'] as num?)?.toInt() ?? 36666,
        story: json['story'] as String? ??
            'Story: Ice and Fire.\nWe are evenly matched.',
        effect: json['effect'] as String? ??
            'Increases Charm of the proposed by 36,666 and Protection Pts by 36,666.',
        equipped: json['equipped'] == true,
      );

  final String key;
  final String name;
  final int price;
  final int count;
  final int charmPts;
  final int protectionPts;
  final String story;
  final String effect;
  final bool equipped;
}

class CoupleGiftEntry {
  const CoupleGiftEntry({
    required this.id,
    required this.giftId,
    required this.giftName,
    required this.quantity,
    required this.coins,
    required this.senderName,
    required this.receiverName,
    required this.createdAt,
  });

  factory CoupleGiftEntry.fromJson(Map<String, dynamic> json) =>
      CoupleGiftEntry(
        id: json['id']?.toString() ?? '',
        giftId: json['giftId'] as String? ?? '',
        giftName: json['giftName'] as String? ?? 'Gift',
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        coins: (json['coins'] as num?)?.toInt() ?? 0,
        senderName: json['senderName'] as String? ?? '',
        receiverName: json['receiverName'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')
                ?.toLocal() ??
            DateTime.now(),
      );

  final String id;
  final String giftId;
  final String giftName;
  final int quantity;
  final int coins;
  final String senderName;
  final String receiverName;
  final DateTime createdAt;
}

/// One of the two asked to break up. Only they can see this.
class CoupleBreakup {
  const CoupleBreakup({required this.byMe, required this.endsAt});

  final bool byMe;
  final DateTime endsAt;
}

class Couple {
  const Couple({
    required this.partner,
    required this.since,
    required this.isMember,
    this.id = '',
    this.ringKey = 'diamond',
    this.backgroundUrl = '',
    this.giftPermission = 'everyone',
    this.lovePts = 5000,
    this.loveLevel = 1,
    this.blessing,
    this.rings = const [],
    this.totalRings = 1,
    this.recentGifts = const [],
    this.giftsHidden = false,
    this.breakup,
  });

  factory Couple.fromJson(Map<String, dynamic> json) {
    final breakup = json['breakup'];
    final since = DateTime.parse(json['since'] as String).toLocal();
    final rawRings = [
      for (final r in json['rings'] as List? ?? const [])
        CoupleOwnedRing.fromJson(r as Map<String, dynamic>),
    ];
    final rings = rawRings.isNotEmpty
        ? rawRings
        : const [
            CoupleOwnedRing(
              key: 'diamond',
              name: 'Ice and Fire Ring',
              price: 5000,
              count: 1,
              equipped: true,
            ),
          ];
    final totalRings = (json['totalRings'] as num?)?.toInt() ??
        rings.fold<int>(0, (sum, r) => sum + r.count);
    return Couple(
      id: json['id']?.toString() ?? '',
      partner: GiftPerson.from(json['partner'])!,
      since: since,
      isMember: json['isMember'] == true,
      ringKey: json['ringKey'] as String? ?? 'diamond',
      backgroundUrl: json['backgroundUrl'] as String? ?? '',
      giftPermission: json['giftPermission'] as String? ?? 'everyone',
      lovePts: (json['lovePts'] as num?)?.toInt() ?? 5000,
      loveLevel: (json['loveLevel'] as num?)?.toInt() ?? 1,
      blessing: (json['blessing'] as num?)?.toInt(),
      rings: rings,
      totalRings: totalRings,
      recentGifts: [
        for (final g in json['recentGifts'] as List? ?? const [])
          CoupleGiftEntry.fromJson(g as Map<String, dynamic>),
      ],
      giftsHidden: json['giftsHidden'] == true,
      breakup: breakup is Map
          ? CoupleBreakup(
              byMe: breakup['byMe'] == true,
              endsAt: DateTime.parse(breakup['endsAt'] as String).toLocal(),
            )
          : null,
    );
  }

  final String id;
  final GiftPerson partner;
  final DateTime since;

  /// The signed-in account is one of the two.
  final bool isMember;
  final String ringKey;
  final String backgroundUrl;
  final String giftPermission;
  final int lovePts;
  final int loveLevel;
  final int? blessing;
  final List<CoupleOwnedRing> rings;
  final int totalRings;
  final List<CoupleGiftEntry> recentGifts;
  final bool giftsHidden;
  final CoupleBreakup? breakup;

  int get blessingValue => blessing ?? 0;

  /// The first day counts as one.
  int daysAt(DateTime now) {
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(since.year, since.month, since.day))
        .inDays;
    return days < 0 ? 1 : days + 1;
  }
}

class CoupleProposal {
  const CoupleProposal({
    required this.id,
    required this.incoming,
    required this.person,
    required this.price,
    required this.expiresAt,
  });

  factory CoupleProposal.fromJson(Map<String, dynamic> json) => CoupleProposal(
        id: json['id'] as String,
        incoming: json['incoming'] == true,
        person: GiftPerson.from(json['person'])!,
        price: (json['price'] as num).toInt(),
        expiresAt: DateTime.parse(json['expiresAt'] as String).toLocal(),
      );

  final String id;

  /// Someone asked the signed-in account, which can answer.
  final bool incoming;
  final GiftPerson person;
  final int price;
  final DateTime expiresAt;
}

/// The ring on one profile, as the signed-in account sees it.
class CoupleState {
  const CoupleState({
    required this.person,
    required this.ring,
    this.bagRingCount = 0,
    this.blessingGifts = CoupleBlessingGift.defaults,
    this.couple,
    this.proposals = const [],
    this.canPropose = false,
  });

  factory CoupleState.fromJson(Map<String, dynamic> json) {
    final ring = CoupleRing.fromJson(json['ring'] as Map<String, dynamic>);
    var bagCount = 0;
    for (final b in json['bagRings'] as List? ?? const []) {
      if (b is Map && b['key']?.toString() == ring.key) {
        bagCount += (b['count'] as num?)?.toInt() ?? 0;
      }
    }
    final rawGifts = [
      for (final g in json['blessingGifts'] as List? ?? const [])
        CoupleBlessingGift.fromJson(g as Map<String, dynamic>),
    ];
    return CoupleState(
      person: GiftPerson.from(json['person'])!,
      ring: ring,
      bagRingCount: bagCount,
      blessingGifts: rawGifts.isNotEmpty ? rawGifts : CoupleBlessingGift.defaults,
      couple: json['couple'] is Map
          ? Couple.fromJson(json['couple'] as Map<String, dynamic>)
          : null,
      proposals: [
        for (final proposal in json['proposals'] as List? ?? const [])
          CoupleProposal.fromJson(proposal as Map<String, dynamic>),
      ],
      canPropose: json['canPropose'] == true,
    );
  }

  /// Whose profile this is.
  final GiftPerson person;
  final CoupleRing ring;

  /// Number of unused rings of [ring.key] sitting in the signed-in user's Inventory bag.
  final int bagRingCount;
  bool get hasBagRing => bagRingCount > 0;
  final List<CoupleBlessingGift> blessingGifts;
  final Couple? couple;

  /// The ones to answer come first.
  final List<CoupleProposal> proposals;
  final bool canPropose;

  /// Something waits for an answer of the signed-in account.
  bool get needsAnswer =>
      proposals.any((proposal) => proposal.incoming) ||
      couple?.breakup?.byMe == false;

  bool get isEmpty => couple == null && proposals.isEmpty && !canPropose;
}
