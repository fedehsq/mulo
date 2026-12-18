import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/paired_phones.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../l10n/l10n.dart';
import '../../providers/amule_providers.dart';
import '../../router/routes.dart';
import '../../theme/app_metrics.dart';
import 'widgets/phone_card.dart';

/// The «Sul telefono» tab, where this device acts as a home sharing client:
/// the paired phones, each with its files, and the button that shows the QR
/// to pair one.
class PhonesTabView extends ConsumerWidget {
  const PhonesTabView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final phones = ref.watch(pairedPhonesProvider);

    return ListView(
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      children: [
        Text(l10n.phonesTitle, style: textTheme.titleSmall),
        const SizedBox(height: AppMetrics.spaceXs),
        Text(l10n.phonesIntro, style: textTheme.bodySmall),
        const SizedBox(height: AppMetrics.spaceMd),
        ...switch (phones.status) {
          PairedPhonesStatus.loading => [
            const Center(child: CircularProgressIndicator()),
          ],
          PairedPhonesStatus.failed => [
            Text(
              l10n.phonesLoadFailed,
              style: textTheme.bodyMedium?.copyWith(color: AppTokens.danger),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: ref.read(pairedPhonesProvider.notifier).reload,
                child: Text(l10n.actionRetry),
              ),
            ),
          ],
          PairedPhonesStatus.ready when phones.phones.isEmpty => [
            Text(l10n.phonesEmpty, style: textTheme.bodyMedium),
          ],
          PairedPhonesStatus.ready => [
            for (final phone in phones.phones) ...[
              PhoneCard(
                phone: phone,
                onTap: () => context.push(Routes.phoneFilesOf(phone.pin)),
              ),
              const SizedBox(height: AppMetrics.spaceSm),
            ],
          ],
        },
        const SizedBox(height: AppMetrics.spaceLg),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => context.push(Routes.phonePairing),
            icon: const Icon(Icons.qr_code_2_outlined, size: AppMetrics.iconMd),
            label: Text(l10n.phonesPairAction),
          ),
        ),
      ],
    );
  }
}
