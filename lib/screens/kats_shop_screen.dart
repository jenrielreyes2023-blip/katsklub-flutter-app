import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/couple.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/dynamic_bubble_skin_store.dart';
import '../services/feed_service.dart';
import '../widgets/couple/ring_design.dart';
import '../widgets/couple/ring_detail_dialog.dart';
import '../widgets/couple/ring_gallery.dart';
import '../widgets/inventory/decoration_preview_card.dart';
import '../widgets/tasks/task_page_parts.dart';
import '../widgets/user_avatar_with_frame.dart';
import 'my_inventory_screen.dart';
import 'shop_screen.dart' show ThemeProductData, ThemeProductType, themeProducts;
import 'wallet_screen.dart';

class _ShopItem {
  const _ShopItem({
    required this.kind,
    required this.key,
    required this.name,
    required this.tag,
    required this.description,
    this.previewUrl = '',
    this.liveUrl = '',
    this.gradientColors = const [],
    this.price,
    this.owned = false,
    this.equipped = false,
    this.isVip = false,
    this.category = '',
  });

  final String kind;
  final String key;
  final String name;
  final String tag;
  final String description;
  final String previewUrl;
  final String liveUrl;
  final List<Color> gradientColors;
  final int? price;
  final bool owned;
  final bool equipped;
  final bool isVip;
  final String category;
}

/// Redesigned dark & light adaptive KatsKlub Shop modeled after the reference
/// tabbed pill layout (Recommend, Relationship, Decorations) with static grid
/// thumbnails, centered live Free Preview cards, and a sticky bottom bar with
/// avatar, KatsCoins balance, and Backpack shortcut to My Inventory.
class KatsShopScreen extends StatefulWidget {
  const KatsShopScreen({super.key, this.httpClient});

  final http.Client? httpClient;

  @override
  State<KatsShopScreen> createState() => _KatsShopScreenState();
}

class _KatsShopScreenState extends State<KatsShopScreen> {
  static const _tabs = [
    ('Recommend', Icons.auto_awesome_rounded, Color(0xFFFB923C)),
    ('Relationship', Icons.favorite_rounded, Color(0xFFF472B6)),
    ('Decorations', Icons.checkroom_rounded, Color(0xFF2DD4BF)),
  ];

  int _tab = 0;
  bool _loading = true;
  User? _me;
  int _coins = 0;

  List<_ShopItem> _frames = const [];
  List<_ShopItem> _effects = const [];
  List<_ShopItem> _postcards = const [];
  List<_ShopItem> _bubbles = const [];

