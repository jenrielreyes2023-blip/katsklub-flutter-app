import 'dart:math' as math;
import 'dart:ui' show Size;

/// The screen the app was drawn for. `.w`, `.h`, `.r` and `.sp` grow from here.
const Size kDesignSize = Size(360, 690);

/// Widest and tallest screen that still makes things bigger (a usual 6.6 inch
/// phone). Larger phones keep these sizes and show more content instead.
const Size kLargestScaledScreen = Size(393, 873);

/// Design size to give ScreenUtil for [screen], so its scale stops growing at
/// [kLargestScaledScreen].
Size designSizeFor(Size screen) {
  return Size(
    math.max(
      kDesignSize.width,
      screen.width * kDesignSize.width / kLargestScaledScreen.width,
    ),
    math.max(
      kDesignSize.height,
      screen.height * kDesignSize.height / kLargestScaledScreen.height,
    ),
  );
}
