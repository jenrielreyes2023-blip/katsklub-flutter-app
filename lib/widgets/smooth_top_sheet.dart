import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Reusable top-sheet modal that slides down from the top of the screen
/// (WePlay-style), with dimmed barrier, tap-outside dismiss, and swipe-up dismiss.
class KatsTopSheet {
  static Future<T?> show<T>(
    BuildContext context, {
    required Widget child,
    Color backgroundColor = const Color(0xFF121216),
    EdgeInsetsGeometry? padding,
    double borderRadius = 16,
  }) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, _, __) {
        return _KatsTopSheetContainer(
          backgroundColor: backgroundColor,
          padding: padding,
          borderRadius: borderRadius,
          child: child,
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }
}

class _KatsTopSheetContainer extends StatefulWidget {
  const _KatsTopSheetContainer({
    required this.child,
    required this.backgroundColor,
    required this.borderRadius,
    this.padding,
  });

  final Widget child;
  final Color backgroundColor;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  State<_KatsTopSheetContainer> createState() => _KatsTopSheetContainerState();
}

class _KatsTopSheetContainerState extends State<_KatsTopSheetContainer> {
  double _dragOffset = 0.0;

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    final next = _dragOffset + details.delta.dy;
    setState(() {
      // Only allow dragging upward (negative offset) to dismiss
      _dragOffset = next < 0 ? next : 0.0;
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dragOffset < -60 || velocity < -450) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => _dragOffset = 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.82;
    return Align(
      alignment: Alignment.topCenter,
      child: Transform.translate(
        offset: Offset(0, _dragOffset),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: _onVerticalDragUpdate,
          onVerticalDragEnd: _onVerticalDragEnd,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: maxHeight),
              decoration: BoxDecoration(
                color: widget.backgroundColor,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(widget.borderRadius.r),
                ),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.7,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        padding: widget.padding ??
                            EdgeInsets.fromLTRB(10.w, 8.h, 10.w, 6.h),
                        child: widget.child,
                      ),
                    ),
                    // Subtle bottom drag indicator for swipe-up dismiss
                    Padding(
                      padding: EdgeInsets.only(top: 1.h, bottom: 6.h),
                      child: Container(
                        width: 30.w,
                        height: 3.h,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(2.r),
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
