import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/couple.dart';
import '../../services/couple_service.dart';
import '../smooth_bottom_sheet.dart';
import '../tasks/task_page_parts.dart';
import 'couple_ring.dart';
import 'ring_picture.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _shortDate(DateTime d) => '${_months[d.month - 1]} ${d.day}';

/// Settings page opened from "More" in Couple Home.
class CoupleMoreScreen extends StatefulWidget {
  const CoupleMoreScreen({
    super.key,
    required this.username,
    required this.state,
    required this.service,
  });

  final String username;
  final CoupleState state;
  final CoupleService service;

  @override
  State<CoupleMoreScreen> createState() => _CoupleMoreScreenState();
}

class _CoupleMoreScreenState extends State<CoupleMoreScreen> {
  late CoupleState _state = widget.state;
  bool _busy = false;

  Future<void> _reload() async {
    try {
      final latest = await widget.service.load(widget.username);
      if (!mounted) return;
      if (latest == null || latest.couple == null) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => _state = latest);
    } on CoupleException {
      // Keep current view
    }
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? const Color(0xFFDC2626) : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _run(Future<void> Function() work, {String? success}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      if (success != null) _toast(success);
      await _reload();
    } on CoupleException catch (e) {
      _toast(e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setBackground() async {
    final couple = _state.couple;
    if (couple == null || _busy) return;
    final hasCustom = couple.backgroundUrl.isNotEmpty;
    if (hasCustom) {
      final choice = await SmoothBottomSheetRoute.show<String>(
        context,
        builder: (ctx) => _ActionListSheet(
          title: 'Set Background',
          options: const [
            ('pick', 'Choose from gallery'),
            ('reset', 'Reset to default starry sky'),
          ],
        ),
      );
      if (choice == 'reset') {
        await _run(
          () => widget.service.updateSettings(backgroundUrl: ''),
          success: 'Background reset',
        );
        return;
      }
      if (choice != 'pick') return;
    }

    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      final ext = picked.path.toLowerCase().endsWith('.png') ? 'png' : 'jpeg';
      final dataUrl = 'data:image/$ext;base64,${base64Encode(bytes)}';
      await _run(
        () => widget.service.updateSettings(backgroundImageDataUrl: dataUrl),
        success: 'Couple Home background updated',
      );
    } catch (_) {
      _toast('Could not read the selected photo', error: true);
    }
  }

  Future<void> _openDecorations() async {
    await SmoothBottomSheetRoute.show<void>(
      context,
      builder: (_) => _DecorationsSheet(state: _state),
    );
  }

  Future<void> _setGiftPermission() async {
    final couple = _state.couple;
    if (couple == null || _busy) return;
    final picked = await SmoothBottomSheetRoute.show<String>(
      context,
      builder: (_) => _ActionListSheet(
        title: 'Set Gift Permission',
        subtitle: 'Choose who can view Recent Gifts in your Couple Home.',
        selected: couple.giftPermission,
        options: const [
          ('everyone', 'Everyone'),
          ('couple', 'Only us two'),
        ],
      ),
    );
    if (picked == null || picked == couple.giftPermission) return;
    await _run(
      () => widget.service.updateSettings(giftPermission: picked),
      success: picked == 'couple'
          ? 'Recent Gifts are now visible only to you two'
          : 'Recent Gifts are now visible to everyone',
    );
  }

  Future<void> _openUseNewRings() async {
    final changed = await showUseNewRingsSheet(
      context,
      state: _state,
      service: widget.service,
    );
    if (changed == true) await _reload();
  }

  Future<void> _openDivorce() async {
    final couple = _state.couple;
    if (couple == null || _busy) return;
    final breakup = couple.breakup;
    if (breakup == null) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Divorce?'),
          content: Text(
            'It ends when ${couple.partner.fullName} agrees, or by itself after 7 days. Your rings are gone then and their coins do not come back.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
              ),
              child: const Text('Divorce'),
            ),
          ],
        ),
      );
      if (sure == true) {
        await _run(
          () => widget.service.breakup(BreakupAction.ask),
          success: 'Divorce request sent',
        );
      }
      return;
    }

    if (breakup.byMe) {
      final cancel = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Divorce requested'),
          content: Text(
            'You asked to divorce. It ends on ${_shortDate(breakup.endsAt)}, or sooner if ${couple.partner.fullName} agrees.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Close'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Stay together'),
            ),
          ],
        ),
      );
      if (cancel == true) {
        await _run(
          () => widget.service.breakup(BreakupAction.cancel),
          success: 'Divorce request cancelled',
        );
      }
    } else {
      final agree = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Divorce request'),
          content: Text(
            '${couple.partner.fullName} wants to divorce. If you do not answer, it ends on ${_shortDate(breakup.endsAt)}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Not now'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
              ),
              child: const Text('Agree to divorce'),
            ),
          ],
        ),
      );
      if (agree == true) {
        await _run(() => widget.service.breakup(BreakupAction.agree));
      }
    }
  }

  void _openIntroduction() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Couple Home'),
        content: const Text(
          'Mutual followers can propose with a Blessing Ring (5,000 KatsCoins). '
          'Unanswered or declined proposals are refunded in full after 3 days.\n\n'
          'Once accepted, both profiles display your Blessing banner and unlock My Home, '
          'where you can collect rings, upload a custom cover photo, and track Love Pts together.\n\n'
          'Divorcing requires agreement from both partners or completes automatically after 7 days.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E1015) : const Color(0xFFF5F6FA);
    final card = isDark ? const Color(0xFF171A21) : Colors.white;
    final text = isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827);
    final muted = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final divider = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : const Color(0xFFF1F3F5);
    final couple = _state.couple;
    final breakup = couple?.breakup;
    final giftLabel =
        couple?.giftPermission == 'couple' ? 'Only us two' : 'Everyone';

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: text),
          onPressed: () => Navigator.of(context).pop(_state),
        ),
        titleSpacing: 0,
        title: Text(
          'More',
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: text,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _openIntroduction,
            child: Text(
              'Introduction',
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                color: muted,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          if (_busy)
            const LinearProgressIndicator(
              minHeight: 2,
              color: Color(0xFF38BDF8),
            )
          else
            const SizedBox(height: 8),
          Container(
            color: card,
            child: Column(
              children: [
                _MoreRow(
                  title: 'Set Background',
                  textColor: text,
                  mutedColor: muted,
                  onTap: _setBackground,
                ),
                Divider(height: 1, indent: 18, endIndent: 18, color: divider),
                _MoreRow(
                  title: 'Decorations',
                  textColor: text,
                  mutedColor: muted,
                  onTap: _openDecorations,
                ),
                Divider(height: 1, indent: 18, endIndent: 18, color: divider),
                _MoreRow(
                  title: 'Set Gift Permission',
                  trailing: giftLabel,
                  textColor: text,
                  mutedColor: muted,
                  onTap: _setGiftPermission,
                ),
                Divider(height: 1, indent: 18, endIndent: 18, color: divider),
                _MoreRow(
                  title: 'Use New Rings',
                  textColor: text,
                  mutedColor: muted,
                  onTap: _openUseNewRings,
                ),
                Divider(height: 1, indent: 18, endIndent: 18, color: divider),
                _MoreRow(
                  title: 'Divorce',
                  trailing: breakup == null
                      ? null
                      : (breakup.byMe ? 'Requested' : 'Action needed'),
                  showDot: breakup != null && !breakup.byMe,
                  textColor: text,
                  mutedColor: muted,
                  onTap: _openDivorce,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.title,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
    this.trailing,
    this.showDot = false,
  });

  final String title;
  final String? trailing;
  final bool showDot;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ),
              if (showDot)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFE11D48),
                    shape: BoxShape.circle,
                  ),
                ),
              if (trailing != null) ...[
                Text(
                  trailing!,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: mutedColor,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: mutedColor.withValues(alpha: 0.65),
              ),
            ],
          ),
        ),
      );
}

