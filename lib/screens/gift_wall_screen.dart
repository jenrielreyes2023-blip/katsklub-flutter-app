import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../models/gift_wall.dart';
import '../models/user.dart';
import '../models/voice_room.dart';
import '../services/gift_service.dart';
import '../widgets/gifts/gift_shelf.dart';
import '../widgets/smooth_bottom_sheet.dart';
import '../widgets/tasks/task_page_parts.dart';
import 'user_profile_screen.dart';

/// All gifts of the app on wooden shelves with what someone received of each.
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

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TaskTabPage(
        controller: _tabs,
        tabs: ['Gift Wall', if (widget.isOwner) ...['Received', 'Sent']],
        children: [
          _WallTab(
            user: widget.user,
            initialWall: widget.initialWall,
            service: _service,
          ),
          if (widget.isOwner)
            for (final kind in GiftHistoryKind.values)
              _HistoryTab(kind: kind, service: _service),
        ],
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

class _WallTab extends StatefulWidget {
  const _WallTab({
    required this.user,
    required this.initialWall,
    required this.service,
  });

  final User user;
  final GiftWall? initialWall;
  final GiftService service;

  @override
  State<_WallTab> createState() => _WallTabState();
}

class _WallTabState extends State<_WallTab> with AutomaticKeepAliveClientMixin {
  late GiftWall? _wall = widget.initialWall;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    GiftWall? wall;
    String? error;
    try {
      wall = await widget.service.loadWall(widget.user.username ?? '');
    } on GiftException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _wall = wall ?? _wall;
      _error = error;
    });
  }

  void _showGift(GiftWall wall, VoiceRoomGift gift) =>
      SmoothBottomSheetRoute.show<void>(
        context,
        builder: (_) => _GiftSheet(wall: wall, gift: gift),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = TaskColors.of(context);
    final wall = _wall;
    if (wall == null) return _Waiting(error: _error, onRetry: _load);
    if (wall.hidden) {
      return const _Message('Follow this private account to see its gifts');
    }
    final gifts = wall.shelves;
    return RefreshIndicator(
      color: colors.accent,
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          children: [
            _WallHead(user: widget.user, wall: wall),
            // Behind the pictures, so no line can show between two of them
            ColoredBox(
              color: ShelfColors.of(context).wood,
              child: Column(
                children: [
                  const AspectRatio(
                    aspectRatio: 393 / 50,
                    child: ShelfPicture(ShelfPart.crown),
                  ),
                  for (var i = 0; i < gifts.length; i += 3)
                    RepaintBoundary(
                      child: GiftShelfRow(
                        wall: wall,
                        gifts: gifts.skip(i).take(3).toList(),
                        onTap: (gift) => _showGift(wall, gift),
                      ),
                    ),
                  const AspectRatio(
                    aspectRatio: 393 / 19.6,
                    child: ShelfPicture(ShelfPart.base),
                  ),
                ],
              ),
            ),
            SizedBox(height: 28 + MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}

class _WallHead extends StatelessWidget {
  const _WallHead({required this.user, required this.wall});

  final User user;
  final GiftWall wall;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final name = user.fullName?.trim().isNotEmpty ?? false
        ? user.fullName!.trim()
        : user.username ?? '';
    final person = GiftPerson(
      username: user.username ?? '',
      fullName: name,
      avatarUrl: user.avatarUrl ?? '',
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 16, 16.w, 16),
      child: Row(
        children: [
          PersonPicture(person: person, radius: 26),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: taskText(17, colors.text, FontWeight.w700),
                ),
                Text(
                  wall.pieces == 1
                      ? '1 gift received'
                      : '${formatCount(wall.pieces)} gifts received',
                  style: taskText(14, colors.muted, FontWeight.w500),
                ),
              ],
            ),
          ),
          SizedBox(width: 12.w),
          Semantics(
            label: '${wall.stars} of ${wall.maxStars} stars',
            excludeSemantics: true,
            child: Row(
              children: [
                const GiftStar(size: 24),
                const SizedBox(width: 6),
                Text.rich(
                  TextSpan(
                    text: '${wall.stars}',
                    style: taskText(20, colors.text, FontWeight.w900),
                    children: [
                      TextSpan(
                        text: ' / ${wall.maxStars}',
                        style: taskText(14, colors.muted, FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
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
          GiftPicture(gift: gift, size: 150),
          const SizedBox(height: 16),
          Text(gift.name, style: taskText(20, colors.text, FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            count == 0 ? 'Not received yet' : 'Received ${formatCount(count)}',
            style: taskText(15, colors.muted, FontWeight.w500),
          ),
          const SizedBox(height: 16),
          GiftStars(
            stars: stars,
            max: wall.starSteps.length,
            size: 30,
            off: colors.line,
          ),
          const SizedBox(height: 16),
          if (next != null) ...[
            TaskProgressBar(
              value: count / next,
              height: 6,
              track: colors.line,
            ),
            const SizedBox(height: 8),
            Text(
              '${formatCount(missing)} more for the next star',
              style: taskText(14, colors.muted, FontWeight.w500),
            ),
          ] else
            Text(
              'All stars collected',
              style: taskText(14, colors.muted, FontWeight.w500),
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
                    PersonPicture(person: sender, radius: 20),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sender.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: taskText(15, colors.text, FontWeight.w700),
                          ),
                          Text(
                            'Gave this gift the most',
                            style: taskText(13, colors.muted),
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
    if (items == null) return _Waiting(error: _error, onRetry: _load);
    if (items.isEmpty) {
      return _Message(
        _sent
            ? 'Gifts you send in voice rooms are listed here'
            : 'Gifts you receive in voice rooms are listed here',
      );
    }
    return RefreshIndicator(
      color: colors.accent,
      onRefresh: _load,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
            bottom: 24 + MediaQuery.paddingOf(context).bottom,
          ),
          itemCount: items.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return _HistoryHead(total: _total, sent: _sent);
            if (index == items.length + 1) return _foot(colors);
            final item = items[index - 1];
            final day = DateUtils.dateOnly(item.at);
            final newDay = index == 1 ||
                DateUtils.dateOnly(items[index - 2].at) != day;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (newDay)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 16, 16.w, 4),
                    child: Text(
                      _dayName(context, day),
                      style: taskText(13, colors.muted, FontWeight.w700),
                    ),
                  ),
                _HistoryRow(record: item, sent: _sent),
              ],
            );
          },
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

  static String _dayName(BuildContext context, DateTime day) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (day == today) return 'Today';
    if (day == DateUtils.addDaysToDate(today, -1)) return 'Yesterday';
    final words = MaterialLocalizations.of(context);
    return day.year == today.year
        ? words.formatShortMonthDay(day)
        : words.formatShortDate(day);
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
      padding: EdgeInsets.fromLTRB(16.w, 18, 16.w, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${formatCount(total)} ${total == 1 ? 'gift' : 'gifts'} '
            '${sent ? 'sent' : 'received'}',
            style: taskText(20, colors.text, FontWeight.w700),
          ),
          Text(
            'Only you can see this list',
            style: taskText(14, colors.muted),
          ),
        ],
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
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(record.at));
    return InkWell(
      onTap: person == null ? null : () => _openProfile(context, person),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 9),
        child: Row(
          children: [
            PersonPicture(person: person, radius: 22),
            SizedBox(width: 12.w),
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
                      15,
                      person == null ? colors.muted : colors.text,
                      FontWeight.w700,
                    ),
                  ),
                  Text(
                    record.isPrivate
                        ? '${record.giftName}, private'
                        : record.giftName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: taskText(14, colors.muted),
                  ),
                ],
              ),
            ),
            SizedBox(width: 10.w),
            if (gift != null)
              GiftPicture(gift: gift, size: 42, alignment: Alignment.center),
            // The same width in every row keeps the gifts in one line
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: 62.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '×${formatCount(record.quantity)}',
                    style: taskText(16, colors.text, FontWeight.w700),
                  ),
                  Text(time, style: taskText(12, colors.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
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
                Text(error!, style: taskText(15, colors.muted)),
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
            style: taskText(16, TaskColors.of(context).muted, FontWeight.w500),
          ),
        ),
      );
}
