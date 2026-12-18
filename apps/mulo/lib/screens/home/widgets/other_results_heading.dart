import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/app_metrics.dart';

/// «Altri risultati»: above the results missing a word of the search
/// (docs/plans/series_grouping_v2.md, *Relevance is a demotion*). Below it,
/// the most available come first again: without the row, «Prima i più facili
/// da scaricare» would look false.
class OtherResultsHeading extends StatelessWidget {
  const OtherResultsHeading({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          context.l10n.searchOtherResults,
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(color: AppTokens.textSecondary),
        ),
        const SizedBox(width: AppMetrics.spaceSm),
        const Expanded(child: Divider()),
      ],
    );
  }
}
