import 'voice_room.dart';

class GiftPerson {
  const GiftPerson({
    required this.username,
    required this.fullName,
    required this.avatarUrl,
  });

  final String username;
  final String fullName;
  final String avatarUrl;

  static GiftPerson? from(Object? json) {
    if (json is! Map || json['username'] is! String) return null;
    final username = json['username'] as String;
    return GiftPerson(
      username: username,
      fullName: json['fullName'] as String? ?? username,
      avatarUrl: json['avatarUrl'] as String? ?? '',
    );
  }
}

class WallGift {
  const WallGift({required this.giftId, required this.count, this.topSender});

  final String giftId;
  final int count;

  /// Who gave this gift most often. Private gifts never name anyone.
  final GiftPerson? topSender;
}

/// The gifts someone received, the last one first.
class GiftWall {
  const GiftWall({
    required this.gifts,
    required this.starSteps,
    this.hidden = false,
  });

  factory GiftWall.fromJson(Map<String, dynamic> json) => GiftWall(
        hidden: json['hidden'] == true,
        starSteps: [
          for (final step in json['starSteps'] as List? ?? const [])
            (step as num).toInt(),
        ],
        gifts: [
          for (final gift in json['gifts'] as List? ?? const [])
            WallGift(
              giftId: gift['giftId'] as String,
              count: (gift['count'] as num).toInt(),
              topSender: GiftPerson.from(gift['topSender']),
            ),
        ],
      );

  final List<WallGift> gifts;

  /// Pieces of the same gift needed for each star.
  final List<int> starSteps;

  /// A private account that this viewer does not follow.
  final bool hidden;

  int get pieces => gifts.fold(0, (sum, gift) => sum + gift.count);

  /// Different gifts of the app that were received at least once.
  int get kinds => VoiceRoomGift.availableGifts
      .where((gift) => countOf(gift.id) > 0)
      .length;

  int starsFor(int count) => starSteps.where((step) => count >= step).length;

  /// Stars of the gifts the app has now. Gifts that are no longer sold only
  /// stay in the history.
  int get stars => [
        for (final gift in VoiceRoomGift.availableGifts)
          starsFor(countOf(gift.id)),
      ].fold(0, (sum, stars) => sum + stars);

  int get maxStars => VoiceRoomGift.availableGifts.length * starSteps.length;

  WallGift? find(String giftId) {
    for (final gift in gifts) {
      if (gift.giftId == giftId) return gift;
    }
    return null;
  }

  int countOf(String giftId) => find(giftId)?.count ?? 0;

  /// The last gifts that have a picture.
  List<VoiceRoomGift> latest(int max) => [
        for (final gift in gifts)
          if (giftById(gift.giftId) case final known?) known,
      ].take(max).toList();

  /// Received gifts first, the most precious in front.
  List<VoiceRoomGift> get sorted {
    final received = [
      for (final gift in VoiceRoomGift.availableGifts)
        if (countOf(gift.id) > 0) gift,
    ]..sort((a, b) => b.coins.compareTo(a.coins));
    return [
      ...received,
      for (final gift in VoiceRoomGift.availableGifts)
        if (countOf(gift.id) == 0) gift,
    ];
  }
}

VoiceRoomGift? giftById(String id) {
  for (final gift in VoiceRoomGift.availableGifts) {
    if (gift.id == id) return gift;
  }
  return null;
}

/// One line of the owner's own history.
class GiftRecord {
  const GiftRecord({
    required this.id,
    required this.giftId,
    required this.giftName,
    required this.quantity,
    required this.coins,
    required this.isPrivate,
    required this.at,
    required this.person,
  });

  factory GiftRecord.fromJson(Map<String, dynamic> json) => GiftRecord(
        id: json['id'] as String,
        giftId: json['giftId'] as String,
        giftName: json['giftName'] as String,
        quantity: (json['quantity'] as num).toInt(),
        coins: (json['coins'] as num).toInt(),
        isPrivate: json['isPrivate'] == true,
        at: DateTime.parse(json['at'] as String).toLocal(),
        person: GiftPerson.from(json['person']),
      );

  final String id;
  final String giftId;
  final String giftName;
  final int quantity;
  final int coins;
  final bool isPrivate;
  final DateTime at;

  /// Null when the account is gone, or for old gifts without a known receiver.
  final GiftPerson? person;
}

class GiftRecordPage {
  const GiftRecordPage({required this.items, this.total, this.next});

  final List<GiftRecord> items;

  /// All pieces ever, only on the first page.
  final int? total;
  final String? next;
}