  Set<String> _ownedEffects = const {};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<Map<String, dynamic>?> _getJson(
    http.Client client,
    String path,
    String? token,
  ) async {
    try {
      final res = await client
          .get(
            ApiConfig.uri(path),
            headers: {
              'Accept': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _loadAll() async {
    final client = widget.httpClient ?? http.Client();
    try {
      final user = await AuthService().getSavedUser();
      final token = await AuthService().getToken();

      final results = await Future.wait([
        _getJson(client, '/api/wallet', token),
        _getJson(client, ApiConfig.framesPath, token),
        _getJson(client, ApiConfig.effectsPath, token),
        _getJson(client, '/api/bubble-skins', token),
        _getJson(client, '/api/me/inventory', token),
      ]);

      final walletJson = results[0];
      final framesJson = results[1];
      final effectsJson = results[2];
      final bubblesJson = results[3];
      final invJson = results[4];

      final coins = ((walletJson?['wallet']?['coins_balance'] ??
                  walletJson?['coinsBalance'] ??
                  walletJson?['balance'] ??
                  0) as num)
              .toInt();

      final eq = (invJson?['equipped'] as Map?) ?? const {};
      final eqFrame = (eq['avatarFrame'] ?? user?.avatarFrame ?? '').toString();
      final eqEffect =
          (eq['profileEffect'] ?? user?.profileEffect ?? '').toString();
      final eqPostcard =
          (eq['postcardTheme'] ?? user?.postcardTheme ?? '').toString();
      final eqBubble =
          (eq['bubbleTheme'] ?? user?.bubbleTheme ?? '').toString().toLowerCase();

      final ownedEffects = <String>{
        for (final k in (effectsJson?['ownedKeys'] as List? ?? const []))
          k.toString(),
      };

      final frames = <_ShopItem>[];
      for (final raw in (framesJson?['frames'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final url = (raw['frameUrl'] ?? '').toString();
        final preview = (raw['previewUrl'] ?? url).toString();
        frames.add(
          _ShopItem(
            kind: 'avatar_frame',
            key: url,
            name: (raw['name'] ?? 'Avatar Frame').toString(),
            tag: raw['isVip'] == true ? 'VIP Frame' : 'Avatar Frame',
            description: (raw['description'] ?? '').toString(),
            previewUrl: preview,
            liveUrl: url,
            equipped: eqFrame == url && url.isNotEmpty,
            isVip: raw['isVip'] == true,
            category: (raw['category'] ?? 'All').toString(),
          ),
        );
      }

      final effects = <_ShopItem>[];
      for (final raw in (effectsJson?['effects'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final key = (raw['key'] ?? '').toString();
        final loopUrl = (raw['loopUrl'] ?? '').toString();
        final introUrl = (raw['introUrl'] ?? loopUrl).toString();
        final price = (raw['price'] as num?)?.toInt() ?? 0;
        final isOwned = ownedEffects.contains(key) || (user?.isAdmin ?? false);
        effects.add(
          _ShopItem(
            kind: 'profile_effect',
            key: key,
            name: (raw['name'] ?? key).toString(),
            tag: isOwned ? 'Owned' : 'Profile Effect',
            description: (raw['description'] ?? '').toString(),
            previewUrl: loopUrl.isNotEmpty ? loopUrl : introUrl,
            liveUrl: loopUrl.isNotEmpty ? loopUrl : introUrl,
            price: price > 0 ? price : null,
            owned: isOwned,
            equipped: eqEffect == key && key.isNotEmpty,
            isVip: raw['isVip'] == true,
            category: (raw['category'] ?? 'All').toString(),
          ),
        );
      }

      final postcards = <_ShopItem>[];
      for (final ThemeProductData t in themeProducts) {
        if (t.type == ThemeProductType.bubbleDream ||
            t.type == ThemeProductType.sagittariusBubble ||
            t.type == ThemeProductType.bobaBubble ||
            t.type == ThemeProductType.cyberpunkBubble) {
          continue;
        }
        final key = ThemeProductData.defaultKeyForType(t.type);
        postcards.add(
          _ShopItem(
            kind: 'postcard_theme',
            key: key,
            name: t.title,
            tag: 'Postcard',
            description: t.description,
            gradientColors: t.previewGradient,
            equipped: eqPostcard.toLowerCase() == key.toLowerCase(),
          ),
        );
      }

      final bubbles = <_ShopItem>[];
      for (final raw in (bubblesJson?['skins'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final skin = DynamicBubbleSkin.fromJson(
          Map<String, dynamic>.from(raw),
        );
        bubbles.add(
          _ShopItem(
            kind: 'bubble_skin',
            key: skin.key,
            name: skin.name,
            tag: 'Chat Bubble',
            description: skin.description,
            previewUrl: skin.bubbleImageUrl,
            liveUrl: skin.bubbleImageUrl,
            gradientColors: skin.gradientColors,
            price: skin.price > 0 ? skin.price.toInt() : null,
            equipped: eqBubble == skin.key.toLowerCase(),
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _me = user;
        _coins = coins;
        _ownedEffects = ownedEffects;
        _frames = frames;
        _effects = effects;
        _postcards = postcards;
        _bubbles = bubbles;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    } finally {
      if (widget.httpClient == null) client.close();
    }
  }

  List<_ShopItem> get _ringItems {
    final sorted = List<CoupleRing>.from(CoupleRing.catalog)
      ..sort((a, b) => b.price.compareTo(a.price));
    return [
      for (final r in sorted)
        _ShopItem(
          kind: 'ring',
          key: r.key,
          name: r.name,
          tag: r.price >= 25000
              ? '5-Star Luxury'
              : (r.price >= 10000 ? 'Luxury Ring' : 'Wedding Ring'),
          description: '${r.story}\n\n${r.effect}',
          price: r.price,
        ),
    ];
  }

  Future<String?> _handleItemAction(_ShopItem item) async {
    final client = widget.httpClient ?? http.Client();
    try {
      final token = await AuthService().getToken();
      final headers = {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

      if (item.kind == 'ring') {
        final fallback = CoupleRing.byKey(item.key);
        final res = await client.post(
          ApiConfig.uri('/api/couple/rings/buy'),
          headers: headers,
          body: jsonEncode({
            'ringKey': item.key,
            'price': item.price ?? fallback.price,
          }),
        );
        final data = jsonDecode(res.body);
        if (res.statusCode != 200 || (data is Map && data['ok'] == false)) {
          return (data is Map && data['error'] is String)
              ? data['error'] as String
              : 'Not enough KatsCoins or purchase failed';
        }
        await _loadAll();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${item.name} added to My Inventory!'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return null;
      }

      if (item.kind == 'avatar_frame') {
        final next = item.equipped ? 'none' : item.key;
        final res = await client.patch(
          ApiConfig.uri('/api/me/avatar-frame'),
          headers: headers,
          body: jsonEncode({'avatarFrame': next}),
        );
        if (res.statusCode != 200) return 'Could not update frame';
        equippedAdminFrameNotifier.value = next;
        await _saveUserFromResponse(res.body);
        await _loadAll();
        return null;
      }

      if (item.kind == 'profile_effect') {
        final isOwned = item.owned || _ownedEffects.contains(item.key);
        if (!isOwned && (item.price ?? 0) > 0) {
          final res = await client.post(
            ApiConfig.uri('${ApiConfig.effectsPath}/buy'),
            headers: headers,
            body: jsonEncode({'effectKey': item.key}),
          );
          final data = jsonDecode(res.body);
          if (res.statusCode != 200 || (data is Map && data['ok'] == false)) {
            return (data is Map && data['error'] is String)
                ? data['error'] as String
                : 'Not enough KatsCoins or purchase failed';
          }
          await _loadAll();
          return null;
        }
        final next = item.equipped ? 'none' : item.key;
        final res = await client.post(
          ApiConfig.uri('${ApiConfig.effectsPath}/equip'),
          headers: headers,
          body: jsonEncode({'effectKey': next}),
        );
        if (res.statusCode != 200) return 'Could not update effect';
        await _loadAll();
        return null;
      }

      if (item.kind == 'postcard_theme') {
        final next = item.equipped ? 'none' : item.key;
        final res = await client.patch(
          ApiConfig.uri('/api/me/postcard-theme'),
          headers: headers,
          body: jsonEncode({'postcardTheme': next}),
        );
        if (res.statusCode != 200) return 'Could not update postcard';
        await _saveUserFromResponse(res.body);
        await _loadAll();
        return null;
      }

      if (item.kind == 'bubble_skin') {
        final next = item.equipped ? '' : item.key;
        final updated = await FeedService().equipDynamicBubbleSkin(next);
        await AuthService().saveCurrentUser(updated);
        await _loadAll();
        return null;
      }
      return null;
    } catch (_) {
      return 'Connection error. Please try again.';
    } finally {
      if (widget.httpClient == null) client.close();
    }
  }

  Future<void> _saveUserFromResponse(String raw) async {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['user'] is Map<String, dynamic>) {
        await AuthService()
            .saveCurrentUser(User.fromJson(decoded['user'] as Map<String, dynamic>));
      }
    } catch (_) {}
  }

  void _openPreview(_ShopItem item, {int initialAngle = 0}) {
    if (item.kind == 'ring') {
      final info = CoupleRing.byKey(item.key);
      showRingDetailDialog(
        context,
        ringKey: item.key,
        initialAngle: initialAngle,
        name: item.name,
        story: info.story,
        effect: info.effect,
        charmPts: info.charmPts,
        protectionPts: info.protectionPts,
        me: _me,
        actionLabel: 'Buy for ${formatCount(item.price ?? info.price)} KC',
        onAction: () => _handleItemAction(item),
      );
      return;
    }
    final isOwnedEffect =
        item.kind == 'profile_effect' && (item.owned || _ownedEffects.contains(item.key));
    final String actionLabel;
    final bool filled;
    if (item.kind == 'ring') {
      actionLabel = 'Buy for ${formatCount(item.price ?? 5000)} KC';
      filled = true;
    } else if (item.equipped) {
      actionLabel = 'Remove from Profile';
      filled = false;
    } else if (item.kind == 'profile_effect' && !isOwnedEffect && (item.price ?? 0) > 0) {
      actionLabel = 'Buy for ${formatCount(item.price!)} KC';
      filled = true;
    } else {
      actionLabel = 'Decorate Now';
      filled = true;
    }

    showDecorationPreviewDialog(
      context,
      kind: item.kind,
      itemKey: item.key,
      title: item.name,
      subtitle: item.tag,
      description: item.description,
      previewUrl: item.previewUrl,
      liveUrl: item.liveUrl,
      gradientColors: item.gradientColors,
      me: _me,
      price: item.price,
      actionLabel: actionLabel,
      actionFilled: filled,
      onAction: () => _handleItemAction(item),
    );
  }

  void _openCategoryPage(String title, List<_ShopItem> items) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _ShopCategoryBrowser(
          title: title,
          items: items,
          me: _me,
          onTapItem: _openPreview,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _tabs[_tab].$3;
    final bg = isDark ? const Color(0xFF0E1015) : const Color(0xFFF6F7FB);
    final cardBg = isDark ? const Color(0xFF171A23) : Colors.white;
    final text = isDark ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final topPad = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: bg,
      body: Column(
        children: [
          // Soft pastel top header matching active category accent
          Container(
            padding: EdgeInsets.only(top: topPad),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  accent.withValues(alpha: isDark ? 0.24 : 0.22),
                  bg,
                ],
              ),
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 48,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: Icon(Icons.arrow_back_rounded, color: text),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                      Text(
                        'Shop',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: text,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _tabs.length; i++) ...[
                          if (i > 0) const SizedBox(width: 10),
                          _ShopTabPill(
                            label: _tabs[i].$1,
                            icon: _tabs[i].$2,
                            accent: _tabs[i].$3,
                            selected: _tab == i,
                            mutedColor: muted,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _tab = i);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadAll,
              color: accent,
              child: _loading && _frames.isEmpty && _effects.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                      children: _buildTabContent(
                        isDark: isDark,
                        cardBg: cardBg,
                        text: text,
                        muted: muted,
                      ),
                    ),
            ),
          ),

          // Sticky bottom bar: Avatar + Coin Balance (+) on left, Backpack -> My Inventory on right
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.07)
                      : const Color(0xFFE5E7EB),
                ),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              14,
              10,
              14,
              10 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: const Color(0xFFE5E7EB),
                  backgroundImage: (_me?.avatarUrl ?? '').startsWith('http')
                      ? CachedNetworkImageProvider(_me!.avatarUrl!)
                      : null,
                  child: (_me?.avatarUrl ?? '').startsWith('http')
                      ? null
                      : Text(
                          _me?.initials ?? 'U',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1F2937),
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                GestureDetector(
                  onTap: () async {
                    final u = _me ??
                        const User(id: '0', username: '', raw: {});
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute(builder: (_) => WalletScreen(user: u)),
                    );
                    if (mounted) _loadAll();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const KatsCoinIcon(size: 16),
                        const SizedBox(width: 5),
                        Text(
                          formatCount(_coins),
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: text,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: Color(0xFFF97316),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'My Inventory',
                  icon: Icon(
                    Icons.backpack_outlined,
                    color: text,
                    size: 24,
                  ),
                  onPressed: () async {
                    await Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => const MyInventoryScreen(),
                      ),
                    );
                    if (mounted) _loadAll();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildTabContent({
    required bool isDark,
    required Color cardBg,
    required Color text,
    required Color muted,
  }) {
    if (_tab == 0) {
      // Recommend
      final rings = _ringItems;
      final featured = <_ShopItem>[
        ...rings.take(2),
        if (rings.isNotEmpty) rings.last,
      ];
      return [
        _ShopSectionCard(
          title: 'Featured',
          cardBg: cardBg,
          textColor: text,
          mutedColor: muted,
          isDark: isDark,
          items: featured,
          me: _me,
          onTapItem: _openPreview,
          onViewMore: () => setState(() => _tab = 2),
        ),
        if (_effects.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ShopSectionCard(
            title: 'Profile Effects',
            cardBg: cardBg,
            textColor: text,
            mutedColor: muted,
            isDark: isDark,
            items: _effects.take(6).toList(),
            me: _me,
            onTapItem: _openPreview,
            onViewMore: () => _openCategoryPage('Profile Effects', _effects),
          ),
        ],
        if (_bubbles.isNotEmpty) ...[
          const SizedBox(height: 12),
          _ShopSectionCard(
            title: 'Chat Bubbles',
            cardBg: cardBg,
            textColor: text,
            mutedColor: muted,
            isDark: isDark,
            items: _bubbles.take(3).toList(),
            me: _me,
            onTapItem: _openPreview,
            onViewMore: () => _openCategoryPage('Chat Bubbles', _bubbles),
          ),
        ],
      ];
    }

    if (_tab == 1) {
      final rings = _ringItems;
      return [
        RingGallery(
          background: cardBg,
          onOpen: (design, angle) => _openPreview(
            rings.firstWhere((item) => item.key == design.ring.key),
            initialAngle: angle,
          ),
        ),
        const SizedBox(height: 12),
        _ShopSectionCard(
          title: 'Wedding Ring',
          cardBg: cardBg,
          textColor: text,
          mutedColor: muted,
          isDark: isDark,
          items: rings.where((item) => RingDesign.of(item.key) == null).toList(),
          me: _me,
          onTapItem: _openPreview,
        ),
      ];
    }

    // Decorations
    return [
      if (_frames.isNotEmpty)
        _ShopSectionCard(
          title: 'Avatar Frame',
          cardBg: cardBg,
          textColor: text,
          mutedColor: muted,
          isDark: isDark,
          items: _frames.take(6).toList(),
          me: _me,
          onTapItem: _openPreview,
          onViewMore: () => _openCategoryPage('Avatar Frames', _frames),
        ),
      if (_effects.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ShopSectionCard(
          title: 'Profile Effects',
          cardBg: cardBg,
          textColor: text,
          mutedColor: muted,
          isDark: isDark,
          items: _effects.take(6).toList(),
          me: _me,
          onTapItem: _openPreview,
          onViewMore: () => _openCategoryPage('Profile Effects', _effects),
        ),
      ],
      if (_postcards.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ShopSectionCard(
          title: 'Postcards',
          cardBg: cardBg,
          textColor: text,
          mutedColor: muted,
          isDark: isDark,
          items: _postcards.take(6).toList(),
          me: _me,
          onTapItem: _openPreview,
          onViewMore: () => _openCategoryPage('Postcards', _postcards),
        ),
      ],
      if (_bubbles.isNotEmpty) ...[
        const SizedBox(height: 12),
        _ShopSectionCard(
          title: 'Chat Bubbles',
          cardBg: cardBg,
          textColor: text,
          mutedColor: muted,
          isDark: isDark,
          items: _bubbles.take(6).toList(),
          me: _me,
          onTapItem: _openPreview,
          onViewMore: () => _openCategoryPage('Chat Bubbles', _bubbles),
        ),
      ],
    ];
  }
}

class _ShopTabPill extends StatelessWidget {
  const _ShopTabPill({
    required this.label,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.mutedColor,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final bool selected;
  final Color mutedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(
                horizontal: selected ? 14 : 10,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: selected ? accent : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(icon, size: 15, color: Colors.white),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? Colors.white : mutedColor,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              CustomPaint(
                size: const Size(10, 5),
                painter: _TrianglePainter(accent),
              )
            else
              const SizedBox(height: 5),
          ],
        ),
      );
}

class _TrianglePainter extends CustomPainter {
  const _TrianglePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TrianglePainter old) => old.color != color;
}

enum _ShopTier { gold, violet, blue, green, gray }

class _ShopTierStyle {
  const _ShopTierStyle({
    required this.gradient,
    required this.glow,
    required this.border,
  });

  final List<Color> gradient;
  final Color glow;
  final Color border;

  static _ShopTier tierOf(_ShopItem item) {
    final price = item.price ?? 0;
    if (price >= 10000) return _ShopTier.gold;
    if (price >= 1000 || (item.kind == 'avatar_frame' && item.isVip)) {
      return _ShopTier.violet;
    }
    if (price >= 100 ||
        (item.kind == 'avatar_frame' &&
            item.liveUrl.toLowerCase().contains('.svga'))) {
      return _ShopTier.blue;
    }
    if (price > 0 ||
        item.kind == 'bubble_skin' ||
        item.kind == 'postcard_theme') {
      return _ShopTier.green;
    }
    return _ShopTier.gray;
  }

  static _ShopTierStyle of(_ShopItem item, {required bool isDark}) {
    return switch (tierOf(item)) {
      _ShopTier.gold => isDark
          ? const _ShopTierStyle(
              gradient: [
                Color(0xFF7A5311),
                Color(0xFF4F340B),
                Color(0xFF2B1B06),
              ],
              glow: Color(0x4AFDE047),
              border: Color(0xCCFBBF24),
            )
          : const _ShopTierStyle(
              gradient: [
                Color(0xFFFFF5CC),
                Color(0xFFFDE08E),
                Color(0xFFF6C656),
              ],
              glow: Color(0x66FFFFFF),
              border: Color(0x88D97706),
            ),
      _ShopTier.violet => isDark
          ? const _ShopTierStyle(
              gradient: [
                Color(0xFF5521A5),
                Color(0xFF391675),
                Color(0xFF1F0E44),
              ],
              glow: Color(0x4AC084FC),
              border: Color(0xBBA855F7),
            )
          : const _ShopTierStyle(
              gradient: [
                Color(0xFFF4EAFF),
                Color(0xFFE2D4FE),
                Color(0xFFCBB6FC),
              ],
              glow: Color(0x66FFFFFF),
              border: Color(0x707C3AED),
            ),
      _ShopTier.blue => isDark
          ? const _ShopTierStyle(
              gradient: [
                Color(0xFF0E537C),
                Color(0xFF0E3860),
                Color(0xFF0B203C),
              ],
              glow: Color(0x4438BDF8),
              border: Color(0xB038BDF8),
            )
          : const _ShopTierStyle(
              gradient: [
                Color(0xFFE3F4FF),
                Color(0xFFBEE5FE),
                Color(0xFF9ACFFC),
              ],
              glow: Color(0x66FFFFFF),
              border: Color(0x680284C7),
            ),
      _ShopTier.green => isDark
          ? const _ShopTierStyle(
              gradient: [
                Color(0xFF07684E),
                Color(0xFF074939),
                Color(0xFF072B23),
              ],
              glow: Color(0x4234D399),
              border: Color(0xAA10B981),
            )
          : const _ShopTierStyle(
              gradient: [
                Color(0xFFDEFCEB),
                Color(0xFFB1F3D4),
                Color(0xFF81E6BC),
              ],
              glow: Color(0x66FFFFFF),
              border: Color(0x68059669),
            ),
      _ShopTier.gray => isDark
          ? const _ShopTierStyle(
              gradient: [
                Color(0xFF3A485E),
                Color(0xFF283244),
                Color(0xFF19202D),
              ],
              glow: Color(0x30CBD5E1),
              border: Color(0x8094A3B8),
            )
          : const _ShopTierStyle(
              gradient: [
                Color(0xFFF3F6FA),
                Color(0xFFE4E9F1),
                Color(0xFFD2DAE6),
              ],
              glow: Color(0x66FFFFFF),
              border: Color(0x5564748B),
            ),
    };
  }
}

class _ShopSectionCard extends StatelessWidget {
  const _ShopSectionCard({
    required this.title,
    required this.cardBg,
    required this.textColor,
    required this.mutedColor,
    required this.isDark,
    required this.items,
    required this.me,
    required this.onTapItem,
    this.onViewMore,
  });

  final String title;
  final Color cardBg;
  final Color textColor;
  final Color mutedColor;
  final bool isDark;
  final List<_ShopItem> items;
  final User? me;
  final ValueChanged<_ShopItem> onTapItem;
  final VoidCallback? onViewMore;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const Spacer(),
              if (onViewMore != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onViewMore,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View more',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: mutedColor,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: mutedColor,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 10.0;
              final tileW = (constraints.maxWidth - gap * 2) / 3;
              return Wrap(
                spacing: gap,
                runSpacing: 14,
                children: [
                  for (var i = 0; i < items.length; i++)
                    SizedBox(
                      width: tileW,
                      child: _ShopGridTile(
                        item: items[i],
                        textColor: textColor,
                        mutedColor: mutedColor,
                        isDark: isDark,
                        me: me,
                        onTap: () => onTapItem(items[i]),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ShopGridTile extends StatelessWidget {
  const _ShopGridTile({
    required this.item,
    required this.textColor,
    required this.mutedColor,
    required this.isDark,
    required this.me,
    required this.onTap,
  });

  final _ShopItem item;
  final Color textColor;
  final Color mutedColor;
  final bool isDark;
  final User? me;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = _ShopTierStyle.of(item, isDark: isDark);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: style.gradient,
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: item.equipped ? const Color(0xFF22C55E) : style.border,
                  width: item.equipped ? 1.8 : 1.15,
                ),
                boxShadow: isDark
                    ? [
                        BoxShadow(
                          color: style.border.withValues(alpha: 0.16),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, -0.35),
                          radius: 0.85,
                          colors: [
                            style.glow,
                            style.glow.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: StaticGridDecorationPreview(
                        kind: item.kind,
                        itemKey: item.key,
                        previewUrl: item.previewUrl,
                        gradientColors: item.gradientColors,
                        me: me,
                      ),
                    ),
                  ),
                  if (item.equipped)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'On',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          const SizedBox(height: 3),
          if (item.price != null && item.price! > 0)
            Row(
              children: [
                const KatsCoinIcon(size: 12),
                const SizedBox(width: 3),
                Text(
                  '${item.price}',
                  style: const TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFD97706),
                  ),
                ),
              ],
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0EA5E9).withValues(alpha: 0.18)
                    : const Color(0xFFE0F7FA),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                item.tag,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF0284C7),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShopCategoryBrowser extends StatefulWidget {
  const _ShopCategoryBrowser({
    required this.title,
    required this.items,
    required this.me,
    required this.onTapItem,
  });

  final String title;
  final List<_ShopItem> items;
  final User? me;
  final ValueChanged<_ShopItem> onTapItem;

  @override
  State<_ShopCategoryBrowser> createState() => _ShopCategoryBrowserState();
}

class _ShopCategoryBrowserState extends State<_ShopCategoryBrowser> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E1015) : Colors.white;
    final text = isDark ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.items
        : widget.items
            .where((i) =>
                i.name.toLowerCase().contains(q) ||
                i.category.toLowerCase().contains(q))
            .toList();

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: text),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Text(
          widget.title,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: text,
          ),
        ),
      ),
      body: Column(
        children: [
          if (widget.items.length > 12)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 14,
                  color: text,
                ),
                decoration: InputDecoration(
                  hintText: 'Search ${widget.title.toLowerCase()}...',
                  hintStyle: TextStyle(color: muted),
                  prefixIcon: Icon(Icons.search_rounded, color: muted, size: 20),
                  filled: true,
                  fillColor: isDark
                      ? Colors.white.withValues(alpha: 0.07)
                      : const Color(0xFFF3F4F6),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          Expanded(
            child: GridView.builder(
              padding: EdgeInsets.fromLTRB(
                16,
                6,
                16,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 14,
                childAspectRatio: 0.68,
              ),
              itemCount: filtered.length,
              itemBuilder: (_, i) => _ShopGridTile(
                item: filtered[i],
                textColor: text,
                mutedColor: muted,
                isDark: isDark,
                me: widget.me,
                onTap: () => widget.onTapItem(filtered[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
