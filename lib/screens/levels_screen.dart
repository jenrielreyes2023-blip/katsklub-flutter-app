import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../models/levels.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/feed_service.dart';
import '../widgets/tasks/level_badges.dart';
import '../widgets/tasks/task_page_parts.dart';
import '../widgets/user_avatar_with_frame.dart';
import 'tasks_screen.dart';
import 'voice_room/voice_rooms_lobby_screen.dart';

/// Charm level (gifts received) and Active level (tasks) of a person.
class LevelsScreen extends StatefulWidget {
  const LevelsScreen({
    super.key,
    required this.user,
    this.initialTab = 0,
    this.loadUser,
  });

  final User user;
  final int initialTab;

  /// Gets the newest numbers; replaced in tests.
  final Future<User?> Function(String username)? loadUser;

  @override
  State<LevelsScreen> createState() => _LevelsScreenState();
}

class _LevelsScreenState extends State<LevelsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab,
  );
  late User _user = widget.user;
  bool _isMe = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final me = await AuthService().getSavedUser();
    if (!mounted) return;
    setState(() => _isMe = me?.id != null && me!.id == widget.user.id);
    final username = widget.user.username ?? '';
    if (username.isEmpty) return;
    try {
      final load = widget.loadUser ?? FeedService().loadUserProfile;
      final fresh = await load(username);
      if (mounted && fresh != null) setState(() => _user = fresh);
    } catch (_) {
      // The numbers from the profile stay
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return TaskTabPage(
      controller: _tabs,
      tabs: const ['Charm', 'Active'],
      children: [
        _LevelView(
          user: _user,
          progress: LevelProgress(charmLevelStarts, _user.charmPoints),
          unit: 'Charm',
          badge: (level, height) => CharmBadge(level: level, height: height),
          meaning: 'Charm shows how popular someone is. It goes up when people '
              'send gifts, and the badge appears next to the name in voice '
              'rooms.',
          howTitle: 'Receive gifts',
          howText: 'Every 5 coins of a gift adds 1 Charm',
          onGo: _isMe ? () => _open(const VoiceRoomsLobbyScreen()) : null,
        ),
        _LevelView(
          user: _user,
          progress: LevelProgress(activeLevelStarts, _user.exp),
          unit: 'EXP',
          badge: (level, height) => ActiveBadge(level: level, height: height),
          meaning: 'The Active level shows how much someone takes part in '
              'KatsKlub. It only goes up.',
          howTitle: 'Finish tasks',
          howText: 'Every Daily and Growth task gives EXP',
          onGo: _isMe ? () => _open(TasksScreen(user: _user)) : null,
        ),
      ],
    );
  }
}

class _LevelView extends StatelessWidget {
  const _LevelView({
    required this.user,
    required this.progress,
    required this.unit,
    required this.badge,
    required this.meaning,
    required this.howTitle,
    required this.howText,
    required this.onGo,
  });

  final User user;
  final LevelProgress progress;
  final String unit;
  final Widget Function(int level, double height) badge;
  final String meaning;
  final String howTitle;
  final String howText;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final levels = progress.starts.length;
    Widget heading(String text) => Padding(
          padding: EdgeInsets.fromLTRB(16.w, 22, 16.w, 6),
          child: Text(text, style: taskText(17, colors.text, FontWeight.w700)),
        );
    return CustomScrollView(
      key: PageStorageKey<String>(unit),
      slivers: [
        SliverToBoxAdapter(child: _head(colors)),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading('What it means'),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w),
                child: Text(
                  meaning,
                  style: taskText(14, colors.muted).copyWith(height: 1.45),
                ),
              ),
              heading('How to raise it'),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            howTitle,
                            style:
                                taskText(15.5, colors.text, FontWeight.w500),
                          ),
                          const SizedBox(height: 2),
                          Text(howText, style: taskText(13, colors.muted)),
                        ],
                      ),
                    ),
                    if (onGo != null) ...[
                      SizedBox(width: 14.w),
                      TaskButton(label: 'Go', onPressed: onGo),
                    ],
                  ],
                ),
              ),
              heading('All levels'),
            ],
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: 16.w),
          sliver: SliverList.builder(
            itemCount: (levels + 1) ~/ 2,
            itemBuilder: (context, row) => Row(
              children: [
                Expanded(child: _level(colors, row * 2 + 1)),
                SizedBox(width: 26.w),
                Expanded(
                  child: row * 2 + 2 <= levels
                      ? _level(colors, row * 2 + 2)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
        ),
      ],
    );
  }

  Widget _head(TaskColors colors) {
    return ColoredBox(
      color: colors.head,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 14, 16.w, 18),
        child: Column(
          children: [
            Row(
              children: [
                UserAvatarWithFrame(
                  avatarUrl: user.avatarUrl ?? '',
                  avatarFrame: user.avatarFrame,
                  initials: user.initials,
                  radius: 29,
                ),
                SizedBox(width: 13.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  taskText(18, colors.text, FontWeight.w700),
                            ),
                          ),
                          SizedBox(width: 8.w),
                          badge(progress.level, 20),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatCount(progress.value)} $unit',
                        style: taskText(14, colors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                badge(progress.level, 21),
                SizedBox(width: 10.w),
                Expanded(
                  child: TaskProgressBar(
                    value: progress.fraction,
                    height: 8,
                    track: colors.off,
                  ),
                ),
                if (!progress.isMax) ...[
                  SizedBox(width: 10.w),
                  badge(progress.level + 1, 21),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text.rich(
              progress.isMax
                  ? const TextSpan(text: 'Highest level reached')
                  : TextSpan(
                      children: [
                        TextSpan(
                          text: '${formatCount(progress.missing)} $unit',
                          style: taskText(13.5, colors.text, FontWeight.w700),
                        ),
                        TextSpan(text: ' to level ${progress.level + 1}'),
                      ],
                    ),
              style: taskText(13.5, colors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _level(TaskColors colors, int level) {
    final current = level == progress.level;
    return Container(
      height: 42,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                formatCount(progress.starts[level - 1]),
                style: taskText(
                  14,
                  current ? colors.accent : colors.muted,
                  current ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          badge(level, 19),
        ],
      ),
    );
  }
}
