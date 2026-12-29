import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../models/levels.dart';
import '../models/task_status.dart';
import '../models/user.dart';
import '../services/task_service.dart';
import '../widgets/daily_rewards_overlay.dart';
import '../widgets/profile/profile_achievements.dart';
import '../widgets/smooth_bottom_sheet.dart';
import '../widgets/tasks/embedded_images.dart';
import '../widgets/tasks/level_badges.dart';
import '../widgets/tasks/task_page_parts.dart';
import 'app_shell.dart';
import 'create_post_screen.dart';
import 'create_story_screen.dart';
import 'jackaroo_lobby_screen.dart';
import 'levels_screen.dart';
import 'shop_screen.dart';
import 'uno_lobby_screen.dart';
import 'user_relations_screen.dart';
import 'voice_room/voice_rooms_lobby_screen.dart';

/// Daily and Growth tasks, with a chest for every step of today's activeness,
/// and the badges that can be earned.
class TasksScreen extends StatefulWidget {
  const TasksScreen({
    super.key,
    required this.user,
    this.service,
    this.initialTab = 0,
  });

  static const badgesTab = 2;

  final User user;
  final int initialTab;
  final TaskService? service;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabs = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.initialTab,
  );
  late final TaskService _service = widget.service ?? TaskService();
  Timer? _clock;
  String? _error;
  String? _claiming;
  bool _loading = false;
  List<BadgeGoal>? _badges;
  String? _badgesError;
  bool _loadingBadges = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => _tick());
    _load();
    _tabs.addListener(_onTab);
    _onTab();
  }

  void _onTab() {
    if (_tabs.index == TasksScreen.badgesTab && _badges == null) _loadBadges();
  }

  Future<void> _loadBadges() async {
    if (_loadingBadges) return;
    _loadingBadges = true;
    List<BadgeGoal>? badges;
    String? error;
    try {
      badges = await _service.loadBadges();
    } on TaskException catch (e) {
      error = e.message;
    } finally {
      _loadingBadges = false;
    }
    if (!mounted) return;
    setState(() {
      _badges = badges ?? _badges;
      _badgesError = error;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  // Keeps the countdown right and brings the new tasks when the day changes
  void _tick() {
    if (!mounted) return;
    final reset = TaskService.statusNotifier.value?.nextResetAt;
    if (reset != null && !DateTime.now().isBefore(reset)) {
      _load();
    } else {
      setState(() {});
    }
  }

  Future<void> _load() async {
    // Only once the tab was opened
    if (_badges != null) unawaited(_loadBadges());
    if (_loading) return;
    _loading = true;
    String? error;
    try {
      await _service.load();
    } on TaskException catch (e) {
      error = e.message;
    } finally {
      _loading = false;
    }
    if (mounted) setState(() => _error = error);
  }

  Future<void> _claim(TaskKind kind, String key) async {
    if (_claiming != null) return;
    HapticFeedback.lightImpact();
    final before = TaskService.statusNotifier.value?.exp ?? 0;
    setState(() => _claiming = key);
    try {
      final reward = await _service.claim(kind, key);
      if (!mounted) return;
      final level = activeLevelFor(TaskService.statusNotifier.value?.exp ?? 0);
      final gained = [
        if (reward.coins > 0) '+${reward.coins} coins',
        if (reward.exp > 0) '+${reward.exp} EXP',
      ].join('   ');
      _say(
        level > activeLevelFor(before)
            ? '$gained\nYou reached Active level $level'
            : gained,
      );
    } on TaskException catch (e) {
      if (!mounted) return;
      _say(e.message);
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _claiming = null);
    }
  }

  void _say(String message) {
    final colors = TaskColors.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          backgroundColor: colors.text,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          content: Text(
            message,
            textAlign: TextAlign.center,
            style: taskText(14, colors.page, FontWeight.w700),
          ),
        ),
      );
  }

  Future<void> _open(Widget screen) => Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => screen));

  /// What the Go button does, or null for a page this version does not know.
  Future<void> Function()? _goAction(String go) => switch (go) {
        'check_in' => () => DailyRewardsOverlay.show(context),
        'voice_rooms' => () => _open(const VoiceRoomsLobbyScreen()),
        'uno' => () => _open(UnoLobbyScreen(user: widget.user)),
        'jackaroo' => () => _open(JackarooLobbyScreen(user: widget.user)),
        'shop' => () => _open(const ShopScreen()),
        'charm' => () => _open(LevelsScreen(user: widget.user)),
        'people' => () => _open(
              UserRelationsScreen(
                username: widget.user.username ?? '',
                isOwnProfile: true,
                showListFollowers: true,
                showListFollowing: true,
                currentUser: widget.user,
                initialTabIndex: 2,
              ),
            ),
        'feed' => () async {
            Navigator.of(context).popUntil((route) => route.isFirst);
            AppShell.openHomeTab();
          },
        'create' => _create,
        _ => null,
      };

  Future<void> _create() async {
    Widget? screen;
    await KatsBottomSheet.showMenu<void>(
      context,
      items: [
        KatsSheetItem(
          title: 'Create post',
          icon: Icons.edit_outlined,
          onTap: () {
            screen = CreatePostScreen(user: widget.user);
            Navigator.of(context).pop();
          },
        ),
        KatsSheetItem(
          title: 'Create story',
          icon: Icons.auto_stories_outlined,
          onTap: () {
            screen = CreateStoryScreen(user: widget.user);
            Navigator.of(context).pop();
          },
        ),
      ],
    );
    if (screen != null && mounted) await _open(screen!);
  }

  Future<void> _go(Future<void> Function() action) async {
    await action();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TaskStatus?>(
      valueListenable: TaskService.statusNotifier,
      builder: (context, status, _) => TaskTabPage(
        controller: _tabs,
        tabs: const ['Daily', 'Growth', 'Badges'],
        dots: [status?.hasDailyClaim ?? false, status?.hasGrowthClaim ?? false],
        trailing: status == null
            ? null
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    _open(LevelsScreen(user: widget.user, initialTab: 1)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: ActiveBadge(
                    level: activeLevelFor(status.exp),
                    height: 22,
                  ),
                ),
              ),
        children: [
          _page(status, TaskKind.daily),
          _page(status, TaskKind.growth),
          _badgesPage(),
        ],
      ),
    );
  }

  Widget _badgesPage() {
    final colors = TaskColors.of(context);
    final badges = _badges;
    if (badges == null) {
      return _badgesError == null
          ? Center(child: CircularProgressIndicator(color: colors.accent))
          : _LoadError(
              message: _badgesError!,
              onRetry: () {
                setState(() => _badgesError = null);
                _loadBadges();
              },
            );
    }
    final lengths = {for (final b in badges) b.days}.toList();
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.page,
      onRefresh: _loadBadges,
      child: ListView(
        key: const PageStorageKey<String>('badges'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          for (final days in lengths) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(16.w, 20, 16.w, 2),
              child: Text(
                'Stays ${_daysText(days)} on your profile',
                style: taskText(17, colors.text, FontWeight.w700),
              ),
            ),
            for (final badge in badges.where((b) => b.days == days))
              _BadgeRow(
                key: ValueKey(badge.key),
                badge: badge,
                last: badge == badges.lastWhere((b) => b.days == days),
                onGo: switch (_goAction(badge.go)) {
                  final action? => () => _go(action),
                  null => null,
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _page(TaskStatus? status, TaskKind kind) {
    final colors = TaskColors.of(context);
    if (status == null) {
      return _error == null
          ? Center(child: CircularProgressIndicator(color: colors.accent))
          : _LoadError(
              message: _error!,
              onRetry: () {
                setState(() => _error = null);
                _load();
              },
            );
    }
    final tasks = [...(kind == TaskKind.daily ? status.daily : status.growth)];
    int order(TaskItem t) => switch (t.state) {
          TaskState.claimable => 0,
          TaskState.open => 1,
          TaskState.done => 2,
        };
    final sorted = [
      for (var i = 0; i < 3; i++) ...tasks.where((t) => order(t) == i),
    ];
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.page,
      onRefresh: _load,
      child: ListView(
        key: PageStorageKey<TaskKind>(kind),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          if (kind == TaskKind.daily)
            _DailyHead(
              status: status,
              claiming: _claiming,
              onOpen: (chest) => _claim(TaskKind.daily, chest.key),
            ),
          for (var i = 0; i < sorted.length; i++)
            _TaskRow(
              key: ValueKey(sorted[i].key),
              task: sorted[i],
              last: i == sorted.length - 1,
              busy: _claiming == sorted[i].key,
              onClaim: () => _claim(kind, sorted[i].key),
              onGo: switch (_goAction(sorted[i].go)) {
                final action? => () => _go(action),
                null => null,
              },
            ),
        ],
      ),
    );
  }
}

String _daysText(int days) => switch (days) {
      1 => '1 day',
      7 => '1 week',
      _ => '$days days',
    };

class _BadgeRow extends StatelessWidget {
  const _BadgeRow({
    super.key,
    required this.badge,
    required this.last,
    required this.onGo,
  });

  final BadgeGoal badge;
  final bool last;
  final VoidCallback? onGo;

  static String _left(Duration left) => left.inDays > 0
      ? '${left.inDays}d ${left.inHours % 24}h'
      : left.inHours > 0
          ? '${left.inHours}h ${left.inMinutes % 60}m'
          : '${left.inMinutes + 1}m';

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final left = badge.timeLeft(DateTime.now());
    final unit = badge.unit.isEmpty ? '' : ' ${badge.unit}';
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 16.w),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: colors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label: badge.title,
                  image: true,
                  child: EarnedBadge(badgeKey: badge.key, height: 32),
                ),
                const SizedBox(height: 7),
                Text(badge.description, style: taskText(13.5, colors.text)),
                const SizedBox(height: 7),
                if (left != null)
                  Text(
                    'On your profile, ${_left(left)} left',
                    style: taskText(13, colors.accent, FontWeight.w700),
                  )
                else ...[
                  SizedBox(
                    width: 170.w,
                    child: TaskProgressBar(
                      value: badge.target > 0
                          ? badge.progress / badge.target
                          : 0,
                      height: 4,
                      track: colors.line,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${formatCount(badge.progress)}'
                    ' / ${formatCount(badge.target)}$unit',
                    style: taskText(13, colors.muted),
                  ),
                ],
              ],
            ),
          ),
          if (left == null && onGo != null) ...[
            SizedBox(width: 14.w),
            TaskButton(label: 'Go', onPressed: onGo),
          ],
        ],
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 32.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: taskText(15, TaskColors.of(context).muted),
              ),
              const SizedBox(height: 16),
              TaskButton(label: 'Try again', onPressed: onRetry),
            ],
          ),
        ),
      );
}

