import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../models/couple.dart';
import '../../models/gift_wall.dart';
import '../../screens/user_profile_screen.dart';
import '../../services/auth_service.dart';
import '../../services/couple_service.dart';
import '../gifts/gift_parts.dart';
import '../smooth_bottom_sheet.dart';
import '../tasks/task_page_parts.dart';
import 'couple_home_screen.dart';
import 'ring_picture.dart';

/// Opens Couple Home when [seed] already has an active couple, or opens the
/// proposal sheet otherwise.
Future<void> openCoupleEntry(
  BuildContext context,
  String username, {
  CoupleState? seed,
  CoupleService? service,
}) {
  if (seed?.couple != null) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CoupleHomeScreen(
          username: username,
          seed: seed!,
          service: service,
        ),
      ),
    );
  }
  return showCoupleSheet(context, username, seed: seed, service: service);
}

/// Opens the couple of [username]: the two people, a proposal to answer, or the
/// ring to propose with. [seed] shows at once while the newest state loads.
Future<void> showCoupleSheet(
  BuildContext context,
  String username, {
  CoupleState? seed,
  CoupleService? service,
}) =>
    SmoothBottomSheetRoute.show<void>(
      context,
      builder: (_) => CoupleSheet(
        username: username,
        seed: seed,
        service: service ?? CoupleService(),
      ),
    );

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _date(DateTime date) => '${_months[date.month - 1]} ${date.day}';

class CoupleSheet extends StatefulWidget {
  const CoupleSheet({
    super.key,
    required this.username,
    required this.service,
    this.seed,
  });

  final String username;
  final CoupleState? seed;
  final CoupleService service;

  @override
  State<CoupleSheet> createState() => _CoupleSheetState();
}

class _CoupleSheetState extends State<CoupleSheet> {
  late CoupleState? _state = widget.seed;
  late bool _loading = widget.seed == null;
  GiftPerson? _me;

  /// The button that is working. The others wait.
  String? _busy;
  String? _error;

