import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Non-blocking WePlay-style floating dark pill toast shown above the keyboard /
/// chat input bar for voice room chat errors (e.g. flood control, disabled chat).
class VoiceRoomChatToast {
  static OverlayEntry? _activeEntry;
  static Timer? _removeTimer;

  static void show(
    BuildContext context,
    String message, {
    bool showAppLogo = false,
  }) {
    final text = message.trim();
    if (text.isEmpty) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _dismissImmediate();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _VoiceRoomChatToastPill(
        message: text,
        showAppLogo: showAppLogo,
        onFinished: () {
          if (_activeEntry == entry) {
            _dismissImmediate();
          }
        },
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
    // Safety fallback cleanup in case widget animation doesn't complete
    _removeTimer = Timer(const Duration(milliseconds: 3000), () {
      if (_activeEntry == entry) {
        _dismissImmediate();
      }
    });
  }

  static void _dismissImmediate() {
    _removeTimer?.cancel();
    _removeTimer = null;
    try {
      _activeEntry?.remove();
    } catch (_) {}
    _activeEntry = null;
  }
}

class _VoiceRoomChatToastPill extends StatefulWidget {
  const _VoiceRoomChatToastPill({
    required this.message,
    required this.onFinished,
    this.showAppLogo = false,
  });

  final String message;
  final VoidCallback onFinished;
  final bool showAppLogo;

  @override
  State<_VoiceRoomChatToastPill> createState() => _VoiceRoomChatToastPillState();
}

class _VoiceRoomChatToastPillState extends State<_VoiceRoomChatToastPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 220),
    )..forward();

    _holdTimer = Timer(const Duration(milliseconds: 2300), () async {
      if (!mounted) return;
      await _controller.reverse();
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottomOffset = mq.viewInsets.bottom + mq.padding.bottom + 64.h;

    return IgnorePointer(
      ignoring: true,
      child: Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(
              left: 24.w,
              right: 24.w,
              bottom: bottomOffset,
            ),
            child: FadeTransition(
              opacity: _controller,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
                decoration: BoxDecoration(
                  color: const Color(0xEB1C1D22),
                  borderRadius: BorderRadius.circular(20.r),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                    width: 0.7,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.32),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.showAppLogo)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5.r),
                        child: Image.asset(
                          'assets/images/kats-logo-final.png',
                          width: 18.r,
                          height: 18.r,
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      Icon(
                        Icons.info_outline_rounded,
                        color: const Color(0xFFFFB800),
                        size: 14.r,
                      ),
                    SizedBox(width: 7.w),
                    Flexible(
                      child: Text(
                        widget.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w400,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