class _DailyHead extends StatelessWidget {
  const _DailyHead({
    required this.status,
    required this.claiming,
    required this.onOpen,
  });

  final TaskStatus status;
  final String? claiming;
  final ValueChanged<TaskChest> onOpen;

  String? get _resetsIn {
    final reset = status.nextResetAt;
    if (reset == null) return null;
    final left = reset.difference(DateTime.now());
    if (left.isNegative) return 'now';
    final hours = left.inHours;
    final minutes = left.inMinutes % 60;
    return hours > 0 ? '${hours}h ${minutes}m' : '${minutes + 1}m';
  }

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final resetsIn = _resetsIn;
    return ColoredBox(
      color: colors.head,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 12, 16.w, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12.w,
              children: [
                Text('Activeness today', style: taskText(13, colors.muted)),
                if (resetsIn != null)
                  Text(
                    'Resets in $resetsIn',
                    style: taskText(13, colors.muted),
                  ),
              ],
            ),
            Text.rich(
              TextSpan(
                text: '${status.points}',
                children: [
                  TextSpan(
                    text: ' / ${status.maxPoints}',
                    style: taskText(15, colors.muted, FontWeight.w500)
                        .copyWith(letterSpacing: 0),
                  ),
                ],
              ),
              style: taskText(34, colors.text, FontWeight.w700)
                  .copyWith(height: 1.2, letterSpacing: -0.5),
            ),
            const SizedBox(height: 10),
            _ChestTrail(status: status, claiming: claiming, onOpen: onOpen),
          ],
        ),
      ),
    );
  }
}

