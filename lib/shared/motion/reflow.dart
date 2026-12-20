import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'preferences.dart';

/// One per vertical list. Retain only geometry across async filter loads,
/// never the old rows, tap handlers or their semantics.
class PkgReflow {
  final _positions = <Object, ({int index, Offset point, double width})>{};

  void retain(Iterable<Object> ids) {
    final current = ids.toSet();
    _positions.removeWhere((id, _) => !current.contains(id));
  }
}

class PkgReflowItem extends SingleChildRenderObjectWidget {
  const PkgReflowItem({super.key, required this.list, required this.id,
    required this.index, required super.child});
  final PkgReflow list;
  final Object id;
  final int index;

  @override
  RenderProxyBox createRenderObject(BuildContext context) => _MovingBox()..configure(this, context);

  @override
  void updateRenderObject(BuildContext context, covariant RenderProxyBox renderObject) {
    (renderObject as _MovingBox).configure(this, context);
  }
}

class _MovingBox extends RenderProxyBox {
  PkgReflow? _list;
  Object? _id;
  int _index = 0;
  ScrollPosition? _scroll;
  Offset _delta = Offset.zero, _shift = Offset.zero;
  Duration? _start;

  void configure(PkgReflowItem row, BuildContext context) {
    final scroll = Scrollable.maybeOf(context)?.position;
    final enabled = PkgMotion.enabled(context) && TickerMode.valuesOf(context).enabled;
    if (!enabled || _id != row.id || _list != row.list || scroll != _scroll) {
      _shift = Offset.zero;
      _start = null;
    }
    _scroll = enabled ? scroll : null;
    _list = row.list;
    _id = row.id;
    _index = row.index;
    if (!enabled) row.list._positions.remove(row.id);
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final scroll = _scroll;
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (scroll != null && viewport != null && scroll.hasPixels && scroll.axisDirection == AxisDirection.down) {
      // Measure after layout, in content coordinates (not screen coordinates).
      final point = localToGlobal(Offset.zero, ancestor: viewport) + Offset(0, scroll.pixels);
      final positions = _list!._positions;
      final old = positions[_id];
      positions[_id!] = (index: _index, point: point, width: size.width);
      final now = SchedulerBinding.instance.currentFrameTimeStamp;
      if (old != null && old.index != _index && old.width == size.width &&
          !scroll.isScrollingNotifier.value && scroll.hasViewportDimension) {
        _delta = old.point + _shift - point;
        _start = _delta.isFinite && _delta.distance <= scroll.viewportDimension ? now : null;
        if (_start == null) _shift = Offset.zero;
      }
      if (_start case final start?) {
        final elapsed = (now - start).inMicroseconds / PkgMotion.enter.inMicroseconds;
        if (elapsed >= 1) {
          _start = null;
          _shift = Offset.zero;
        } else {
          _shift = _delta * (1 - PkgMotion.ease.transform(elapsed));
          SchedulerBinding.instance.addPostFrameCallback((_) {
            if (attached && _start != null) {
              markNeedsPaint();
              markNeedsSemanticsUpdate();
            }
          });
        }
      }
    }
    super.paint(context, offset + _shift);
  }

  @override
  Rect get paintBounds => super.paintBounds.expandToInclude(super.paintBounds.shift(_shift));

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(offset: _shift, position: position,
        hitTest: (result, local) => super.hitTestChildren(result, position: local));

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);
  }
}
