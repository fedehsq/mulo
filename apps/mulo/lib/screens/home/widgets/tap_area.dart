import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../theme/app_metrics.dart';

/// The tap area of a control drawn smaller: at least
/// [AppMetrics.minTapTarget] per side, with the drawing in the centre.
///
/// The mockup draws pills and chips of 22-36dp, which is fine for the eye; a
/// finger misses them, though. The drawing stays the mockup's, and only the
/// area that answers the tap grows — the deviation written down in
/// [AppMetrics.minTapTarget].
class TapArea extends StatelessWidget {
  const TapArea({
    required this.onTap,
    required this.child,
    this.borderRadius,
    this.customBorder,
    super.key,
  });

  /// `null`: the control cannot be tapped right now.
  final VoidCallback? onTap;
  final Widget child;

  /// The shape of the drawing, not of the area: the ink follows it.
  final BorderRadius? borderRadius;
  final ShapeBorder? customBorder;

  @override
  Widget build(BuildContext context) {
    // The `InkWell` wraps the drawing, and the 48 area sits outside, in
    // [_TapPadding]. Before, the `InkWell` was the whole area: ink and the
    // mouse hover veil filled 48dp with the drawing's radius, and around a
    // «Scarica» 32 high a rectangle bigger than the button lit up, spilling
    // above and below (on the Mac hovering the pointer over it was enough).
    // It is what Material's buttons do (`MaterialTapTargetSize.padded`).
    //
    // A transparent Material of its own: the ink paints on the nearest
    // Material, and without this it was the page's, under the card or the
    // selector holding the control, and the tap could not be seen. The
    // control's background, for the same reason, is an `Ink` and not a
    // `DecoratedBox`.
    return _TapPadding(
      minSize: const Size.square(AppMetrics.minTapTarget),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: borderRadius,
          customBorder: customBorder,
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }
}

/// Brings the area to at least [minSize] with the child in the centre, and a
/// tap in the margin around the child is redirected to the child's centre:
/// the drawing's `InkWell` answers, and the ink starts from there. The same
/// as Material buttons' `_InputPadding`, which is private though.
class _TapPadding extends SingleChildRenderObjectWidget {
  const _TapPadding({required this.minSize, required super.child});

  final Size minSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTapPadding(minSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTapPadding renderObject,
  ) {
    renderObject.minSize = minSize;
  }
}

class _RenderTapPadding extends RenderShiftedBox {
  _RenderTapPadding(this._minSize) : super(null);

  Size get minSize => _minSize;
  Size _minSize;
  set minSize(Size value) {
    if (_minSize == value) return;
    _minSize = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      math.max(child!.getMinIntrinsicWidth(height), minSize.width);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      math.max(child!.getMaxIntrinsicWidth(height), minSize.width);

  @override
  double computeMinIntrinsicHeight(double width) =>
      math.max(child!.getMinIntrinsicHeight(width), minSize.height);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      math.max(child!.getMaxIntrinsicHeight(width), minSize.height);

  // Loose constraints for the child, as the previous `Align` did: in a row
  // with no maximum height the area is as big as the drawing, or 48 if that
  // is smaller, and does not grow to infinity.
  Size _sizeFor(BoxConstraints constraints, Size childSize) =>
      constraints.constrain(
        Size(
          math.max(childSize.width, minSize.width),
          math.max(childSize.height, minSize.height),
        ),
      );

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeFor(constraints, child!.getDryLayout(constraints.loosen()));

  @override
  void performLayout() {
    child!.layout(constraints.loosen(), parentUsesSize: true);
    size = _sizeFor(constraints, child!.size);
    final childParentData = child!.parentData! as BoxParentData;
    childParentData.offset = Alignment.center.alongOffset(
      size - child!.size as Offset,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (super.hitTest(result, position: position)) return true;
    // Outside the area it does not answer: Material's control does not check
    // it, and relies on the parent.
    if (!size.contains(position)) return false;
    final center = child!.size.center(Offset.zero);
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(center),
      position: center,
      hitTest: (result, position) => child!.hitTest(result, position: center),
    );
  }
}