  @override
  void initState() {
    super.initState();
    AuthService().getSavedUser().then((user) {
      if (!mounted || user == null) return;
      setState(
        () => _me = GiftPerson(
          username: user.username ?? '',
          fullName: user.displayName,
          avatarUrl: user.avatarUrl ?? '',
        ),
      );
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final state = await widget.service.load(widget.username);
      if (!mounted) return;
      setState(() {
        _state = state;
        _loading = false;
      });
    } on CoupleException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_state == null) _error = e.message;
      });
    }
  }

  Future<void> _run(String label, Future<void> Function() work) async {
    if (_busy != null) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = label;
      _error = null;
    });
    String? error;
    try {
      await work();
    } on CoupleException catch (e) {
      error = e.message;
    }
    // Also after an error: the other person may have changed something
    await _load();
    if (!mounted) return;
    setState(() {
      _busy = null;
      _error = error;
    });
  }

  Future<void> _askBreakup(Couple couple) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Break up?'),
        content: Text(
          'It ends when ${couple.partner.fullName} agrees, or by itself after 7 days. The ring is gone then and its coins do not come back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
            ),
            child: const Text('Break up'),
          ),
        ],
      ),
    );
    if (sure == true && mounted) {
      await _run('Break up', () => widget.service.breakup(BreakupAction.ask));
    }
  }

  Widget _button(String label, Future<void> Function() work,
          {bool filled = false}) =>
      TaskButton(
        label: label,
        filled: filled,
        busy: _busy == label,
        onPressed: _busy == null ? () => _run(label, work) : null,
      );

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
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
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ..._content(colors),
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                textAlign: TextAlign.center,
                style: taskText(12, const Color(0xFFDC2626), FontWeight.w500),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _content(TaskColors colors) {
    final state = _state;
    final service = widget.service;
    if (_loading) {
      return [
        SizedBox(
          height: 160,
          child: Center(
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: colors.accent,
            ),
          ),
        ),
      ];
    }
    if (state?.couple case final couple?) {
      final partner = couple.partner;
      final days = couple.daysAt(DateTime.now());
      return [
        _Pair(left: state!.person, right: partner),
        const SizedBox(height: 16),
        _Title(days == 1 ? '1 day together' : '${formatCount(days)} days together'),
        _Note('Since ${_date(couple.since)}, ${couple.since.year}'),
        if (couple.breakup case final breakup?) ...[
          const SizedBox(height: 16),
          Divider(height: 1, color: colors.line),
          const SizedBox(height: 14),
          _Note(
            breakup.byMe
                ? 'You asked to break up. It ends on ${_date(breakup.endsAt)}, or sooner if your partner agrees.'
                : 'Your partner wants to break up. If you do not answer, it ends on ${_date(breakup.endsAt)}.',
          ),
          const SizedBox(height: 14),
          breakup.byMe
              ? _button(
                  'Stay together',
                  () => service.breakup(BreakupAction.cancel),
                  filled: true,
                )
              : _button(
                  'Agree to break up',
                  () => service.breakup(BreakupAction.agree),
                ),
        ] else if (couple.isMember) ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: TaskButton(
              label: 'Open My Home',
              filled: true,
              onPressed: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.push<void>(
                  MaterialPageRoute(
                    builder: (_) => CoupleHomeScreen(
                      username: widget.username,
                      seed: state,
                      service: service,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _busy == null ? () => _askBreakup(couple) : null,
            style: TextButton.styleFrom(foregroundColor: colors.muted),
            child: Text(
              'Break up',
              style: taskText(12.5, colors.muted, FontWeight.w500),
            ),
          ),
        ],
      ];
    }
    if (state?.proposals.firstOrNull case final proposal?) {
      final person = proposal.person;
      return [
        _Pair(left: proposal.incoming ? person : _me, right: proposal.incoming ? _me : person),
        const SizedBox(height: 16),
        _Title(
          proposal.incoming
              ? '${person.fullName} proposed to you'
              : 'Waiting for ${person.fullName}',
        ),
        _Note(
          proposal.incoming
              ? 'Say yes to become a couple. The ring shows on both profiles. You can answer until ${_date(proposal.expiresAt)}.'
              : 'Without an answer by ${_date(proposal.expiresAt)}, your ${formatCount(proposal.price)} KatsCoins come back.',
        ),
        const SizedBox(height: 18),
        if (proposal.incoming)
          Row(
            children: [
              Expanded(
                child: _button(
                  'Decline',
                  () => service.answer(proposal, ProposalReply.decline),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: _button(
                  'Say yes',
                  () => service.answer(proposal, ProposalReply.accept),
                  filled: true,
                ),
              ),
            ],
          )
        else
          _button(
            'Take it back',
            () => service.answer(proposal, ProposalReply.cancel),
          ),
      ];
    }
    if (state != null && state.canPropose) {
      final ring = state.ring;
      return [
        const _Ring(height: 112),
        const SizedBox(height: 16),
        _Title('Propose to ${state.person.fullName}'),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ring.name,
              style: taskText(12.5, colors.muted, FontWeight.w500),
            ),
            const SizedBox(width: 8),
            const KatsCoinIcon(size: 14),
            const SizedBox(width: 4),
            Text(
              formatCount(ring.price),
              style: taskText(12.5, colors.text, FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _Note(
          state.hasBagRing
              ? 'Uses 1 ${ring.name} from your Inventory. If they say no or do not answer in 3 days, it returns to your Inventory.'
              : 'If they say no or do not answer in 3 days, all your coins come back.',
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: _button(
            state.hasBagRing
                ? 'Propose (Use from Inventory)'
                : 'Propose for ${formatCount(ring.price)}',
            () => service.propose(state.person.username, ring),
            filled: true,
          ),
        ),
      ];
    }
    return [
      const _Ring(height: 84, faded: true),
      const SizedBox(height: 16),
      _Note(
        _error == null ? 'There is no ring here right now' : 'Could not open this',
      ),
      const SizedBox(height: 4),
    ];
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: taskText(16, TaskColors.of(context).text, FontWeight.w700),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: taskText(12.5, TaskColors.of(context).muted, FontWeight.w500),
        ),
      );
}

class _Ring extends StatelessWidget {
  const _Ring({required this.height, this.faded = false});

  final double height;
  final bool faded;

  @override
  Widget build(BuildContext context) => Image(
        image: diamondRingImage,
        height: height,
        width: height * ringAspect,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        opacity: AlwaysStoppedAnimation(faded ? .45 : 1),
      );
}

/// The two people with the ring between them.
class _Pair extends StatelessWidget {
  const _Pair({required this.left, required this.right});

  final GiftPerson? left;
  final GiftPerson? right;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _Person(left)),
          const _Ring(height: 76),
          Expanded(child: _Person(right)),
        ],
      );
}

class _Person extends StatelessWidget {
  const _Person(this.person);

  final GiftPerson? person;

  @override
  Widget build(BuildContext context) {
    final person = this.person;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: person == null || person.username.isEmpty
          ? null
          : () {
              final navigator = Navigator.of(context)..pop();
              navigator.push<void>(
                MaterialPageRoute(
                  builder: (_) => UserProfileScreen(
                    username: person.username,
                    seedFullName: person.fullName,
                    seedAvatarUrl: person.avatarUrl,
                  ),
                ),
              );
            },
      child: Column(
        children: [
          PersonPicture(person: person, radius: 34),
          const SizedBox(height: 8),
          Text(
            person?.fullName ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: taskText(
              12.5,
              TaskColors.of(context).text,
              FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
