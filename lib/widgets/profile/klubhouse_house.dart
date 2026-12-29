import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../models/user.dart';
import '../../models/voice_room.dart';
import '../tasks/embedded_images.dart';

/// The little house below the avatar of someone who has a Klubhouse. It opens
/// the room. Blue for men and pink for women; honey for everyone else, also
/// when the gender is hidden, so the colour does not give it away.
class KlubhouseHouse extends StatelessWidget {
  const KlubhouseHouse({
    super.key,
    required this.user,
    required this.room,
    required this.size,
    required this.onTap,
  });

  final User user;
  final VoiceRoom room;
  final double size;
  final VoidCallback onTap;

  static MemoryImage imageFor(User user) {
    final gender =
        user.profileShowGender ? user.gender?.trim().toLowerCase() : null;
    return klubhouseImages[switch (gender) {
      'male' || 'm' => 0,
      'female' || 'f' => 1,
      _ => 2,
    }];
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: room.isLocked ? 'Open Klubhouse, locked' : 'Open Klubhouse',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: Center(
            child: SizedBox.square(
              dimension: size,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: Image(
                      image: imageFor(user),
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                  if (room.isLocked)
                    Positioned(
                      right: -size * .1,
                      bottom: -size * .04,
                      child: Container(
                        padding: EdgeInsets.all(1.5.r),
                        decoration: const BoxDecoration(
                          color: Color(0xFF3B3E47),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.lock_rounded,
                          size: size * .3,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
}
