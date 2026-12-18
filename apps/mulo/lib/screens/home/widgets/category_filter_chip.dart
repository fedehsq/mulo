import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../theme/app_metrics.dart';
import '../../../theme/app_theme.dart';
import 'tap_area.dart';

/// A category filter under the search bar: filled when selected.
class CategoryFilterChip extends StatelessWidget {
  const CategoryFilterChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final background = selected ? AppTokens.primary : AppTokens.surfaceAlt;
    final foreground = selected ? AppTokens.onPrimary : AppTokens.textSecondary;

    return TapArea(
      borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
      onTap: onTap,
      // The shadow is not in the `Ink`: see [_OuterShadowPainter].
      child: CustomPaint(
        painter: selected ? const _OuterShadowPainter() : null,
        // `Ink`: a `DecoratedBox` would cover the ink (see [TapArea]).
        child: Ink(
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppMetrics.radiusPill),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppMetrics.spaceMd,
              vertical: AppMetrics.spaceSm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: AppMetrics.iconSm, color: foreground),
                const SizedBox(width: AppMetrics.spaceXs),
                Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(color: foreground),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The selected chip's shadow, painted only outside the pill.
///
/// In the `Ink`'s decoration it came out clipped at the sides: the ink
/// paints on [TapArea]'s Material, which clips it to its own size, and in
/// width that size is the chip. Here it is painted with the rest of the
/// widget, without that clip but above the background: so as to cover
/// neither it nor the ink, the pill's inside is cut out, where under a solid
/// background the shadow was not visible anyway.
class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter();

  static const _shadow = BoxDecoration(
    borderRadius: BorderRadius.all(Radius.circular(AppMetrics.radiusPill)),
    boxShadow: AppTheme.softShadow,
  );

  // How far the shadow reaches outside the pill: the clip must contain all
  // of it, and nothing more (with `Rect.largest` the engine worked on an
  // infinite rectangle). A Gaussian blur is visible up to three standard
  // deviations.
  static final double _shadowReach = AppTheme.softShadow
      .map(
        (shadow) =>
            shadow.spreadRadius + shadow.offset.distance + shadow.blurSigma * 3,
      )
      .reduce(max);

  @override
  void paint(Canvas canvas, Size size) {
    final pill = _shadow.borderRadius!
        .resolve(TextDirection.ltr)
        .toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(_shadowReach))
          ..addRRect(pill),
      );
    _shadow.createBoxPainter().paint(
      canvas,
      Offset.zero,
      ImageConfiguration(size: size),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter oldDelegate) => false;
}
