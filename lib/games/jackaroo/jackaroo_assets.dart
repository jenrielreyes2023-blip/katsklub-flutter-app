/// Cloudflare R2 hosted visual assets for KatsKlub Jackaroo.
/// All images are automatically cached on-device via CachedNetworkImage
/// with seamless procedural fallbacks if offline.
class JackarooAssets {
  JackarooAssets._();

  static const String _base =
      'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/games/jackaroo';

  static const String woodBoardUrl = '$_base/wood_board.webp';
  static const String cardBackUrl = '$_base/card_back.webp';
  static const String iconUrl = '$_base/icon.webp';
}