/// The chests of the day with paw prints between them, coloured up to today's
/// activeness.
class _ChestTrail extends StatelessWidget {
  const _ChestTrail({
    required this.status,
    required this.claiming,
    required this.onOpen,
  });

  final TaskStatus status;
  final String? claiming;
  final ValueChanged<TaskChest> onOpen;

  static const _printsPerGap = 2;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final chests = status.chests;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < chests.length; i++) ...[
          if (i > 0)
            Expanded(
              child: SizedBox(
                height: 62,
                child: CustomPaint(
                  painter: _PrintsPainter(
                    on: colors.accent,
                    off: colors.off,
                    filled: [
                      for (var k = 1; k <= _printsPerGap; k++)
                        status.points >=
                            chests[i - 1].points +
                                (chests[i].points - chests[i - 1].points) *
                                    k /
                                    (_printsPerGap + 1),
                    ],
                  ),
                ),
              ),
            ),
          _Chest(
            chest: chests[i],
            image: taskChestImages[i.clamp(0, taskChestImages.length - 1)],
            busy: claiming == chests[i].key,
            onOpen: () => onOpen(chests[i]),
          ),
        ],
      ],
    );
  }
}

class _PrintsPainter extends CustomPainter {
  const _PrintsPainter({
    required this.on,
    required this.off,
    required this.filled,
  });

