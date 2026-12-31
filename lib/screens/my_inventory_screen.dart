import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/couple.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/couple_service.dart';
import '../widgets/couple/ring_detail_dialog.dart';
import '../widgets/couple/ring_picture.dart';
import '../widgets/inventory/decoration_preview_card.dart';
import '../widgets/user_avatar_with_frame.dart';

class _InvDecoration {
  const _InvDecoration({
    required this.kind,
    required this.key,
    required this.name,
    required this.subtitle,
    required this.description,
    required this.equipped,
    this.previewUrl = '',
    this.expiresAt,
    this.isPermanent = false,
  });

  /// 'badge' | 'avatar_frame' | 'postcard_theme' | 'profile_effect' | 'bubble_skin'
  final String kind;
  final String key;
  final String name;
  final String subtitle;
  final String description;
  final bool equipped;
  final String previewUrl;
  final DateTime? expiresAt;
  final bool isPermanent;
}

class _InvRing {
  const _InvRing({
    required this.key,
    required this.name,
    required this.price,
    required this.charmPts,
    required this.protectionPts,
    required this.story,
    required this.effect,
    required this.count,
    required this.partnerUsername,
    required this.partnerName,
  });

  final String key;
  final String name;
  final int price;
  final int charmPts;
  final int protectionPts;
  final String story;
  final String effect;
  final int count;
  final String partnerUsername;
  final String partnerName;
}

/// Clean, dark & light adaptive "My Inventory" screen modeled after the
/// sectioned 3-column pastel-tile design (Decorations + Relationship).
class MyInventoryScreen extends StatefulWidget {
  const MyInventoryScreen({
    super.key,
    this.highlightBadgeKey,
    this.initialFilter = 'All',
    this.httpClient,
  });

  /// Optional badge key (e.g. from Ingrid's "Decorate it now" DM card) to
  /// automatically highlight/open once loaded.
  final String? highlightBadgeKey;
  final String initialFilter;
  final http.Client? httpClient;

  @override
  State<MyInventoryScreen> createState() => _MyInventoryScreenState();
}

class _MyInventoryScreenState extends State<MyInventoryScreen> {
  static const _filters = [
    'All',
    'Badges',
    'Frames',
    'Postcards',
    'Effects',
    'Bubbles',
  ];

