import 'package:amule_lan/models.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mulo_shared/models/paired_phones.dart';

import '../../l10n/l10n.dart';
import '../../providers/tv_providers.dart';
import '../../router/routes.dart';
import '../../theme/tv_metrics.dart';
import '../../widgets/common/tv_focus_card.dart';
import '../../widgets/common/tv_frame.dart';
import '../../widgets/common/tv_message.dart';
import 'widgets/file_size_label.dart';

/// A paired phone's finished files, one under the other: the first has the
/// focus, OK opens it in the player.
///
/// It takes only the pin from the path: it reads the name from the pairings,
/// and asks the phone, which the service looks for on the home network, for
/// the files.
class PhoneFilesScreen extends ConsumerWidget {
  const PhoneFilesScreen({required this.pin, super.key});

  final String pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final files = ref.watch(phoneFilesControllerProvider(pin));
    final name = ref.watch(
      pairedPhonesProvider.select(
        (phones) =>
            phones.phones.where((phone) => phone.pin == pin).firstOrNull?.name,
      ),
    );

    // Ask first, then go back to the list. The focus starts on «Annulla»: one
    // OK too many forgets nothing.
    Future<void> forget() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.phoneForgetTitle(name ?? '')),
          content: Text(l10n.phoneForgetBody),
          actions: [
            OutlinedButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.actionCancel),
            ),
            OutlinedButton(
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
    void pairAgain() => context.pushReplacement(Routes.pairing);

    final searching = TvMessage(text: l10n.phoneFilesSearching, busy: true);

    // During a «Riprova» too, which keeps the earlier outcome in `files`: the
    // phone is searched for from scratch, and the earlier buttons must not
    // stay.
    final Widget body = switch (files) {
      AsyncValue(isLoading: true) => searching,
      AsyncData(value: PhoneFilesLoaded(files: final list)) when list.isEmpty =>
        TvMessage(
          text: l10n.phoneFilesEmpty,
          actions: [(l10n.actionRetry, retry), (l10n.phoneForget, forget)],
        ),
      AsyncData(value: PhoneFilesLoaded(files: final list)) => ListView(
        children: [
          // Above the list, one step up from the first file: a phone must always
          // be forgettable, not only when it does not answer.
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: forget,
              child: Text(l10n.phoneForget),
            ),
          ),
          const SizedBox(height: TvMetrics.spaceMd),
          for (final (index, file) in list.indexed) ...[
            TvFocusCard(
              icon: switch (file.kind) {
                PhoneFileKind.video => Icons.movie_outlined,
                PhoneFileKind.audio => Icons.music_note_outlined,
              },
              // It comes from strangers: shown, not interpreted.
              title: file.name,
              subtitle: l10n.phoneFileDetails(switch (file.kind) {
                PhoneFileKind.video => l10n.phoneFileKindVideo,
                PhoneFileKind.audio => l10n.phoneFileKindAudio,
              }, fileSizeLabel(l10n, file.sizeBytes)),
              autofocus: index == 0,
              onPressed: () => context.push(Routes.phonePlayOf(pin, file.id)),
            ),
            const SizedBox(height: TvMetrics.spaceMd),
          ],
        ],
      ),
      AsyncData(value: PhoneFilesNotFound()) => TvMessage(
        text: l10n.phoneFilesNotFound,
        hint: l10n.phoneFilesNotFoundHint,
        actions: [
          (l10n.actionRetry, retry),
          (l10n.phonePairAgain, pairAgain),
          (l10n.phoneForget, forget),
        ],
      ),
      AsyncData(value: PhoneFilesRevoked()) => TvMessage(
        text: l10n.phoneFilesRevoked,
        actions: [(l10n.phonePairAgain, pairAgain), (l10n.phoneForget, forget)],
      ),
      // The keychain not answering: the only thing that throws here.
      AsyncError() => TvMessage(
        text: l10n.phonesLoadFailed,
        danger: true,
        actions: [(l10n.actionRetry, retry)],
      ),
      AsyncLoading() => searching,
    };

    // The name the phone gave itself: not translated.
    return TvFrame(title: name ?? '', child: body);
  }
}
