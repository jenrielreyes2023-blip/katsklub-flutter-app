/// Cloudflare R2 hosted visual & audio resource URLs for KatsKlub Jackaroo.
class JackarooAssets {
  JackarooAssets._();

  static const String _base =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/games/jackaroo';

  static const String manifestUrl = '$_base/manifest.json';
  static const String woodBoardUrl = '$_base/wood_board.webp';
  static const String cardBackUrl = '$_base/card_back.webp';
  static const String iconUrl = '$_base/icon.webp';

  // Studio-illustrated 16:9 lobby tier banners
  static const String bannerFreeUrl = '$_base/banner_free.webp';
  static const String banner50Url = '$_base/banner_50.webp';
  static const String banner200Url = '$_base/banner_200.webp';
  static const String banner500Url = '$_base/banner_500.webp';
}