  final Color on;
  final Color off;
  final List<bool> filled;

  @override
  void paint(Canvas canvas, Size size) {
    const paw = 13.0;
    for (var i = 0; i < filled.length; i++) {
      final x = size.width * (i + 1) / (filled.length + 1);
      final y = size.height / 2 + (i.isEven ? -3 : 7);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(1.5708); // walking to the right
      drawPaw(
        canvas,
        Rect.fromCenter(center: Offset.zero, width: paw, height: paw),
        filled[i] ? on : off,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PrintsPainter oldDelegate) => true;
}

class _Chest extends StatelessWidget {
  const _Chest({
    required this.chest,
    required this.image,
    required this.busy,
    required this.onOpen,
  });

  final TaskChest chest;
  final ImageProvider image;
  final bool busy;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final ready = chest.state == TaskState.claimable;
    final opened = chest.state == TaskState.done;
    return Semantics(
      button: ready,
      label: 'Chest at ${chest.points} activeness, ${chest.coins} coins',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: ready && !busy ? onOpen : null,
        child: SizedBox(
          width: 62,
          child: Column(
            children: [
              Opacity(
                opacity: opened || busy ? 0.38 : 1,
                child: Image(
                  image: image,
                  width: 62,
                  height: 62,
                  gaplessPlayback: true,
                ),
              ),
              Text(
                ready
                    ? 'Open'
                    : opened
                        ? 'Opened'
                        : '${chest.points}',
                maxLines: 1,
                style: taskText(
                  12.5,
                  ready ? colors.accent : colors.muted,
                  ready ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    super.key,
    required this.task,
    required this.last,
    required this.busy,
    required this.onClaim,
    required this.onGo,
  });

  final TaskItem task;
  final bool last;
  final bool busy;
  final VoidCallback onClaim;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final done = task.state == TaskState.done;
    final steps = task.target > 1 && !done;
    final unit = task.unit.isEmpty ? '' : ' ${task.unit}';
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 16.w),
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border:
            last ? null : Border(bottom: BorderSide(color: colors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: task.title,
                    children: [
                      if (steps)
                        TextSpan(
                          text: '  ${formatCount(task.progress)}'
                              '/${formatCount(task.target)}$unit',
                          style: taskText(13.5, colors.muted),
                        ),
                    ],
                  ),
                  style: taskText(15.5, colors.text, FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(task.description, style: taskText(13, colors.muted)),
                if (steps && task.state == TaskState.open) ...[
                  const SizedBox(height: 9),
                  SizedBox(
                    width: 150.w,
                    child: TaskProgressBar(
                      value: task.progress / task.target,
                      height: 4,
                      track: colors.line,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16.w,
                  runSpacing: 4,
                  children: [
                    if (task.coins > 0)
                      _Reward(
                        icon: const KatsCoinIcon(size: 17),
                        text: '${task.coins}',
                      ),
                    if (task.points > 0)
                      _Reward(
                        icon: PawIcon(size: 17, color: colors.accent),
                        text: '${task.points}',
                      )
                    else if (task.exp > 0)
                      _Reward(text: '${task.exp} EXP'),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: 14.w),
          switch (task.state) {
            TaskState.claimable => TaskButton(
                label: 'Claim',
                filled: true,
                busy: busy,
                onPressed: onClaim,
              ),
            TaskState.open when onGo != null =>
              TaskButton(label: 'Go', onPressed: onGo),
            TaskState.open => const SizedBox.shrink(),
            TaskState.done => ConstrainedBox(
                constraints: BoxConstraints(minWidth: 72.w),
                child: Text(
                  'Done',
                  textAlign: TextAlign.center,
                  style: taskText(14, colors.muted, FontWeight.w500),
                ),
              ),
          },
        ],
      ),
    );
  }
}

class _Reward extends StatelessWidget {
  const _Reward({this.icon, required this.text});

  final Widget? icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[icon!, const SizedBox(width: 5)],
          Text(
            text,
            style: taskText(13, TaskColors.of(context).text, FontWeight.w500),
          ),
        ],
      );
}
