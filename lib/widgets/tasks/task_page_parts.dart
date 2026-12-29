import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Colours of the Tasks and Levels pages.
class TaskColors {
  const TaskColors._({
    required this.page,
    required this.head,
    required this.text,
    required this.muted,
    required this.line,
    required this.accent,
    required this.tint,
    required this.off,
    required this.onAccent,
  });

  static const _light = TaskColors._(
    page: Color(0xFFFFFFFF),
    head: Color(0xFFFFF1E8),
    text: Color(0xFF1F2328),
    muted: Color(0xFF6B7280),
    line: Color(0xFFECECEE),
    accent: Color(0xFFE8562F),
    tint: Color(0xFFFFE9DF),
    off: Color(0xFFEBC9B8),
    onAccent: Color(0xFFFFFFFF),
  );

  static const _dark = TaskColors._(
    page: Color(0xFF18191A),
    head: Color(0xFF241E1B),
    text: Color(0xFFF1F2F4),
    muted: Color(0xFF9CA3AF),
    line: Color(0xFF2A2B2E),
    accent: Color(0xFFFF7A4F),
    tint: Color(0xFF3A2720),
    off: Color(0xFF54433B),
    onAccent: Color(0xFF1B1210),
  );

  static TaskColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  final Color page;
  final Color head;
  final Color text;
  final Color muted;
  final Color line;
  final Color accent;
  final Color tint;
  final Color off;
  final Color onAccent;
}

TextStyle taskText(double size, Color color, [FontWeight? weight]) => TextStyle(
      fontFamily: 'SF Pro Rounded',
      fontSize: size.sp,
      fontWeight: weight ?? FontWeight.w400,
      color: color,
      height: 1.3,
    );

/// 1234567 -> 1,234,567
String formatCount(int value) => value.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );

/// A page with a back arrow and text tabs on a tinted head.
class TaskTabPage extends StatelessWidget {
  const TaskTabPage({
    super.key,
    required this.controller,
    required this.tabs,
    required this.children,
    this.dots = const [],
    this.trailing,
  });

  static const double barHeight = 52;

  final TabController controller;
  final List<String> tabs;
  final List<Widget> children;

  /// Tabs with something to claim.
  final List<bool> dots;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: colors.page,
        body: Column(
          children: [
            ColoredBox(
              color: colors.head,
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: barHeight,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          size: 24,
                          color: colors.text,
                        ),
                      ),
                      Expanded(
                        child: AnimatedBuilder(
                          animation: controller,
                          // Shrinks instead of overflowing with very big text
                          builder: (context, _) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              children: [
                                for (var i = 0; i < tabs.length; i++)
                                  _Tab(
                                    label: tabs[i],
                                    selected: controller.index == i,
                                    dot: i < dots.length && dots[i],
                                    onTap: () => controller.animateTo(i),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (trailing != null) trailing!,
                      SizedBox(width: 16.w),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(controller: controller, children: children),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.dot,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                height: TaskTabPage.barHeight,
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    label,
                    style: taskText(
                      18,
                      selected ? colors.text : colors.muted,
                      selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 6,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 160),
                  opacity: selected ? 1 : 0,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              if (dot)
                const Positioned(right: -9, top: 13, child: ClaimDot()),
            ],
          ),
        ),
      ),
    );
  }
}

/// Something is ready to claim.
class ClaimDot extends StatelessWidget {
  const ClaimDot({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 7,
        height: 7,
        decoration: const BoxDecoration(
          color: Color(0xFFED4956),
          shape: BoxShape.circle,
        ),
      );
}

/// Go (tinted), Claim (filled) and their waiting state.
class TaskButton extends StatelessWidget {
  const TaskButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = TaskColors.of(context);
    final foreground = filled ? colors.onAccent : colors.accent;
    return Material(
      color: filled ? colors.accent : colors.tint,
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onPressed,
        child: Container(
          constraints: BoxConstraints(minWidth: 72.w, minHeight: 34),
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 6),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: busy
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foreground,
                    ),
                  )
                : Text(label, style: taskText(14, foreground, FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}

class TaskProgressBar extends StatelessWidget {
  const TaskProgressBar({
    super.key,
    required this.value,
    required this.height,
    required this.track,
    this.color,
  });

  final double value;
  final double height;
  final Color track;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: track),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color ?? TaskColors.of(context).accent,
                    borderRadius: BorderRadius.circular(height / 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

/// The gold star coin used for KatsCoins.
class KatsCoinIcon extends StatelessWidget {
  const KatsCoinIcon({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _CoinPainter());
}

class _CoinPainter extends CustomPainter {
  const _CoinPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFFF2A922));
    canvas.drawCircle(c, r * 0.8, Paint()..color = const Color(0xFFFFC53D));
    final star = Path();
    for (var i = 0; i < 8; i++) {
      final angle = i * math.pi / 4 - math.pi / 2;
      final radius = r * (i.isEven ? 0.52 : 0.18);
      final p = c + Offset(math.cos(angle), math.sin(angle)) * radius;
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(star..close(), Paint()..color = const Color(0xFFFFFBE6));
  }

  @override
  bool shouldRepaint(_CoinPainter oldDelegate) => false;
}

/// Paw print, the sign for activeness.
class PawIcon extends StatelessWidget {
  const PawIcon({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: PawPainter(color));
}

class PawPainter extends CustomPainter {
  const PawPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      drawPaw(canvas, Offset.zero & size, color);

  @override
  bool shouldRepaint(PawPainter oldDelegate) => oldDelegate.color != color;
}

void drawPaw(Canvas canvas, Rect rect, Color color) {
  final paint = Paint()..color = color;
  void toe(double x, double y, double rx, double ry, [double degrees = 0]) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(degrees * math.pi / 180);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
      paint,
    );
    canvas.restore();
  }

  canvas.save();
  canvas.translate(rect.left, rect.top);
  canvas.scale(rect.width / 24, rect.height / 24);
  toe(12, 16.2, 5.6, 4.7);
  toe(4.6, 11, 2.1, 2.8, -20);
  toe(9.2, 6.4, 2.2, 3);
  toe(14.8, 6.4, 2.2, 3);
  toe(19.4, 11, 2.1, 2.8, 20);
  canvas.restore();
}
