import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../theme/app_theme.dart';
import '../../theme/tv_metrics.dart';

/// A card chosen with the remote: the arrows reach it, OK opens it, and when
/// focused it shows from three metres away (the ring and the darker
/// background).
///
/// OK arrives as [ActivateIntent], which Flutter already binds to the remote's
/// centre key: `InkWell` receives it as a tap.
class TvFocusCard extends StatefulWidget {
  const TvFocusCard({
    required this.icon,
    required this.title,
    required this.onPressed,
    this.subtitle,
    this.autofocus = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  State<TvFocusCard> createState() => _TvFocusCardState();
}

class _TvFocusCardState extends State<TvFocusCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: TvMetrics.cardMaxWidth),
      child: Material(
        color: AppTokens.transparent,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(TvMetrics.radiusCard),
          onFocusChange: (focused) => setState(() => _focused = focused),
          onTap: widget.onPressed,
          child: Ink(
            decoration: _focused ? AppTheme.cardFocused : AppTheme.cardSurface,
            padding: const EdgeInsets.all(TvMetrics.spaceMd),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: TvMetrics.iconLg,
                  color: AppTokens.primaryDeep,
                ),
                const SizedBox(width: TvMetrics.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (widget.subtitle case final subtitle?)
                        Text(subtitle, style: textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