class _ActionListSheet extends StatelessWidget {
  const _ActionListSheet({
    required this.title,
    required this.options,
    this.subtitle,
    this.selected,
  });

  final String title;
  final String? subtitle;
  final String? selected;
  final List<(String, String)> options;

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
        20,
        22,
        20,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: taskText(16, colors.text, FontWeight.w700)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: taskText(12.5, colors.muted, FontWeight.w500),
            ),
          ],
          const SizedBox(height: 14),
          for (final (value, label) in options)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              title: Text(label, style: taskText(14.5, colors.text, FontWeight.w600)),
              trailing: selected == value
                  ? Icon(Icons.check_circle_rounded, color: colors.accent)
                  : null,
              onTap: () => Navigator.of(context).pop(value),
            ),
        ],
      ),
    );
  }
}

class _DecorationsSheet extends StatelessWidget {
  const _DecorationsSheet({required this.state});

  final CoupleState state;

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
        24,
        24,
        24,
        22 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Decorations', style: taskText(16, colors.text, FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'Displayed beside both of your profile avatars.',
            style: taskText(12.5, colors.muted, FontWeight.w500),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            decoration: BoxDecoration(
              color: const Color(0xFF101935),
              borderRadius: BorderRadius.circular(16),
            ),
            child: CoupleRingButton(
              state: state,
              size: 52,
              onTap: () {},
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Blessing Star-Wing Banner (Equipped)',
            style: taskText(13, colors.text, FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Shared bottom sheet for adding/buying a new ring into the Ring Box.
Future<bool?> showUseNewRingsSheet(
  BuildContext context, {
  required CoupleState state,
  required CoupleService service,
}) =>
    SmoothBottomSheetRoute.show<bool>(
      context,
      builder: (_) => _UseNewRingsSheet(state: state, service: service),
    );

class _UseNewRingsSheet extends StatefulWidget {
  const _UseNewRingsSheet({required this.state, required this.service});

  final CoupleState state;
  final CoupleService service;

  @override
  State<_UseNewRingsSheet> createState() => _UseNewRingsSheetState();
}

class _UseNewRingsSheetState extends State<_UseNewRingsSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _buy() async {
    if (_busy) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.buyRing(widget.state.ring);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on CoupleException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final ring = widget.state.ring;
    final owned = widget.state.couple?.totalRings ?? 1;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.page,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image(
            image: diamondRingImage,
            height: 98,
            width: 98 * ringAspect,
            filterQuality: FilterQuality.medium,
          ),
          const SizedBox(height: 12),
          Text(ring.name, style: taskText(16.5, colors.text, FontWeight.w700)),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Owned: x$owned',
                style: taskText(12.5, colors.muted, FontWeight.w500),
              ),
              const SizedBox(width: 10),
              const KatsCoinIcon(size: 14),
              const SizedBox(width: 4),
              Text(
                formatCount(ring.price),
                style: taskText(12.5, colors.text, FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Add another ring to your Ring Box and boost your Love Pts.',
            textAlign: TextAlign.center,
            style: taskText(12.5, colors.muted, FontWeight.w500),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: taskText(12, const Color(0xFFDC2626), FontWeight.w600),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: TaskButton(
              label: 'Add Ring for ${formatCount(ring.price)}',
              filled: true,
              busy: _busy,
              onPressed: _busy ? null : _buy,
            ),
          ),
        ],
      ),
    );
  }
}
