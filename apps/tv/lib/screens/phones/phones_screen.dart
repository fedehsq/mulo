import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/paired_phones.dart';

import '../../config/env.dart';
import '../../l10n/l10n.dart';
import '../../providers/tv_providers.dart';
import '../../router/routes.dart';
import '../../theme/tv_metrics.dart';
import '../../widgets/common/tv_focus_card.dart';
import '../../widgets/common/tv_frame.dart';
import '../../widgets/common/tv_message.dart';

/// The first screen: one card per paired phone, and last the one that pairs a
/// new one. Without phones there is only that one, focused.
class PhonesScreen extends ConsumerWidget {
  const PhonesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final phones = ref.watch(pairedPhonesProvider);

    final pairCard = TvFocusCard(
      icon: Icons.qr_code_2_outlined,
      title: l10n.phonesPairAction,
      subtitle: phones.phones.isEmpty ? l10n.phonesEmpty : null,
      autofocus: phones.phones.isEmpty,
      onPressed: () => context.push(Routes.pairing),
    );

    final Widget body = switch (phones.status) {
      PairedPhonesStatus.loading => const Center(
        child: CircularProgressIndicator(),
      ),
      PairedPhonesStatus.failed => TvMessage(
        text: l10n.phonesLoadFailed,
        danger: true,
        actions: [
          (l10n.actionRetry, ref.read(pairedPhonesProvider.notifier).reload),
        ],
      ),
      PairedPhonesStatus.ready => ListView(
        children: [
          Text(l10n.phonesIntro, style: textTheme.bodyMedium),
          const SizedBox(height: TvMetrics.spaceLg),
          for (final (index, phone) in phones.phones.indexed) ...[
            TvFocusCard(
              icon: Icons.smartphone_outlined,
              // The name the phone gave itself: not translated.
              title: phone.name,
              subtitle: l10n.phonePairedOn(
                DateTime.fromMillisecondsSinceEpoch(phone.pairedAtMs),
              ),
              autofocus: index == 0,
              onPressed: () => context.push(Routes.phoneFilesOf(phone.pin)),
            ),
            const SizedBox(height: TvMetrics.spaceMd),
          ],
          pairCard,
        ],
      ),
    };

    // The app's name, alone, as the first screen's title.
    return TvFrame(title: Env.appName, child: body);
  }
}
