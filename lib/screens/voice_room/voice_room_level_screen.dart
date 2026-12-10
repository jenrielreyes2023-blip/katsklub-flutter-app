import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import '../../config/api_config.dart';
import '../../models/voice_room.dart';
import '../../services/auth_service.dart';

class VoiceRoomLevelScreen extends StatefulWidget {
  const VoiceRoomLevelScreen({super.key, required this.room});

  final VoiceRoom room;

  @override
  State<VoiceRoomLevelScreen> createState() => _VoiceRoomLevelScreenState();
}

class _VoiceRoomLevelScreenState extends State<VoiceRoomLevelScreen>
    with SingleTickerProviderStateMixin {
  static const List<int> _kRoomLevelThresholds = [
    0,
    8000,
    30000,
    100000,
    300000,
    800000,
    2000000,
    4800000,
    11000000,
    24000000,
  ];

  static const List<_RoomLevelPerkRow> _kLevelPerks = [
    _RoomLevelPerkRow(level: 1, expLabel: '-', admins: 3, recCards: 2, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 2, expLabel: '8k', admins: 4, recCards: 2, background: 'Club', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 3, expLabel: '30k', admins: 5, recCards: 2, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 4, expLabel: '100k', admins: 6, recCards: 2, background: 'Golden Party', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 5, expLabel: '300k', admins: 7, recCards: 3, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 6, expLabel: '800k', admins: 8, recCards: 3, background: 'Stars of a different world', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 7, expLabel: '2000k', admins: 9, recCards: 4, background: '-', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 8, expLabel: '4800k', admins: 10, recCards: 4, background: 'Future City', hasGuestSeat: false),
    _RoomLevelPerkRow(level: 9, expLabel: '11000k', admins: 12, recCards: 5, background: '-', hasGuestSeat: true),
    _RoomLevelPerkRow(level: 10, expLabel: '24000k', admins: 15, recCards: 5, background: 'Custom background', hasGuestSeat: true),
  ];

  late final TabController _tabController;
  bool _loading = true;
  late int _level;
  late int _roomExp;
  late int _nextLevelExp;
  int _dailyPlayExp = 0;
  int _dailyPlayCap = 5000;
  int _myPlayContribution = 0;
  int _dailyGiftExp = 0;
  int _dailyGiftCap = 50000;
  int _myGiftContribution = 0;

  int _nextThresholdForLevel(int lvl) {
    final clamped = lvl.clamp(1, 10);
    return clamped < 10 ? _kRoomLevelThresholds[clamped] : _kRoomLevelThresholds[9];
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _level = widget.room.level.clamp(1, 10);
    _roomExp = widget.room.roomExp;
    _nextLevelExp = _nextThresholdForLevel(_level);
    _fetchLevelStats();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchLevelStats() async {
    try {
      final token = await AuthService().getToken();
      final res = await http.get(
        ApiConfig.uri('/api/voice-rooms/${widget.room.id}/level'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
      );
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          setState(() {
            _level = (data['level'] is int ? data['level'] as int : _level).clamp(1, 10);
            _roomExp = data['roomExp'] is int ? data['roomExp'] as int : _roomExp;
            _nextLevelExp = data['nextLevelExp'] is int
                ? data['nextLevelExp'] as int
                : _nextThresholdForLevel(_level);
            _dailyPlayExp = data['dailyPlayExp'] is int ? data['dailyPlayExp'] as int : 0;
            _dailyPlayCap = data['dailyPlayCap'] is int ? data['dailyPlayCap'] as int : 5000;
            _myPlayContribution = data['myPlayContribution'] is int ? data['myPlayContribution'] as int : 0;
            _dailyGiftExp = data['dailyGiftExp'] is int ? data['dailyGiftExp'] as int : 0;
            _dailyGiftCap = data['dailyGiftCap'] is int ? data['dailyGiftCap'] as int : 50000;
            _myGiftContribution = data['myGiftContribution'] is int ? data['myGiftContribution'] as int : 0;
            _loading = false;
          });
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _loading = false);
    }
  }

  String get _badgeUrl {
    final padded = _level.clamp(1, 10).toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }

  @override
  Widget build(BuildContext context) {
    final expProgress = _nextLevelExp > 0
        ? (_roomExp / _nextLevelExp).clamp(0.0, 1.0)
        : 1.0;

    return Scaffold(
      backgroundColor: const Color(0xFF121216),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121216),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.lightImpact();
            Navigator.of(context).pop();
          },
          child: const Center(
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
        ),
        title: Text(
          'Room Level',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: Colors.white,
            fontSize: 15.sp,
            fontWeight: FontWeight.w500,
          ),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: EdgeInsets.only(right: 14.w),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CachedNetworkImage(
                  imageUrl: _badgeUrl,
                  height: 20.h,
                  fit: BoxFit.contain,
                  fadeInDuration: Duration.zero,
                  fadeOutDuration: Duration.zero,
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                ),
                SizedBox(width: 4.w),
                Text(
                  'Lv.$_level',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white,
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(38.h),
          child: Column(
            children: [
              TabBar(
                controller: _tabController,
                indicatorColor: const Color(0xFFFF7A45),
                indicatorWeight: 2.0,
                indicatorSize: TabBarIndicatorSize.label,
                dividerColor: Colors.white.withValues(alpha: 0.08),
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white.withValues(alpha: 0.52),
                labelStyle: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w500,
                ),
                unselectedLabelStyle: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w400,
                ),
                tabs: const [
                  Tab(text: 'Tasks Today'),
                  Tab(text: 'Level Explanation'),
                ],
              ),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildTasksTodayTab(expProgress),
          _buildLevelExplanationTab(),
        ],
      ),
    );
  }

  Widget _buildTasksTodayTab(double expProgress) {
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 20.h + bottomSafe),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Summary card: Room Level + cumulative Room EXP progress
          Container(
            padding: EdgeInsets.all(14.w),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1E),
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CachedNetworkImage(
                      imageUrl: _badgeUrl,
                      width: 34.w,
                      height: 34.w,
                      fit: BoxFit.contain,
                      fadeInDuration: Duration.zero,
                      fadeOutDuration: Duration.zero,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    ),
                    SizedBox(width: 10.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white,
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(height: 2.h),
                          Text(
                            'Lv.$_level  •  Room EXP',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: 10.5.sp,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _level >= 10 ? '$_roomExp (MAX)' : '$_roomExp/$_nextLevelExp',
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        color: const Color(0xFFFFD166),
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10.h),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4.r),
                  child: LinearProgressIndicator(
                    value: expProgress,
                    minHeight: 5.h,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFF7A45)),
                  ),
                ),
              ],
            ),
          ),

          SizedBox(height: 12.h),

          if (_loading)
            SizedBox(
              height: 120.h,
              child: const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFFFF7A45),
                  ),
                ),
              ),
            )
          else ...[
            _buildExpTaskCard(
              title: 'Play Voice Room',
              myContribution: _myPlayContribution,
              rateText: '5 Minute / 5 EXP (Double for VIP)',
              current: _dailyPlayExp,
              cap: _dailyPlayCap,
              barColor: const Color(0xFF38BDF8),
            ),
            SizedBox(height: 10.h),
            _buildExpTaskCard(
              title: 'Send Gifts',
              myContribution: _myGiftContribution,
              rateText: '10 Gold / 1 EXP',
              current: _dailyGiftExp,
              cap: _dailyGiftCap,
              barColor: const Color(0xFFFF8C42),
            ),
          ],

          SizedBox(height: 14.h),

          Text(
            '1. The system will only update your Voice Room Calculation once per hour.\n'
            '2. Each room can receive 55k EXP maximum each day.\n'
            '3. Each player can contribute 20k EXP maximum each day to all rooms.',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: Colors.white.withValues(alpha: 0.45),
              fontSize: 10.sp,
              fontWeight: FontWeight.w400,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLevelExplanationTab() {
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final headerStyle = TextStyle(
      fontFamily: 'SF Pro Rounded',
      color: Colors.white.withValues(alpha: 0.58),
      fontSize: 9.sp,
      fontWeight: FontWeight.w500,
      height: 1.2,
    );
    final cellStyle = TextStyle(
      fontFamily: 'SF Pro Rounded',
      color: Colors.white.withValues(alpha: 0.88),
      fontSize: 9.5.sp,
      fontWeight: FontWeight.w400,
      height: 1.2,
    );

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(12.w, 12.h, 12.w, 20.h + bottomSafe),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Table Header
          Container(
            padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1E),
              borderRadius: BorderRadius.vertical(top: Radius.circular(10.r)),
            ),
            child: Row(
              children: [
                Expanded(flex: 16, child: Text('Levels', textAlign: TextAlign.center, style: headerStyle)),
                Expanded(flex: 14, child: Text('EXP', textAlign: TextAlign.center, style: headerStyle)),
                Expanded(flex: 12, child: Text('Admins', textAlign: TextAlign.center, style: headerStyle)),
                Expanded(flex: 15, child: Text('Recommendation\nCard', textAlign: TextAlign.center, style: headerStyle)),
                Expanded(flex: 28, child: Text('Voice Room\nBackground', textAlign: TextAlign.center, style: headerStyle)),
                Expanded(flex: 15, child: Text('Guest\nseat', textAlign: TextAlign.center, style: headerStyle)),
              ],
            ),
          ),
          for (int i = 0; i < _kLevelPerks.length; i++)
            Builder(
              builder: (_) {
                final row = _kLevelPerks[i];
                final isCurrent = row.level == _level;
                return Container(
                  padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 9.h),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? const Color(0xFFFF7A45).withValues(alpha: 0.16)
                        : (i.isOdd
                            ? Colors.white.withValues(alpha: 0.025)
                            : Colors.transparent),
                    border: isCurrent
                        ? Border.all(
                            color: const Color(0xFFFF7A45).withValues(alpha: 0.55),
                            width: 0.8,
                          )
                        : Border(
                            bottom: BorderSide(
                              color: Colors.white.withValues(alpha: 0.05),
                              width: 0.5,
                            ),
                          ),
                    borderRadius: isCurrent ? BorderRadius.circular(6.r) : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 16,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CachedNetworkImage(
                              imageUrl: row.badgeUrl,
                              height: 16.h,
                              fit: BoxFit.contain,
                              fadeInDuration: Duration.zero,
                              fadeOutDuration: Duration.zero,
                              errorWidget: (_, __, ___) => const SizedBox.shrink(),
                            ),
                            SizedBox(width: 3.w),
                            Text(
                              '${row.level}',
                              style: cellStyle.copyWith(
                                color: isCurrent ? const Color(0xFFFFD166) : Colors.white,
                                fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 14,
                        child: Text(
                          row.expLabel,
                          textAlign: TextAlign.center,
                          style: cellStyle.copyWith(
                            color: isCurrent ? const Color(0xFFFFD166) : cellStyle.color,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 12,
                        child: Text(
                          '${row.admins}',
                          textAlign: TextAlign.center,
                          style: cellStyle,
                        ),
                      ),
                      Expanded(
                        flex: 15,
                        child: Text(
                          '${row.recCards}',
                          textAlign: TextAlign.center,
                          style: cellStyle,
                        ),
                      ),
                      Expanded(
                        flex: 28,
                        child: Text(
                          row.background,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: cellStyle.copyWith(
                            fontSize: 8.5.sp,
                            color: row.background == '-'
                                ? Colors.white.withValues(alpha: 0.35)
                                : Colors.white.withValues(alpha: 0.90),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 15,
                        child: Center(
                          child: Icon(
                            row.hasGuestSeat ? Icons.check_rounded : Icons.close_rounded,
                            color: row.hasGuestSeat
                                ? const Color(0xFF22C55E)
                                : const Color(0xFFEF4444),
                            size: 14.r,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          Padding(
            padding: EdgeInsets.only(top: 14.h, bottom: 4.h),
            child: Text(
              'More Level Privileges to Come',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                color: Colors.white.withValues(alpha: 0.42),
                fontSize: 9.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpTaskCard({
    required String title,
    required int myContribution,
    required String rateText,
    required int current,
    required int cap,
    required Color barColor,
  }) {
    final progress = cap > 0 ? (current / cap).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1E),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white,
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                'My Contribution: $myContribution',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ],
          ),
          SizedBox(height: 4.h),
          Row(
            children: [
              Expanded(
                child: Text(
                  rateText,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: Colors.white.withValues(alpha: 0.50),
                    fontSize: 9.5.sp,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              Text(
                '$current/$cap',
                style: TextStyle(
                  fontFamily: 'SF Pro Rounded',
                  color: Colors.white.withValues(alpha: 0.80),
                  fontSize: 9.5.sp,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          SizedBox(height: 7.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(3.r),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4.h,
              backgroundColor: Colors.white.withValues(alpha: 0.08),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomLevelPerkRow {
  const _RoomLevelPerkRow({
    required this.level,
    required this.expLabel,
    required this.admins,
    required this.recCards,
    required this.background,
    required this.hasGuestSeat,
  });

  final int level;
  final String expLabel;
  final int admins;
  final int recCards;
  final String background;
  final bool hasGuestSeat;

  String get badgeUrl {
    final padded = level.clamp(1, 10).toString().padLeft(2, '0');
    return 'https://pub-fd1ebd25ee774b489fc5e915acd642a5.r2.dev/level-badges/level-$padded.png';
  }
}
