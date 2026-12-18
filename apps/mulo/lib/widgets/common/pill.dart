import 'package:material_ui/material_ui.dart';

import '../../theme/app_metrics.dart';

/// The mockup's pill: a fully rounded solid background around a short row —
/// a tag, a count, a status.
///
/// A widget and not a decoration: it was repeated in nine places with the
/// same radius and only two paddings, and a copy that changes the radius
/// silently stops looking like the others.
class Pill extends StatelessWidget {
  const Pill({
    required this.color,
    required this.child,
    this.padding = tagPadding,
    this.tappable = false,
    super.key,
  });

  /// The tag: low, almost as tall as the text. See [AppMetrics.spaceXxs].
  static const EdgeInsets tagPadding = EdgeInsets.symmetric(
    horizontal: AppMetrics.spaceSm,
    vertical: AppMetrics.spaceXxs,
  );

  /// The badge with a value to read: a little more air.
  static const EdgeInsets badgePadding = EdgeInsets.symmetric(
    horizontal: AppMetrics.spaceSm,
    vertical: AppMetrics.spaceXs,
  );

  /// The status pill with the dot.
  static const EdgeInsets statusPadding = EdgeInsets.symmetric(
    horizontal: AppMetrics.spaceMd,
    vertical: AppMetrics.spaceXs,
  );

  final Color color;
  final Widget child;
  final EdgeInsets padding;

  /// The pill inside an `InkWell`: the background is an `Ink`, which the ink
  /// does not cover. Not always: an `Ink` paints on the nearest Material, and
  /// a pill inside a card would end up under the card's background.
  final bool tappable;

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
    );
    if (tappable) {
      return Ink(decoration: decoration, padding: padding, child: child);
    }
    return DecoratedBox(
      decoration: decoration,
      child: Padding(padding: padding, child: child),
    );
  }
}
