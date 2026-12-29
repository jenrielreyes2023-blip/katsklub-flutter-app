import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../models/gift_wall.dart';
import '../models/levels.dart';
import '../models/user.dart';
import '../models/voice_room.dart';
import '../services/gift_service.dart';
import '../widgets/gifts/gift_parts.dart';
import '../widgets/smooth_bottom_sheet.dart';
import '../widgets/tasks/level_badges.dart';
import '../widgets/tasks/task_page_parts.dart';
import '../widgets/user_avatar_with_frame.dart';
import 'user_profile_screen.dart';

/// All gifts of the app on cards with what someone received of each.
/// The owner also gets the list of single gifts, which nobody else can open.
class GiftWallScreen extends StatefulWidget {
  const GiftWallScreen({
    super.key,
    required this.user,
    required this.isOwner,
    this.initialWall,
    this.initialTab = 0,
    this.service,
  });

  static const receivedTab = 1;
  static const sentTab = 2;

  final User user;
  final bool isOwner;
  final GiftWall? initialWall;
  final int initialTab;
  final GiftService? service;

  @override
  State<GiftWallScreen> createState() => _GiftWallScreenState();
}

class _GiftWallScreenState extends State<GiftWallScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: widget.isOwner ? 3 : 1,
    vsync: this,
    initialIndex: widget.isOwner ? widget.initialTab : 0,
  );
  late final GiftService _service = widget.service ?? GiftService();
  late GiftWall? _wall = widget.initialWall;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    GiftWall? wall;
    String? error;
    try {
      wall = await _service.loadWall(widget.user.username ?? '');
    } on GiftException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _wall = wall ?? _wall;
      _error = error;
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: TaskColors.of(context).page,
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: _GiftHeader(
                user: widget.user,
                wall: _wall,
                controller: _tabs,
                tabs: ['Gift Wall', if (widget.isOwner) ...['Received', 'Sent']],
              ),
            ),
          ],
          body: TabBarView(
            controller: _tabs,
            children: [
              _WallTab(wall: _wall, error: _error, onLoad: _load),
              if (widget.isOwner)
                for (final kind in GiftHistoryKind.values)
                  _HistoryTab(kind: kind, service: _service),
            ],
          ),
        ),
      );
}

void _openProfile(BuildContext context, GiftPerson person) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => UserProfileScreen(
          username: person.username,
          seedFullName: person.fullName,
          seedAvatarUrl: person.avatarUrl,
        ),
      ),
    );

/// Velvet curtain with the owner, the collection and the way to the next Charm
/// level. Folds away while scrolling, the tabs stay.
class _GiftHeader extends StatelessWidget {
  const _GiftHeader({
    required this.user,
    required this.wall,
    required this.controller,
    required this.tabs,
  });

  static const _bar = 48.0;
  static const _tabBar = 44.0;
  static const _content = 190.0;

  /// Part of the page that the folded header covers.
  static double pinnedHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + _bar + _tabBar;

  final User user;
  final GiftWall? wall;
  final TabController controller;
  final List<String> tabs;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return SliverAppBar(
      pinned: true,
      toolbarHeight: _bar,
      expandedHeight: _bar + _content + _tabBar,
      backgroundColor: const Color(0xFF121A4E),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      centerTitle: false,
      titleSpacing: 0,
      leading: IconButton(
        tooltip: 'Back',
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(
          Icons.arrow_back_rounded,
          size: 22,
          color: Colors.white,
        ),
      ),
      title: Text(
        'Gifts',
        style: taskText(16, Colors.white, FontWeight.w700)
            .copyWith(shadows: _shadow),
      ),
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          final hidden = top + _bar + _content + _tabBar - box.maxHeight;
          return ClipRect(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image(
                    image: giftWallImage(giftWallUrl('header')),
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => const SizedBox.expand(),
                  ),
                ),
                Positioned(
                  left: 16.w,
                  right: 16.w,
                  top: top + _bar - hidden,
                  height: _content,
                  child: Opacity(
                    opacity: (1 - hidden / (_content * .55)).clamp(0.0, 1.0),
                    child: _HeaderContent(user: user, wall: wall),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(_tabBar),
        child: Container(
          height: _tabBar,
          width: double.infinity,
          decoration: BoxDecoration(
            color: colors.page,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          alignment: Alignment.centerLeft,
          child: TabBar(
            controller: controller,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            indicatorColor: colors.accent,
            indicatorSize: TabBarIndicatorSize.label,
            indicatorWeight: 2,
            labelPadding: EdgeInsets.symmetric(horizontal: 12.w),
            labelColor: colors.text,
            unselectedLabelColor: colors.muted,
            labelStyle: taskText(13.5, colors.text, FontWeight.w700),
            unselectedLabelStyle: taskText(13.5, colors.muted, FontWeight.w500),
            tabs: [for (final tab in tabs) Tab(height: 40, text: tab)],
          ),
        ),
      ),
    );
  }

  static const _shadow = [
    Shadow(color: Color(0xB3050A2A), blurRadius: 6, offset: Offset(0, 1)),
  ];
}

class _HeaderContent extends StatelessWidget {
  const _HeaderContent({required this.user, required this.wall});

