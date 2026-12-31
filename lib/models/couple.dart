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

  static const diamond = CoupleRing(
    key: 'diamond',
    name: 'Ice and Fire Ring',
    price: 5000,
    charmPts: 36666,
    protectionPts: 36666,
    story: 'Story: Ice and Fire.\nWe are evenly matched.',
    effect:
        'Increases Charm of the proposed by 36,666 and Protection Pts by 36,666.',
  );

  static const starlight = CoupleRing(
    key: 'starlight',
    name: 'Starlight Ring',
    price: 5000,
    charmPts: 1300,
    protectionPts: 1300,
    story:
        'Story: Celestial Starlight.\nTwo stars bound under one midnight sky.',
    effect:
        'Increases Charm of the proposed by 1,300 and Protection Pts by 1,300.',
  );

  static const swan = CoupleRing(
    key: 'swan',
    name: 'Royal Swan Ring',
    price: 10000,
    charmPts: 1999,
    protectionPts: 1999,
    story: 'Story: Eternal Swans.\nGraceful wings, one devoted heart forever.',
    effect:
        'Increases Charm of the proposed by 1,999 and Protection Pts by 1,999.',
  );

  static const sakura = CoupleRing(
    key: 'sakura',
    name: 'Sakura Blossom Ring',
    price: 10000,
    charmPts: 1999,
    protectionPts: 1999,
    story: 'Story: Sakura Promise.\nPetals fall softly where two hearts meet.',
    effect:
        'Increases Charm of the proposed by 1,999 and Protection Pts by 1,999.',
  );

  static const butterfly = CoupleRing(
    key: 'butterfly',
    name: 'Morpho Butterfly Ring',
    price: 12000,
    charmPts: 2499,
    protectionPts: 2499,
    story: 'Story: Eternal Flutter.\nTwo wings beating in one timeless rhythm.',
    effect:
        'Increases Charm of the proposed by 2,499 and Protection Pts by 2,499.',
  );

  static const mermaid = CoupleRing(
    key: 'mermaid',
    name: 'Ocean Pearl Ring',
    price: 15000,
    charmPts: 3199,
    protectionPts: 3199,
    story: 'Story: Deep Sea Vow.\nCalm as the tide, endless as the ocean.',
    effect:
        'Increases Charm of the proposed by 3,199 and Protection Pts by 3,199.',
  );

  static const phoenix = CoupleRing(
    key: 'phoenix',
    name: 'Golden Phoenix Ring',
    price: 20000,
    charmPts: 4299,
    protectionPts: 4299,
    story:
        'Story: Phoenix Oath.\nReborn in gold, unbroken through every flame.',
    effect:
        'Increases Charm of the proposed by 4,299 and Protection Pts by 4,299.',
  );

  static const aurora = CoupleRing(
    key: 'aurora',
    name: 'Celestial Crown Ring',
    price: 25000,
    charmPts: 5499,
    protectionPts: 5499,
    story:
        'Story: Sovereign Aurora.\nCrowned beneath the brightest stars in heaven.',
    effect:
        'Increases Charm of the proposed by 5,499 and Protection Pts by 5,499.',
  );

  static const royalLock = CoupleRing(
    key: 'royal_lock',
    name: 'Royal Ruby Lock Ring',
    price: 14000,
    charmPts: 2899,
    protectionPts: 2899,
    story:
        'Story: Forever Locked.\nOne heart sealed, and only you hold the key.',
    effect:
        'Increases Charm of the proposed by 2,899 and Protection Pts by 2,899.',
  );

  static const sapphireFleur = CoupleRing(
    key: 'sapphire_fleur',
    name: 'Sapphire Fleur Ring',
    price: 18000,
    charmPts: 3799,
    protectionPts: 3799,
    story:
        'Story: Royal Fleur.\nGrace that endures through every season together.',
    effect:
        'Increases Charm of the proposed by 3,799 and Protection Pts by 3,799.',
  );

  static const imperialSerpent = CoupleRing(
    key: 'imperial_serpent',
    name: 'Imperial Serpent Ring',
    price: 30000,
    charmPts: 6699,
    protectionPts: 6699,
    story:
        'Story: Eternal Coil.\nTwo lives intertwined in unbroken devotion.',
    effect:
        'Increases Charm of the proposed by 6,699 and Protection Pts by 6,699.',
  );

  const CoupleRing._luxury(this.key, this.name, this.story)
      : price = 50000,
        charmPts = 10999,
        protectionPts = 10999,
        effect = 'When used, grants your partner 10,999 Charm and your couple 10,999 Protection Pts.';

  static const orbit = CoupleRing._luxury(
    'orbit', 'Cosmic Orbit',
    '“Give me a thousand lifetimes. I’ll find my way back to you in every one.”',
  );
  static const ribbon = CoupleRing._luxury(
    'ribbon', 'Love Letter',
    '“I still write your name in the margins of my day.”',
  );
  static const paws = CoupleRing._luxury(
    'paws', 'Cloud Paws',
    '“My favorite sound is your key in the door.”',
  );
  static const tidal = CoupleRing._luxury(
    'tidal', 'Tidal Wish',
    '“I wrote our names in the sand. You took my hand and wrote them again.”',
  );
  static const rose = CoupleRing._luxury(
    'rose', 'Eclipse Rose',
    '“When the sun disappeared, I was still looking at you.”',
  );
  static const lotus = CoupleRing._luxury(
    'lotus', 'Sunrise Lotus',
    '“Let’s grow old arguing over who makes the morning coffee.”',
  );
  static const jade = CoupleRing._luxury(
    'jade', 'Jade Vow',
    '“I’ll keep the little promises too.”',
  );
  static const moon = CoupleRing._luxury(
    'moon', 'Moonfall',
    '“A star fell. I kept my wish because you were already here.”',
  );
  static const hare = CoupleRing._luxury(
    'hare', 'Moon Bunny',
    '“Sleep a little longer. I’ll save you the warm side of the moon.”',
  );

  static const List<CoupleRing> catalog = [
    starlight,
    swan,
    sakura,
    butterfly,
    mermaid,
    phoenix,
    aurora,
    royalLock,
    sapphireFleur,
    imperialSerpent,
    orbit,
    ribbon,
    paws,
    tidal,
    rose,
    lotus,
    jade,
    moon,
    hare,
  ];

  static CoupleRing byKey(String? key) =>
      catalog.firstWhere((ring) => ring.key == key, orElse: () => diamond);

  factory CoupleRing.fromJson(Map<String, dynamic> json) {
    final key = json['key'] as String? ?? 'diamond';
    final fallback = byKey(key);
    return CoupleRing(
      key: key,
      name: json['name'] as String? ?? fallback.name,
      price: (json['price'] as num?)?.toInt() ?? fallback.price,
      charmPts: (json['charmPts'] as num?)?.toInt() ?? fallback.charmPts,
      protectionPts:
          (json['protectionPts'] as num?)?.toInt() ?? fallback.protectionPts,
      story: json['story'] as String? ?? fallback.story,
      effect: json['effect'] as String? ?? fallback.effect,
    );
  }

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

  factory CoupleOwnedRing.fromJson(Map<String, dynamic> json) {
    final key = json['key'] as String? ?? 'diamond';
    final fallback = CoupleRing.byKey(key);
    return CoupleOwnedRing(
      key: key,
      name: json['name'] as String? ?? fallback.name,
      price: (json['price'] as num?)?.toInt() ?? fallback.price,
      count: (json['count'] as num?)?.toInt() ?? 1,
      charmPts: (json['charmPts'] as num?)?.toInt() ?? fallback.charmPts,
      protectionPts:
          (json['protectionPts'] as num?)?.toInt() ?? fallback.protectionPts,
      story: json['story'] as String? ?? fallback.story,
      effect: json['effect'] as String? ?? fallback.effect,
      equipped: json['equipped'] == true,
    );
  }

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

  Couple copyWith({String? ringKey}) => Couple(
        id: id,
        partner: partner,
        since: since,
        isMember: isMember,
        ringKey: ringKey ?? this.ringKey,
        backgroundUrl: backgroundUrl,
        giftPermission: giftPermission,
        lovePts: lovePts,
        loveLevel: loveLevel,
        blessing: blessing,
        rings: rings,
        totalRings: totalRings,
        recentGifts: recentGifts,
        giftsHidden: giftsHidden,
        breakup: breakup,
      );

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
    this.ringKey = 'diamond',
  });

  factory CoupleProposal.fromJson(Map<String, dynamic> json) => CoupleProposal(
        id: json['id'] as String,
        incoming: json['incoming'] == true,
        person: GiftPerson.from(json['person'])!,
        ringKey: json['ringKey'] as String? ?? 'diamond',
        price: (json['price'] as num).toInt(),
        expiresAt: DateTime.parse(json['expiresAt'] as String).toLocal(),
      );

  final String id;

  /// Someone asked the signed-in account, which can answer.
  final bool incoming;
  final GiftPerson person;
  final String ringKey;
  final int price;
  final DateTime expiresAt;
}

