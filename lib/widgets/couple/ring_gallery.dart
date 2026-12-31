import 'package:flutter/material.dart';

import '../tasks/task_page_parts.dart';
import 'ring_design.dart';
import 'ring_effects.dart';

class RingGallery extends StatefulWidget {
  const RingGallery(
      {super.key, required this.background, required this.onOpen});

  final Color background;
  final void Function(RingDesign, int) onOpen;

  @override
  State<RingGallery> createState() => _RingGalleryState();
}

class _RingGalleryState extends State<RingGallery> {
  int _angle = 0;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.background,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Luxury Rings',
                      style: TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w700)),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _angle++),
                  icon: const Icon(Icons.sync_rounded, size: 17),
                  label: const Text('Switch angles',
                      style: TextStyle(fontSize: 12)),
                ),
              ],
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
                        onTap: () =>
                            widget.onOpen(ring, _angle % ring.views.length),
                        child: Column(
                          children: [
                            _Thumbnail(ring, _angle % ring.views.length),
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
  const _Thumbnail(this.ring, this.index);
  final RingDesign ring;
  final int index;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: DecoratedBox(
          decoration: ring.decoration(14),
          child: FractionallySizedBox(
            widthFactor: .79,
            heightFactor: .79,
            child: Image(
                image: ring.views[index].image,
                fit: BoxFit.contain,
                excludeFromSemantics: true),
          ),
        ),
      );
}

class RingViewer extends StatefulWidget {
  const RingViewer(this.ring, this.initialAngle, {super.key});
  final RingDesign ring;
  final int initialAngle;

  @override
  State<RingViewer> createState() => RingViewerState();
}

class RingViewerState extends State<RingViewer> {
  double _drag = 0;
  late int _index = widget.initialAngle;
  void _change(int step) =>
      setState(() => _index = (_index + step) % widget.ring.views.length);

  @override
  Widget build(BuildContext context) {
    final ring = widget.ring;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        label: 'View ${_index + 1} of ${ring.views.length}',
        liveRegion: true,
        child: GestureDetector(
          onTap: () => _change(1),
          onHorizontalDragStart: (_) => _drag = 0,
          onHorizontalDragUpdate: (details) => _drag += details.delta.dx,
          onHorizontalDragEnd: (details) {
            final speed = details.primaryVelocity ?? 0;
            if (_drag.abs() > 24 || speed.abs() > 250) {
              _change((_drag == 0 ? speed : _drag) < 0 ? 1 : -1);
            }
          },
          child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: ring.decoration(18),
                clipBehavior: Clip.antiAlias,
                child: MediaQuery.disableAnimationsOf(context)
                    ? FractionallySizedBox(
                        widthFactor: .76,
                        heightFactor: .76,
                        child: Image(image: ring.views[_index].image))
                    : RingEffects(design: ring, angle: _index),
              )),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        IconButton(
            tooltip: 'Previous angle',
            onPressed: () => _change(-1),
            icon: const Icon(Icons.chevron_left_rounded)),
        Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final (i, _) in ring.views.indexed)
            Flexible(
                child: Semantics(
              button: true,
              selected: _index == i,
              label: 'View ${i + 1}',
              child: GestureDetector(
                onTap: () => setState(() => _index = i),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 60),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: _index == i
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                        width: 2),
                  ),
                  child: _Thumbnail(ring, i),
                ),
              ),
            )),
        ])),
        IconButton(
            tooltip: 'Next angle',
            onPressed: () => _change(1),
            icon: const Icon(Icons.chevron_right_rounded)),
      ]),
    ]);
  }
}