  static const _soft = Color(0xFFB9C3EE);

  final User user;
  final GiftWall? wall;

  @override
  Widget build(BuildContext context) {
    final name = user.fullName?.trim().isNotEmpty ?? false
        ? user.fullName!.trim()
        : user.username ?? '';
    final charm = LevelProgress(charmLevelStarts, user.charmPoints);
    return Column(
      children: [
        SizedBox(
          height: 58,
          child: Row(
            children: [
              UserAvatarWithFrame(
                avatarUrl: user.avatarUrl ?? '',
                avatarFrame: user.avatarFrame,
                radius: 20,
                initials: name.characters.firstOrNull ?? '?',
                preserveLayoutFootprint: false,
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: taskText(14, Colors.white, FontWeight.w700)
                      .copyWith(shadows: _GiftHeader._shadow),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Container(
          height: 116,
          padding: EdgeInsets.fromLTRB(14.w, 12, 14.w, 11),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xE02A3F86), Color(0xE6111840)],
            ),
            border: Border.all(color: const Color(0x59B9C8FF), width: .8),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    _stat(
                      wall?.kinds,
                      VoiceRoomGift.availableGifts.length,
                      'Gifts',
                    ),
                    SizedBox(width: 30.w),
                    _stat(wall?.stars, wall?.maxStars, 'Stars'),
                    const Spacer(),
                    CharmBadge(level: charm.level, height: 24),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TaskProgressBar(
                value: charm.fraction,
                height: 4,
                track: const Color(0x66050922),
                color: const Color(0xFFFFC94D),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 15,
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          charm.isMax
                              ? 'Highest Charm level'
                              : '${formatCount(charm.missing)} more Charm to level up',
                          style: taskText(10.5, _soft, FontWeight.w500),
                        ),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Text(
                      formatCount(charm.value),
                      style: taskText(10.5, Colors.white, FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stat(int? value, int? max, String label) => Semantics(
        label: value == null ? label : '$value of $max $label',
        excludeSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  text: value == null ? '–' : '$value',
                  style: taskText(20, Colors.white, FontWeight.w900)
                      .copyWith(height: 1.15),
                  children: [
                    if (max != null)
                      TextSpan(
                        text: ' / $max',
                        style: taskText(11.5, _soft, FontWeight.w500),
                      ),
                  ],
                ),
              ),
              Text(label, style: taskText(11, _soft, FontWeight.w500)),
            ],
          ),
        ),
      );
}

/// Room for the header above the content of a tab.
class _HeaderSpace extends StatelessWidget {
  const _HeaderSpace();

  @override
  Widget build(BuildContext context) => SliverOverlapInjector(
        handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
      );
}

class _WallTab extends StatefulWidget {
  const _WallTab({
    required this.wall,
    required this.error,
    required this.onLoad,
  });

  final GiftWall? wall;
  final String? error;
  final Future<void> Function() onLoad;

  @override
  State<_WallTab> createState() => _WallTabState();
}

class _WallTabState extends State<_WallTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  void _showGift(GiftWall wall, VoiceRoomGift gift) =>
      SmoothBottomSheetRoute.show<void>(
        context,
        builder: (_) => _GiftSheet(wall: wall, gift: gift),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final wall = widget.wall;
    final gifts = wall?.sorted ?? const [];
    final Widget content;
    if (wall == null) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: _Waiting(error: widget.error, onRetry: widget.onLoad),
      );
    } else if (wall.hidden) {
      content = const SliverFillRemaining(
        hasScrollBody: false,
        child: _Message('Follow this private account to see its gifts'),
      );
    } else {
      content = SliverPadding(
        padding: EdgeInsets.fromLTRB(
          16.w,
          12,
          16.w,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: MediaQuery.sizeOf(context).width < 600 ? 4 : 6,
            mainAxisSpacing: 11,
            crossAxisSpacing: 8.w,
            childAspectRatio: GiftTile.aspect,
          ),
          delegate: SliverChildBuilderDelegate(
            childCount: gifts.length,
            (context, index) => GiftTile(
              wall: wall,
              gift: gifts[index],
              onTap: () => _showGift(wall, gifts[index]),
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      color: TaskColors.of(context).accent,
      edgeOffset: _GiftHeader.pinnedHeight(context),
      onRefresh: widget.onLoad,
      child: CustomScrollView(
        key: const PageStorageKey('gift-wall'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [const _HeaderSpace(), content],
      ),
    );
  }
}

/// One gift up close: how many, how far to the next star, who gave the most.
class _GiftSheet extends StatelessWidget {
  const _GiftSheet({required this.wall, required this.gift});

  final GiftWall wall;
  final VoiceRoomGift gift;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final count = wall.countOf(gift.id);
    final stars = wall.starsFor(count);
    final next = stars < wall.starSteps.length ? wall.starSteps[stars] : null;
    final missing = next == null ? 0 : next - count;
    final sender = wall.find(gift.id)?.topSender;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.page,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        24.w,
        28,
        24.w,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GiftPicture(gift: gift, size: 118),
          const SizedBox(height: 16),
          Text(gift.name, style: taskText(16, colors.text, FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            count == 0 ? 'Not received yet' : 'Received ${formatCount(count)}',
            style: taskText(12.5, colors.muted, FontWeight.w500),
          ),
          const SizedBox(height: 12),
          GiftStars(
            stars: stars,
            max: wall.starSteps.length,
            size: 24,
            off: colors.line,
          ),
          const SizedBox(height: 16),
          if (next != null) ...[
            TaskProgressBar(
              value: count / next,
              height: 4,
              track: colors.line,
            ),
            const SizedBox(height: 8),
            Text(
              '${formatCount(missing)} more for the next star',
              style: taskText(12, colors.muted, FontWeight.w500),
            ),
          ] else
            Text(
              'All stars collected',
              style: taskText(12, colors.muted, FontWeight.w500),
            ),
          if (sender != null) ...[
            const SizedBox(height: 16),
            Divider(height: 1, color: colors.line),
            InkWell(
              onTap: () {
                Navigator.of(context).pop();
                _openProfile(context, sender);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    PersonPicture(person: sender, radius: 18),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sender.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: taskText(13, colors.text, FontWeight.w700),
                          ),
                          Text(
                            'Gave this gift the most',
                            style: taskText(11.5, colors.muted),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: colors.muted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryTab extends StatefulWidget {
  const _HistoryTab({required this.kind, required this.service});

  final GiftHistoryKind kind;
  final GiftService service;

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab>
    with AutomaticKeepAliveClientMixin {
  List<GiftRecord>? _items;
  int _total = 0;
  String? _next;
  String? _error;
  bool _loadingMore = false;
  int _request = 0;

  @override
  bool get wantKeepAlive => true;

  bool get _sent => widget.kind == GiftHistoryKind.sent;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    GiftRecordPage? page;
    String? error;
    try {
      page = await widget.service.loadHistory(widget.kind);
    } on GiftException catch (e) {
      error = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _error = error;
      _loadingMore = false;
      if (page != null) {
        _items = page.items;
        _total = page.total ?? 0;
        _next = page.next;
      }
    });
  }

  Future<void> _loadMore() async {
    final before = _next;
    if (before == null || _loadingMore || _error != null) return;
    final request = _request;
    _loadingMore = true;
    GiftRecordPage? page;
    String? error;
    try {
      page = await widget.service.loadHistory(widget.kind, before: before);
    } on GiftException catch (e) {
      error = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _loadingMore = false;
      _error = error;
      if (page != null) {
        _items = [...?_items, ...page.items];
        _next = page.next;
      }
    });
  }

  bool _onScroll(ScrollNotification scroll) {
    if (scroll.metrics.extentAfter < 500) unawaited(_loadMore());
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = TaskColors.of(context);
    final items = _items;
    final Widget content;
    if (items == null) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: _Waiting(error: _error, onRetry: _load),
      );
    } else if (items.isEmpty) {
      content = SliverFillRemaining(
        hasScrollBody: false,
        child: _Message(
          _sent
              ? 'Gifts you send in voice rooms are listed here'
              : 'Gifts you receive in voice rooms are listed here',
        ),
      );
    } else {
      content = SliverPadding(
        padding: EdgeInsets.only(
          bottom: 24 + MediaQuery.paddingOf(context).bottom,
        ),
        sliver: SliverList.builder(
          itemCount: items.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return _HistoryHead(total: _total, sent: _sent);
            if (index == items.length + 1) return _foot(colors);
            return _HistoryRow(record: items[index - 1], sent: _sent);
          },
        ),
      );
    }
    return RefreshIndicator(
      color: colors.accent,
      edgeOffset: _GiftHeader.pinnedHeight(context),
      onRefresh: _load,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: CustomScrollView(
          key: PageStorageKey(widget.kind),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [const _HeaderSpace(), content],
        ),
      ),
    );
  }

  Widget _foot(TaskColors colors) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: TaskButton(
            label: 'Try again',
            onPressed: () {
              setState(() => _error = null);
              unawaited(_loadMore());
            },
          ),
        ),
      );
    }
    if (_next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: colors.accent,
          ),
        ),
      ),
    );
  }
}

