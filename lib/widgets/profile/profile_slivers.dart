import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// One tab below the pinned tab bar of the profile.
///
/// A tab that is not [active] takes no space and is not laid out or painted,
/// but its cards stay alive, so coming back to it builds nothing again.
///
/// The active tab always fills the screen below the pinned headers. Without
/// that, switching to a short tab would pull the whole header back down.
class ProfileTabSliver extends SingleChildRenderObjectWidget {
  const ProfileTabSliver({
    super.key,
    required this.active,
    required this.pinnedExtent,
    this.precache = true,
    required Widget sliver,
  }) : super(child: sliver);

  final bool active;

  /// Height of the headers that stay on top: the toolbar and the tab bar.
  final double pinnedExtent;

  /// Whether to also build what is just outside the screen. Off while a new
  /// tab opens, so its first frame only builds what can be seen.
  final bool precache;

  @override
  RenderProfileTabSliver createRenderObject(BuildContext context) =>
      RenderProfileTabSliver(active, pinnedExtent, precache);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderProfileTabSliver renderObject,
  ) =>
      renderObject.update(active, pinnedExtent, precache);

  @override
  SingleChildRenderObjectElement createElement() =>
      _ProfileTabSliverElement(this);
}

class _ProfileTabSliverElement extends SingleChildRenderObjectElement {
  _ProfileTabSliverElement(ProfileTabSliver super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    if ((widget as ProfileTabSliver).active) {
      super.debugVisitOnstageChildren(visitor);
    }
  }
}

class RenderProfileTabSliver extends RenderProxySliver {
  RenderProfileTabSliver(this._active, this._pinnedExtent, this._precache);

  bool _active;
  double _pinnedExtent;
  bool _precache;

  void update(bool active, double pinnedExtent, bool precache) {
    if (active == _active &&
        pinnedExtent == _pinnedExtent &&
        precache == _precache) {
      return;
    }
    if (active != _active) markNeedsSemanticsUpdate();
    _active = active;
    _pinnedExtent = pinnedExtent;
    _precache = precache;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    if (!_active) {
      geometry = SliverGeometry.zero;
      return;
    }
    child!.layout(
      _precache
          ? constraints
          : constraints.copyWith(
              cacheOrigin: 0,
              remainingCacheExtent: constraints.remainingPaintExtent,
            ),
      parentUsesSize: true,
    );
    final content = child!.geometry!;
    final fill = constraints.viewportMainAxisExtent - _pinnedExtent;
    geometry = content.scrollOffsetCorrection != null ||
            content.scrollExtent >= fill
        ? content
        : content.copyWith(
            scrollExtent: fill,
            maxPaintExtent: math.max(content.maxPaintExtent, fill),
          );
  }

  @override
  bool paintsChild(RenderObject child) => _active;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_active) super.paint(context, offset);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_active) super.visitChildrenForSemantics(visitor);
  }
}

/// A box in a scroll view that may change height while it is scrolled out of
/// sight (a late Gift Wall, for example) without moving what is on screen.
class AnchoredSliverToBoxAdapter extends SingleChildRenderObjectWidget {
  const AnchoredSliverToBoxAdapter({super.key, super.child});

  @override
  RenderSliverToBoxAdapter createRenderObject(BuildContext context) =>
      _RenderAnchoredSliver();
}

class _RenderAnchoredSliver extends RenderSliverToBoxAdapter {
  double? _extent;

  @override
  void performLayout() {
    super.performLayout();
    final before = _extent;
    final now = geometry!.scrollExtent;
    _extent = now;
    if (before == null || (now - before).abs() < precisionErrorTolerance) {
      return;
    }
    final hidden = constraints.scrollOffset + constraints.overlap;
    if (constraints.scrollOffset > 0 && hidden >= before - 0.5) {
      geometry = SliverGeometry(scrollOffsetCorrection: now - before);
    }
  }
}