  late String _filter = widget.initialFilter;
  bool _loading = true;
  String? _error;
  User? _me;
  List<_InvDecoration> _decorations = const [];
  List<_InvRing> _rings = const [];
  bool _openedHighlight = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = widget.httpClient ?? http.Client();
    try {
      final user = await AuthService().getSavedUser();
      final token = await AuthService().getToken();
      final res = await client
          .get(
            ApiConfig.uri('/api/me/inventory'),
            headers: {
              'Accept': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode != 200) {
        throw Exception('Could not load inventory');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final equipped = (data['equipped'] as Map?) ?? const {};
      final activeFrame = (equipped['avatarFrame'] ?? '').toString().trim();
      final activePostcard =
          (equipped['postcardTheme'] ?? '').toString().trim();
      final activeEffect = (equipped['profileEffect'] ?? '').toString().trim();
      final activeBubble =
          (equipped['bubbleTheme'] ?? '').toString().trim().toLowerCase();

      final list = <_InvDecoration>[];

      // 1. Earned Achievement Pills (Badges)
      for (final raw in (data['badges'] as List? ?? const [])) {
        if (raw is! Map) continue;
        list.add(
          _InvDecoration(
            kind: 'badge',
            key: (raw['key'] ?? '').toString(),
            name: (raw['title'] ?? 'Achievement Pill').toString(),
            subtitle: 'Achievement Pill',
            description: (raw['description'] ?? '').toString(),
            equipped: raw['equipped'] == true,
            previewUrl: (raw['imageUrl'] ?? '').toString(),
            expiresAt: DateTime.tryParse((raw['expiresAt'] ?? '').toString())
                ?.toLocal(),
          ),
        );
      }

      // 2. Cosmetics (Frames, Postcards, Effects, Bubbles)
      for (final raw in (data['items'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final type = (raw['itemType'] ?? '').toString();
        final key = (raw['itemKey'] ?? '').toString();
        final name = (raw['itemName'] ?? key).toString();
        final preview = (raw['itemPreview'] ?? '').toString();
        final desc = (raw['description'] ?? '').toString();
        final isPermanent = raw['isPermanent'] == true;
        final exp = DateTime.tryParse((raw['expiresAt'] ?? '').toString())
            ?.toLocal();

        final (subtitle, isEq) = switch (type) {
          'avatar_frame' => ('Avatar Frame', activeFrame == key),
          'postcard_theme' => ('Postcard', activePostcard == key),
          'profile_effect' => ('Profile Effect', activeEffect == key),
          'bubble_skin' => (
              'Chat Bubble',
              activeBubble == key.toLowerCase(),
            ),
          _ => ('Decoration', false),
        };

        list.add(
          _InvDecoration(
            kind: type,
            key: key,
            name: name,
            subtitle: subtitle,
            description: desc,
            equipped: isEq,
            previewUrl: preview,
            expiresAt: exp,
            isPermanent: isPermanent,
          ),
        );
      }

      // 3. Relationship Rings
      final rings = <_InvRing>[];
      for (final raw in (data['relationship'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final ringKey = (raw['key'] ?? 'diamond').toString();
        final info = CoupleRing.byKey(ringKey);
        rings.add(
          _InvRing(
            key: ringKey,
            name: (raw['name'] ?? info.name).toString(),
            price: (raw['price'] as num?)?.toInt() ?? info.price,
            charmPts: (raw['charmPts'] as num?)?.toInt() ?? info.charmPts,
            protectionPts:
                (raw['protectionPts'] as num?)?.toInt() ?? info.protectionPts,
            story: (raw['story'] as String?) ?? info.story,
            effect: (raw['effect'] as String?) ?? info.effect,
            count: (raw['count'] as num?)?.toInt() ?? 1,
            partnerUsername: (raw['partnerUsername'] ?? '').toString(),
            partnerName: (raw['partnerName'] ?? '').toString(),
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _me = user;
        _decorations = list;
        _rings = rings;
        _loading = false;
      });

      final targetKey = widget.highlightBadgeKey?.trim().toLowerCase();
      if (!_openedHighlight && targetKey != null && targetKey.isNotEmpty) {
        _openedHighlight = true;
        final match = list
            .where((d) => d.kind == 'badge' && d.key.toLowerCase() == targetKey)
            .firstOrNull;
        if (match != null && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openDecorationSheet(match);
          });
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load your inventory. Pull down to retry.';
      });
    } finally {
      if (widget.httpClient == null) client.close();
    }
  }

  Future<String?> _toggleEquip(_InvDecoration item, bool equip) async {
    final client = widget.httpClient ?? http.Client();
    try {
      final token = await AuthService().getToken();
      final headers = {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      late final http.Response res;
      if (item.kind == 'badge') {
        res = await client.patch(
          ApiConfig.uri('/api/me/badges/equip'),
          headers: headers,
          body: jsonEncode({'badgeKey': item.key, 'equipped': equip}),
        );
      } else if (item.kind == 'avatar_frame') {
        res = await client.patch(
          ApiConfig.uri('/api/me/avatar-frame'),
          headers: headers,
          body: jsonEncode({'avatarFrame': equip ? item.key : 'none'}),
        );
      } else if (item.kind == 'postcard_theme') {
        res = await client.patch(
          ApiConfig.uri('/api/me/postcard-theme'),
          headers: headers,
          body: jsonEncode({'postcardTheme': equip ? item.key : 'none'}),
        );
      } else if (item.kind == 'profile_effect') {
        res = await client.patch(
          ApiConfig.uri('/api/me/profile-effect'),
          headers: headers,
          body: jsonEncode({'profileEffect': equip ? item.key : 'none'}),
        );
      } else if (item.kind == 'bubble_skin') {
        res = await client.patch(
          ApiConfig.uri('/api/me/bubble-theme'),
          headers: headers,
          body: jsonEncode({'bubbleTheme': equip ? item.key : ''}),
        );
      } else {
        return 'This item cannot be equipped yet.';
      }

      final body = jsonDecode(res.body);
      if (res.statusCode != 200 || (body is Map && body['ok'] == false)) {
        return (body is Map && body['error'] is String)
            ? body['error'] as String
            : 'Could not update decoration';
      }

      if (item.kind == 'avatar_frame') {
        equippedAdminFrameNotifier.value = equip ? item.key : 'none';
      }
      if (body is Map && body['user'] is Map<String, dynamic>) {
        final updatedUser =
            User.fromJson(body['user'] as Map<String, dynamic>);
        await AuthService().saveCurrentUser(updatedUser);
      }
      await _load();
      return null;
    } catch (_) {
      return 'Connection error. Please try again.';
    } finally {
      if (widget.httpClient == null) client.close();
    }
  }

  Future<void> _openDecorationSheet(_InvDecoration item) async {
    final rem = _remainingLabel(item.expiresAt, isPermanent: item.isPermanent);
    final sub = rem != null
        ? '${item.subtitle} · $rem'
        : (item.isPermanent ? '${item.subtitle} · Permanent' : item.subtitle);
    await showDecorationPreviewDialog(
      context,
      kind: item.kind,
      itemKey: item.key,
      title: item.name,
      subtitle: sub,
      description: item.description,
      previewUrl: item.previewUrl,
      liveUrl: item.previewUrl.isNotEmpty ? item.previewUrl : item.key,
      me: _me,
      actionLabel: item.equipped ? 'Remove from Profile' : 'Decorate Now',
      actionFilled: !item.equipped,
      onAction: () => _toggleEquip(item, !item.equipped),
    );
  }

  Future<void> _openRingSheet(_InvRing ring) async {
    await showRingDetailDialog(
      context,
      ringKey: ring.key,
      name: ring.name,
      story: ring.story,
      effect: ring.effect,
      charmPts: ring.charmPts,
      protectionPts: ring.protectionPts,
      me: _me,
      actionLabel: 'Use Ring (x${ring.count} in Inventory)',
      onAction: () async {
        final username = (_me?.username ?? '').trim();
        if (username.isEmpty) return 'Please sign in again.';
        final service = CoupleService();
        try {
          final st = await service.load(username);
          if (st?.couple == null) {
            return 'Open a mutual follower\'s profile and tap the ring icon beside their avatar to propose using this ring!';
          }
          await service.buyRing(
            CoupleRing(
              key: ring.key,
              name: ring.name,
              price: ring.price,
              charmPts: ring.charmPts,
              protectionPts: ring.protectionPts,
              story: ring.story,
              effect: ring.effect,
            ),
          );
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('${ring.name} moved to your Couple Ring Box!'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return null;
        } on CoupleException catch (e) {
          return e.message;
        }
      },
    );
  }

  List<_InvDecoration> get _filteredDecorations {
    return _decorations.where((item) {
      return switch (_filter) {
        'Badges' => item.kind == 'badge',
        'Frames' => item.kind == 'avatar_frame',
        'Postcards' => item.kind == 'postcard_theme',
        'Effects' => item.kind == 'profile_effect',
        'Bubbles' => item.kind == 'bubble_skin',
        _ => true,
      };
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E1015) : Colors.white;
    final text = isDark ? const Color(0xFFF3F4F6) : const Color(0xFF1F2937);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final filtered = _filteredDecorations;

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
          'My Inventory',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: text,
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: const Color(0xFF38BDF8),
        child: _loading && _decorations.isEmpty && _rings.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _decorations.isEmpty && _rings.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: MediaQuery.sizeOf(context).height * 0.55,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'SF Pro Rounded',
                                fontSize: 14,
                                color: muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      28 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      if (_rings.isNotEmpty) ...[
                        _OrnamentalSectionHeader(
                          title: 'Relationship',
                          accent: const Color(0xFF38BDF8),
                          textColor: text,
                        ),
                        const SizedBox(height: 14),
                        _ThreeColGrid(
                          children: [
                            for (final ring in _rings)
                              _RelationshipTile(
                                ring: ring,
                                isDark: isDark,
                                textColor: text,
                                mutedColor: muted,
                                onTap: () => _openRingSheet(ring),
                              ),
                          ],
                        ),
                        const SizedBox(height: 28),
                      ],
                      _OrnamentalSectionHeader(
                        title: 'Decorations',
                        accent: const Color(0xFF22C55E),
                        textColor: text,
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final f in _filters) ...[
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _filter = f);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _filter == f
                                          ? (isDark
                                              ? const Color(0xFF2563EB)
                                              : const Color(0xFF111827))
                                          : (isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.08)
                                              : const Color(0xFFF3F4F6)),
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Text(
                                      f,
                                      style: TextStyle(
                                        fontFamily: 'SF Pro Rounded',
                                        fontSize: 12.5,
                                        fontWeight: _filter == f
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _filter == f
                                            ? Colors.white
                                            : muted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (filtered.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 42),
                          child: Column(
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 42,
                                color: muted.withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _filter == 'All'
                                    ? 'No decorations in your inventory yet'
                                    : 'No $_filter owned yet',
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        _ThreeColGrid(
                          children: [
                            for (final item in filtered)
                              _DecorationTile(
                                item: item,
                                me: _me,
                                isDark: isDark,
                                textColor: text,
                                mutedColor: muted,
                                onTap: () => _openDecorationSheet(item),
                              ),
                          ],
                        ),
                    ],
                  ),
      ),
    );
  }
}

/// Centered section title flanked by delicate fading lines and tiny ring dots.
class _OrnamentalSectionHeader extends StatelessWidget {
  const _OrnamentalSectionHeader({
    required this.title,
    required this.accent,
    required this.textColor,
  });

  final String title;
  final Color accent;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    Widget side(bool left) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!left) _ringDot(),
            Container(
              width: 34,
              height: 1.4,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: left
                      ? [accent.withValues(alpha: 0.0), accent.withValues(alpha: 0.65)]
                      : [accent.withValues(alpha: 0.65), accent.withValues(alpha: 0.0)],
                ),
              ),
            ),
            if (left) _ringDot(),
          ],
        );

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        side(true),
        const SizedBox(width: 10),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
        const SizedBox(width: 10),
        side(false),
      ],
    );
  }

  Widget _ringDot() => Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: accent, width: 1.6),
        ),
      );
}

