import 'package:flutter/material.dart';

import '../tasks/task_page_parts.dart';
import 'ring_design.dart';

class RingGallery extends StatelessWidget {
  const RingGallery(
      {super.key, required this.background, required this.onOpen});

  final Color background;
  final ValueChanged<RingDesign> onOpen;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
        child: Column(
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('Luxury Rings',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
            ),
            LayoutBuilder(builder: (context, constraints) {
              final width = ((constraints.maxWidth - 20) / 3).floorToDouble();
              return Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 14,
                children: [
                  for (final ring in RingDesign.values)
                    SizedBox(
                      width: width,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => onOpen(ring),
                        child: Column(
                          children: [
                            _Thumbnail(ring),
                            const SizedBox(height: 6),
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(ring.title,
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600))),
                            const SizedBox(height: 3),
                            Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const KatsCoinIcon(size: 12),
                                  const SizedBox(width: 3),
                                  Text(formatCount(ring.ring.price),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xffd97706))),
                                ]),
                          ],
                        ),
                      ),
                    )
                ],
              );
            })
          ],
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.ring);
  final RingDesign ring;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: DecoratedBox(
          decoration: ring.decoration(14),
          child: FractionallySizedBox(
            widthFactor: .79,
            heightFactor: .79,
            child: Image(
                image: ring.views.first.image,
                fit: BoxFit.contain,
                excludeFromSemantics: true),
          ),
        ),
      );
}
