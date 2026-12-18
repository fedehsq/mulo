import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../theme/tv_metrics.dart';

/// An outcome to read and the buttons to go on: a spinner or an icon above,
/// the text, a hint below. The first button takes the focus, so OK does the
/// most likely thing at once.
class TvMessage extends StatelessWidget {
  const TvMessage({
    required this.text,
    this.actions = const [],
    this.hint,
    this.icon,
    this.busy = false,
    this.danger = false,
    super.key,
  });

  final String text;

  /// Each button's label and action, the first filled and focused.
  final List<(String, VoidCallback)> actions;
  final String? hint;

  /// Drawn in the success green: it is the only outcome with an icon.
  final IconData? icon;
  final bool busy;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: TvMetrics.cardMaxWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              const CircularProgressIndicator(),
              const SizedBox(height: TvMetrics.spaceLg),
            ],
            if (icon case final icon?) ...[
              Icon(icon, size: TvMetrics.iconXl, color: AppTokens.success),
              const SizedBox(height: TvMetrics.spaceLg),
            ],
            Text(
              text,
              style: textTheme.bodyLarge?.copyWith(
                color: danger ? AppTokens.danger : null,
              ),
              textAlign: TextAlign.center,
            ),
            if (hint case final hint?) ...[
              const SizedBox(height: TvMetrics.spaceMd),
              Text(
                hint,
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: TvMetrics.spaceXl),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: TvMetrics.spaceMd,
                runSpacing: TvMetrics.spaceMd,
                children: [
                  for (final (index, (label, onPressed)) in actions.indexed)
                    index == 0
                        ? FilledButton(
                            autofocus: true,
                            onPressed: onPressed,
                            child: Text(label),
                          )
                        : OutlinedButton(
                            onPressed: onPressed,
                            child: Text(label),
                          ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
