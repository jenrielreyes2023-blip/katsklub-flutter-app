import 'package:flutter/widgets.dart';

/// Returns `true` when the user has requested reduced motion at the OS level:
/// - Flutter 3.50's [MediaQuery.reduceMotionOf] (iOS "Reduce Motion")
/// - [MediaQuery.disableAnimationsOf] (Android "Remove animations")
///
/// Uses granular [MediaQuery] aspect lookups so widgets only rebuild when
/// these specific accessibility flags change.
bool shouldReduceMotion(BuildContext context) {
  return MediaQuery.reduceMotionOf(context) ||
      MediaQuery.disableAnimationsOf(context);
}