class _HistoryHead extends StatelessWidget {
  const _HistoryHead({required this.total, required this.sent});

  final int total;
  final bool sent;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 10, 16.w, 6),
      child: Text.rich(
        TextSpan(
          text: '${formatCount(total)} ${total == 1 ? 'gift' : 'gifts'} '
              '${sent ? 'sent' : 'received'}',
          style: taskText(12, colors.text, FontWeight.w700),
          children: [
            TextSpan(
              text: '  Only you can see this list',
              style: taskText(11.5, colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.record, required this.sent});

  final GiftRecord record;
  final bool sent;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final person = record.person;
    final gift = giftById(record.giftId);
    return InkWell(
      onTap: person == null ? null : () => _openProfile(context, person),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8),
        child: Row(
          children: [
            if (sent) ...[
              Text('to', style: taskText(11.5, colors.muted, FontWeight.w600)),
              SizedBox(width: 10.w),
            ],
            PersonPicture(person: person, radius: 19),
            SizedBox(width: 11.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person?.fullName ??
                        (sent ? 'Receiver not recorded' : 'Deleted account'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: taskText(
                      13,
                      person == null ? colors.muted : colors.text,
                      FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${_when(context)}${record.isPrivate ? ', private' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: taskText(11, colors.muted),
                  ),
                ],
              ),
            ),
            SizedBox(width: 10.w),
            SizedBox(
              width: 104.w,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (gift != null)
                    GiftPicture(
                      gift: gift,
                      size: 32,
                      alignment: Alignment.center,
                    ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${record.giftName} ×${formatCount(record.quantity)}',
                      style: taskText(10.5, colors.accent, FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _when(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final day = record.at.year == DateTime.now().year
        ? words.formatShortMonthDay(record.at)
        : words.formatShortDate(record.at);
    return '$day, ${words.formatTimeOfDay(TimeOfDay.fromDateTime(record.at))}';
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.error, required this.onRetry});

  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    return Center(
      child: error == null
          ? CircularProgressIndicator(strokeWidth: 2.5, color: colors.accent)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error!, style: taskText(13, colors.muted)),
                const SizedBox(height: 14),
                TaskButton(label: 'Try again', onPressed: onRetry),
              ],
            ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 40.w),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: taskText(13, TaskColors.of(context).muted, FontWeight.w500),
          ),
        ),
      );
}
