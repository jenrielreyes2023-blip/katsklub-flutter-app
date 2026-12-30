import 'package:flutter/material.dart';

export '../models/theme_product.dart';
import '../models/theme_product.dart';
import '../config/postcard_nameplates_data.dart';
import 'kats_shop_screen.dart';

const List<ThemeProductData> themeProducts = [
  ThemeProductData(
    type: ThemeProductType.starlightWhales,
    title: 'Starlight Whales',
    description:
        'Majestic cosmic whales gliding gracefully across starry celestial skies inline with your postcard header.',
    successMessage:
        'The Starlight Whales postcard theme is now active on your account! Your posts now feature the animated starlight whales.',
    previewLabel: 'you',
    previewInitial: '🐋',
    assetPath: 'https://media.katsklub.co.uk/postcard/starlight-whales.webp',
    previewGradient: [
      Color(0xFF0F172A),
      Color(0xFF1E293B),
      Color(0xFF334155),
      Colors.white,
    ],
    badgeText: 'ANIMATED',
    badgeGradient: [Color(0xFF06B6D4), Color(0xFF3B82F6)],
    buttonGradient: [Color(0xFF06B6D4), Color(0xFF2563EB)],
    previewAvatarColor: Color(0xFFE0F2FE),
    previewInitialColor: Color(0xFF0284C7),
    price: 399.0,
    isAnimatedPostcard: true,
  ),
  ...discordNameplateThemes,
  ThemeProductData(
    type: ThemeProductType.bubbleDream,
    title: 'Chat Bubble - Bubble Dream Skin',
    description:
        'Stylize your direct messages with beautiful pink-to-violet gradient bubble chat messages.',
    successMessage:
        'The Bubble Dream Chat Bubble Skin is now active on your account! Your direct messages will feature the premium gradient chat bubbles.',
    previewLabel: 'you',
    previewInitial: 'Y',
    assetPath: '',
    previewGradient: [
      Color(0xFFF5F3FF),
      Color(0xFFE9D5FF),
      Color(0xFFF3E8FF),
      Colors.white,
    ],
    badgeText: 'NEW BUBBLE SKIN',
    badgeGradient: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
    buttonGradient: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
    previewAvatarColor: Color(0xFFF5F3FF),
    previewInitialColor: Color(0xFF8B5CF6),
  ),
  ThemeProductData(
    type: ThemeProductType.sagittariusBubble,
    title: 'Chat Bubble - Sagittarius Celestial Skin',
    description:
        'Transform your direct messages with glowing golden Sagittarius celestial bubbles, animated wing-and-bow ornaments, and radiant crystal details.',
    successMessage:
        'The Sagittarius Celestial Chat Bubble Skin is now active on your account! Your direct messages will feature the animated celestial chat bubbles.',
    previewLabel: 'you',
    previewInitial: 'Y',
    assetPath: 'assets/chatbubble/sagittarius_bubble.png',
    previewGradient: [
      Color(0xFF161128),
      Color(0xFF261D3D),
      Color(0xFF381F66),
      Colors.white,
    ],
    badgeText: 'VIP ANIMATED',
    badgeGradient: [Color(0xFFF59E0B), Color(0xFFD97706)],
    buttonGradient: [Color(0xFFF59E0B), Color(0xFFB45309)],
    previewAvatarColor: Color(0xFFFEF3C7),
    previewInitialColor: Color(0xFFB45309),
  ),
  ThemeProductData(
    type: ThemeProductType.bobaBubble,
    title: 'Chat Bubble - Boba Milk Tea Skin',
    description:
        'Sweeten your direct messages with creamy milk-tea bubbles, cute boba pearls, and an adorable milk-tea cup ornament.',
    successMessage:
        'The Boba Milk Tea Chat Bubble Skin is now active on your account! Your direct messages will feature the cute boba chat bubbles.',
    previewLabel: 'you',
    previewInitial: 'Y',
    assetPath: 'assets/chatbubble/boba_bubble.png',
    previewGradient: [
      Color(0xFFFFF7ED),
      Color(0xFFFFEEDD),
      Color(0xFFFED7AA),
      Colors.white,
    ],
    badgeText: 'CUTE',
    badgeGradient: [Color(0xFFEC4899), Color(0xFFF472B6)],
    buttonGradient: [Color(0xFFEC4899), Color(0xFFBE185D)],
    previewAvatarColor: Color(0xFFFFEEDD),
    previewInitialColor: Color(0xFF9A3412),
  ),
  ThemeProductData(
    type: ThemeProductType.cyberpunkBubble,
    title: 'Chat Bubble - Cyberpunk Neon Holo Skin',
    description:
        'Futuristic animated chat bubble featuring pulsing neon cyan & laser magenta borders, holographic scanlines, and high-tech cyber HUD ornaments.',
    successMessage:
        'The Cyberpunk Neon Holo Chat Bubble Skin is now active on your account! Your direct messages will feature the animated cyberpunk skin.',
    previewLabel: 'you',
    previewInitial: 'Y',
    assetPath: '',
    previewGradient: [
      Color(0xFF00F0FF),
      Color(0xFF7928CA),
      Color(0xFFFF007F),
      Color(0xFF00F0FF),
    ],
    badgeText: 'ANIMATED 🔥',
    badgeGradient: [Color(0xFF00F0FF), Color(0xFFFF007F)],
    buttonGradient: [Color(0xFF00F0FF), Color(0xFF7928CA)],
    previewAvatarColor: Color(0xFF090D1A),
    previewInitialColor: Color(0xFF00F0FF),
  ),
];

class ShopScreen extends StatelessWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context) => const KatsShopScreen();
}
