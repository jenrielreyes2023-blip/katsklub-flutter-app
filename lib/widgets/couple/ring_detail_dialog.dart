import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/couple.dart';
import '../../models/user.dart';
import '../tasks/task_page_parts.dart';
import 'couple_ring.dart';
import 'ring_picture.dart';

/// Centered Wedding Ring detail dialog modeled after the reference card:
/// soft sky-blue top showcase with "Wedding Ring" pill, Ice and Fire Ring art,
/// toggle buttons on the right (ring view / profile banner preview), and the
/// Item Description (Story + Charm & Protection Pts effects) below.
Future<void> showRingDetailDialog(
  BuildContext context, {
  required String name,
  String story = 'Story: Ice and Fire.\nWe are evenly matched.',
  String effect =
      'Increases Charm of the proposed by 36,666 and Protection Pts by 36,666.',
  int charmPts = 36666,
  int protectionPts = 36666,
  CoupleState? coupleState,
  User? me,
  String? actionLabel,
  Future<String?> Function()? onAction,
}) =>
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (_) => _RingDetailDialog(
        name: name,
        story: story,
        effect: effect,
        charmPts: charmPts,
        protectionPts: protectionPts,
        coupleState: coupleState,
        me: me,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
    );

class _RingDetailDialog extends StatefulWidget {
  const _RingDetailDialog({
    required this.name,
    required this.story,
    required this.effect,
    required this.charmPts,
    required this.protectionPts,
    required this.coupleState,
    required this.me,
    required this.actionLabel,
    required this.onAction,
  });

  final String name;
  final String story;
  final String effect;
  final int charmPts;
  final int protectionPts;
  final CoupleState? coupleState;
  final User? me;
  final String? actionLabel;
  final Future<String?> Function()? onAction;

  @override
  State<_RingDetailDialog> createState() => _RingDetailDialogState();
}

class _RingDetailDialogState extends State<_RingDetailDialog> {
  bool _showBannerPreview = false;
  bool _busy = false;
  String? _error;

  Future<void> _runAction() async {
    if (_busy || widget.onAction == null) return;
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await widget.onAction!();
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _error = err;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF171B26) : Colors.white;
    final topBg = isDark ? const Color(0xFF173A5C) : const Color(0xFFA9E4FF);
    final titleColor =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF1F2937);
    final subheadColor =
        isDark ? const Color(0xFFE5E7EB) : const Color(0xFF1F2937);
    final bodyColor =
        isDark ? const Color(0xFF9CA3AF) : const Color(0xFF7B8190);
    final hasCouplePreview = widget.coupleState?.couple != null;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 34, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 316),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.32),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top ice-blue showcase header
            Container(
              height: 168,
              color: topBg,
              child: Stack(
                children: [
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Wedding Ring',
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _showBannerPreview && hasCouplePreview
                          ? CoupleRingButton(
                              key: const ValueKey('banner'),
                              state: widget.coupleState!,
                              size: 46,
                              onTap: () {},
                            )
                          : Image(
                              key: const ValueKey('ring'),
                              image: diamondRingImage,
                              height: 102,
                              width: 102 * ringAspect,
                              filterQuality: FilterQuality.medium,
                            ),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 14,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MiniToggleCircle(
                          icon: Icons.diamond_outlined,
                          selected: !_showBannerPreview,
                          onTap: () =>
                              setState(() => _showBannerPreview = false),
                        ),
                        const SizedBox(height: 10),
                        _MiniToggleCircle(
                          icon: Icons.shield_outlined,
                          selected: _showBannerPreview,
                          onTap: hasCouplePreview
                              ? () => setState(() => _showBannerPreview = true)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Bottom description section
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Text(
                      widget.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Item Description',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: subheadColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.story,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: bodyColor,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    widget.effect,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: bodyColor,
                      height: 1.55,
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'SF Pro Rounded',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ],
                  if (widget.actionLabel != null &&
                      widget.onAction != null) ...[
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: TaskButton(
                        label: widget.actionLabel!,
                        filled: true,
                        busy: _busy,
                        onPressed: _busy ? null : _runAction,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniToggleCircle extends StatelessWidget {
  const _MiniToggleCircle({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.92)
                : Colors.white.withValues(alpha: 0.45),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 16,
            color: selected
                ? const Color(0xFF38BDF8)
                : Colors.white.withValues(alpha: 0.95),
          ),
        ),
      );
}
