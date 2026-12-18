import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/paired_phones.dart';

import '../../l10n/l10n.dart';
import '../../providers/amule_providers.dart';
import '../../router/routes.dart';
import '../../theme/app_metrics.dart';
import 'widgets/phone_file_card.dart';

/// A paired phone's finished files, to watch here.
///
/// It takes only the pin from the path: it reads the name from the pairings,
/// and asks the phone for the files, which the service looks for on the home
/// network.
class PhoneFilesScreen extends ConsumerWidget {
  const PhoneFilesScreen({required this.pin, super.key});

  final String pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final files = ref.watch(phoneFilesControllerProvider(pin));
    final name = ref.watch(
      pairedPhonesProvider.select(
        (phones) =>
            phones.phones.where((phone) => phone.pin == pin).firstOrNull?.name,
      ),
    );

    // The phone no longer knows us, or the person no longer wants it: ask
    // first, then go back to the list.
    Future<void> forget() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.phoneForgetTitle(name ?? '')),
          content: Text(l10n.phoneForgetBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.actionCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.phoneForget),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      try {
        await ref.read(pairedPhonesProvider.notifier).forget(pin);
      } on Object {
        // The keychain refused the removal (the service logged why): the
        // phone stays, and the person can try again. Uncaught, the error
        // reached the zone and the tap did nothing visible.
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.phoneForgetFailed)));
        }
        return;
      }
      if (context.mounted) context.pop();
    }

    void retry() =>
        ref.read(phoneFilesControllerProvider(pin).notifier).retry();
    void pairAgain() => context.pushReplacement(Routes.phonePairing);

    Widget message(
      String text, {
      String? hint,
      required List<Widget> actions,
    }) => Padding(
      padding: const EdgeInsets.all(AppMetrics.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(text, style: textTheme.bodyMedium, textAlign: TextAlign.center),
          if (hint != null) ...[
            const SizedBox(height: AppMetrics.spaceMd),
            Text(hint, style: textTheme.bodySmall, textAlign: TextAlign.center),
          ],
          const SizedBox(height: AppMetrics.spaceXl),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppMetrics.spaceSm,
            runSpacing: AppMetrics.spaceSm,
            children: actions,
          ),
        ],
      ),
    );

    final searching = Padding(
      padding: const EdgeInsets.all(AppMetrics.spaceXl),
      child: Column(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: AppMetrics.spaceLg),
          Text(l10n.phoneFilesSearching, style: textTheme.bodyMedium),
        ],
      ),
    );

    // Also during a «Riprova», which keeps the previous outcome in `files`:
    // the phone is looked for from scratch, that outcome may no longer hold,
    // and its buttons must not stay enabled.
    final Widget body = switch (files) {
      AsyncValue(isLoading: true) => searching,
      AsyncData(value: PhoneFilesLoaded(files: final list)) when list.isEmpty =>
        message(
          l10n.phoneFilesEmpty,
          actions: [
            OutlinedButton(onPressed: retry, child: Text(l10n.actionRetry)),
          ],
        ),
      AsyncData(value: PhoneFilesLoaded(files: final list)) =>
        ListView.separated(
          padding: const EdgeInsets.all(AppMetrics.spaceLg),
          itemCount: list.length,
          separatorBuilder: (_, _) =>
              const SizedBox(height: AppMetrics.spaceSm),
          itemBuilder: (context, index) => PhoneFileCard(
            file: list[index],
            onTap: () => context.push(Routes.phonePlayOf(pin, list[index].id)),
          ),
        ),
      AsyncData(value: PhoneFilesNotFound()) => message(
        l10n.phoneFilesNotFound,
        hint: l10n.phoneFilesNotFoundHint,
        actions: [
          OutlinedButton(
            onPressed: pairAgain,
            child: Text(l10n.phonePairAgain),
          ),
          FilledButton(onPressed: retry, child: Text(l10n.actionRetry)),
        ],
      ),
      AsyncData(value: PhoneFilesRevoked()) => message(
        l10n.phoneFilesRevoked,
        actions: [
          OutlinedButton(onPressed: forget, child: Text(l10n.phoneForget)),
          FilledButton(onPressed: pairAgain, child: Text(l10n.phonePairAgain)),
        ],
      ),
      // The keychain not answering: the only thing that throws here.
      AsyncError() => message(
        l10n.phonesLoadFailed,
        actions: [
          FilledButton(onPressed: retry, child: Text(l10n.actionRetry)),
        ],
      ),
      AsyncLoading() => searching,
    };

    return Scaffold(
      appBar: AppBar(
        // The name the phone gave itself: not translated.
        title: Text(name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: l10n.actionRetry,
            onPressed: files.isLoading ? null : retry,
            icon: const Icon(Icons.refresh, size: AppMetrics.iconMd),
          ),
          IconButton(
            tooltip: l10n.phoneForget,
            onPressed: forget,
            icon: const Icon(Icons.link_off_outlined, size: AppMetrics.iconMd),
          ),
        ],
      ),
      body: SafeArea(child: body),
    );
  }
}