/// The ring on one profile, as the signed-in account sees it.
class CoupleState {
  const CoupleState({
    required this.person,
    required this.ring,
    this.rings = const [],
    this.bagRings = const {},
    this.bagRingCount = 0,
    this.blessingGifts = CoupleBlessingGift.defaults,
    this.couple,
    this.proposals = const [],
    this.canPropose = false,
  });

  factory CoupleState.fromJson(Map<String, dynamic> json) {
    final ring = CoupleRing.fromJson(json['ring'] as Map<String, dynamic>);
    final rawCatalog = [
      for (final r in json['rings'] as List? ?? const [])
        if (r is Map<String, dynamic>) CoupleRing.fromJson(r),
    ];
    final bagCounts = <String, int>{};
    for (final b in json['bagRings'] as List? ?? const []) {
      if (b is Map) {
        final key = b['key']?.toString() ?? '';
        final count = (b['count'] as num?)?.toInt() ?? 0;
        if (key.isNotEmpty && count > 0) {
          bagCounts[key] = (bagCounts[key] ?? 0) + count;
        }
      }
    }
    final rawGifts = [
      for (final g in json['blessingGifts'] as List? ?? const [])
        CoupleBlessingGift.fromJson(g as Map<String, dynamic>),
    ];
    return CoupleState(
      person: GiftPerson.from(json['person'])!,
      ring: ring,
      rings: rawCatalog,
      bagRings: bagCounts,
      bagRingCount: bagCounts[ring.key] ?? 0,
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

  /// Full catalog of available rings from the server (empty on older payloads).
  final List<CoupleRing> rings;
  List<CoupleRing> get availableRings => rings.isNotEmpty ? rings : [ring];

  /// Unused ring counts in the signed-in user's Inventory bag keyed by ringKey.
  final Map<String, int> bagRings;

  /// Number of unused rings of [ring.key] sitting in the signed-in user's Inventory bag.
  final int bagRingCount;
  bool get hasBagRing => bagRingCount > 0;
  int bagCountFor(String ringKey) =>
      bagRings[ringKey] ?? (ringKey == ring.key ? bagRingCount : 0);

  final List<CoupleBlessingGift> blessingGifts;
  final Couple? couple;

  /// The ones to answer come first.
  final List<CoupleProposal> proposals;
  final bool canPropose;

  CoupleState copyWith({Couple? couple}) => CoupleState(
        person: person,
        ring: ring,
        rings: rings,
        bagRings: bagRings,
        bagRingCount: bagRingCount,
        blessingGifts: blessingGifts,
        couple: couple ?? this.couple,
        proposals: proposals,
        canPropose: canPropose,
      );

  /// Something waits for an answer of the signed-in account.
  bool get needsAnswer =>
      proposals.any((proposal) => proposal.incoming) ||
      couple?.breakup?.byMe == false;

  bool get isEmpty => couple == null && proposals.isEmpty && !canPropose;
}
