import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Embedded 64x64 WebP of the KatsKlub orange fingerheart launcher icon (Dart-only / Shorebird OTA safe).
final Uint8List _kKatsFingerHeartLogoBytes = base64Decode(
  'UklGRkIDAABXRUJQVlA4IDYDAABwEgCdASpAAEAAPjEYiUMiIaEUDAWoIAMEtgBoQa99k/HT9Vfg'
  'Ep78R+/mIA/jv0A6wHeAdYD9VfUB+uHUA9AD+k9QB6AHle/sB8DP7eewB+z9LoWmAwR5PdB4AaSO'
  'Y/4qfpH2BPy+6+no4fscbHwlIN8FTAdAobbHgdzK2lC7x4reUURfWzrLusMfCqegmG7AYikdxFwG'
  'TISxytgA/vKIf//I3cFrDyn7//GTZ6T7xdPD6G7LH50f0Ifrw2/+Iup39puBQX1qppDUiKr8kB7V'
  '6G+9CbKsb+Jlro92OrkEdWif+hMejwNVgXY2aY82p4obGVlnLAS3dpB+NUomHrnp9mWXLzMIvEWH'
  '+Tee7QzJRSF+qLnYeJ8e1weoJcsNPDRkOlIPPf9X4TIGjpxWvN5g6Rud/MyuDYtmr5bmy5fOLgj7'
  't9wEcJ1M+/ahwxTcZeCiq5xJeBCckmO1g+T6GJ8BlPohNkWNU0JByP+ZGntvclcOfSBkJCC9YHql'
  'TCMfc4XSFANAQ/QCrMoVuDLgwTaTjtkLyBuTECHrhaPP5X1nNPLdrcvFsAvHBv6a7jTUJr3PZsU0'
  'Qd3tcvchtho37MXpH/x23uL2Lqun0oOSp9VvmZ0IBauYErMIgTleT/Uu60ioYOWktfIF3d9fx4Mv'
  'WuXSVnIV/5sBCWgUnDd1V1g3OhCdkmRo+c3670uF6SYDgpNbMjMmrKMogIV/k0zxB4eyUsu2ZEPj'
  'WuHJUlG2/ZESJCAsqrNOH0m8R8pevnyrZfnQl3zoVE8sO+P5Xut4tIKaHdxLMt+I7KH6fSYNfTSO'
  'PaoJbRfywxhjZlpZZCy/X3fgp2ltwjJ2F+xiQGSy+Wqyv+AIEtWMlrBMBtWhkezWv+Zrd6s/221v'
  'Ub+cqnqRj7cITyJiHu3g8vQCxLkEPeHyusVfaYqdd8TTl4RDfDlHf/F0exMfgAlauvfRbAXPOMD8'
  'lj3Zy0FuS/4YX+xhTycCP3PppJAo6Pdazdv7IEuXl/IngH1WjbJaWcpl1XfvpI+OSOUkSGLxEOBg'
  '22nYdj5I2ZC/LpHfSzytd51Da0bQ66XE/cy6W9lt+PeAoahBwpN46EilIAA=',
);

/// Non-blocking WePlay-style floating dark pill toast shown above the keyboard /
/// chat input bar for voice room chat errors (e.g. flood control, disabled chat).
class VoiceRoomChatToast {
  static OverlayEntry? _activeEntry;
  static Timer? _removeTimer;

  static void show(
    BuildContext context,
    String message, {
    bool showAppLogo = true,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    showOn(overlay, message, showAppLogo: showAppLogo);
  }

  /// Same toast for callers that sit outside the navigator and have no overlay
  /// of their own above them.
  static void showOn(
    OverlayState overlay,
    String message, {
    bool showAppLogo = true,
  }) {
    final text = message.trim();
    if (text.isEmpty) return;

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
    this.showAppLogo = true,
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
                        child: Image.memory(
                          _kKatsFingerHeartLogoBytes,
                          width: 18.r,
                          height: 18.r,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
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