class _ThreeColGrid extends StatelessWidget {
  const _ThreeColGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final itemW = (constraints.maxWidth - gap * 2) / 3;
        return Wrap(
          spacing: gap,
          runSpacing: 16,
          children: [
            for (final child in children)
              SizedBox(width: itemW, child: child),
          ],
        );
      },
    );
  }
}

String? _remainingLabel(DateTime? expiresAt, {bool isPermanent = false}) {
  if (isPermanent || expiresAt == null) return null;
  final diff = expiresAt.difference(DateTime.now());
  if (diff.isNegative) return 'Expired';
  if (diff.inDays >= 1) {
    final d = diff.inDays;
    return d == 1 ? '1 day left' : '$d days left';
  }
  final h = diff.inHours.clamp(1, 23);
  return '${h}h left';
}

class _RelationshipTile extends StatelessWidget {
  const _RelationshipTile({
    required this.ring,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
  });

  final _InvRing ring;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final art = CoupleRingArt.of(ring.key);
    final tileBg = isDark ? art.tileBgDark : art.tileBgLight;
    return GestureDetector(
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
              decoration: BoxDecoration(
                color: tileBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Image(
                        image: art.ringImage,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                  if (art.isAnimated)
                    const Positioned(
                      left: 6,
                      top: 6,
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 13,
                        color: Color(0xFFFDE68A),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.48),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'X${ring.count}',
                        style: const TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 10,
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
            ring.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            art.badgeLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 11.5,
              color: mutedColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _DecorationTile extends StatelessWidget {
  const _DecorationTile({
    required this.item,
    required this.me,
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
  });

  final _InvDecoration item;
  final User? me;
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  Color _tileColor() {
    if (isDark) {
      return switch (item.kind) {
        'badge' => const Color(0xFF231F44),
        'avatar_frame' => const Color(0xFF182A3E),
        'postcard_theme' => const Color(0xFF331D30),
        'profile_effect' => const Color(0xFF322518),
        'bubble_skin' => const Color(0xFF162D27),
        _ => const Color(0xFF1E2230),
      };
    }
    return switch (item.kind) {
      'badge' => const Color(0xFFEDE9FE),
      'avatar_frame' => const Color(0xFFD8F3FF),
      'postcard_theme' => const Color(0xFFFDE8F0),
      'profile_effect' => const Color(0xFFFFEBD6),
      'bubble_skin' => const Color(0xFFDCFCE7),
      _ => const Color(0xFFF3F4F6),
    };
  }

  @override
  Widget build(BuildContext context) {
    final rem = _remainingLabel(item.expiresAt, isPermanent: item.isPermanent);
    return GestureDetector(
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
              decoration: BoxDecoration(
                color: _tileColor(),
                borderRadius: BorderRadius.circular(14),
                border: item.equipped
                    ? Border.all(
                        color: const Color(0xFF22C55E),
                        width: 1.8,
                      )
                    : null,
              ),
              child: Stack(
                children: [
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: StaticGridDecorationPreview(
                        kind: item.kind,
                        itemKey: item.key,
                        previewUrl: item.previewUrl,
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
                  if (rem != null)
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.56),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 9.5,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  rem,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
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
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor,
              height: 1.18,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            item.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 11.5,
              color: mutedColor,
            ),
          ),
        ],
      ),
    );
  }
}
