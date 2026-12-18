import 'package:amule_engine/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../providers/amule_providers.dart';

/// Before the system dialog, one sentence on why: a permission asked out of
/// the blue is a permission denied, and Android gives no second chance. Once
/// only, right after there was a file to announce.
Future<void> offerFileReadyNotice(BuildContext context, WidgetRef ref) async {
  if (ref.read(engineLifecycleProvider).notifications !=
      NotificationAccess.canAsk) {
    return;
  }
  final l10n = context.l10n;
  final notifier = ref.read(engineLifecycleProvider.notifier);
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.fileReadyOfferTitle),
      content: Text(l10n.fileReadyOfferBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.fileReadyOfferDecline),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.fileReadyOfferAccept),
        ),
      ],
    ),
  );
  await notifier.answerNotificationOffer(accepted: accepted ?? false);
}
