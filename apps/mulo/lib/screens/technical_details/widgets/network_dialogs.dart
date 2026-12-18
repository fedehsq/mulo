import 'package:amule_api/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:mulo_shared/theme/app_tokens.dart';

import '../../../l10n/l10n.dart';
import '../../../models/http_url.dart';
import '../../../models/network_endpoint.dart';
import '../../../theme/app_metrics.dart';
import '../../../widgets/engine/engine_labels.dart';

/// Runs an engine action asked for now, and tells its outcome in a
/// SnackBar: [success] if it succeeds, the reason if not.
///
/// A rejection from amuled is reported in its own words: it is the only one
/// that knows why (a server we are connected to cannot be removed, for
/// example), and the sentence is not ours to translate.
Future<void> runNetworkAction(
  BuildContext context,
  Future<void> Function() action, {
  required String success,
}) async {
  final l10n = context.l10n;
  // Taken before the wait: once the action is over the widget may be gone,
  // and the SnackBar must be shown anyway.
  final messenger = ScaffoldMessenger.of(context);
  String message;
  try {
    await action();
    message = success;
  } on AmuleException catch (error) {
    message = switch (error) {
      EngineRejectedException(:final message) => l10n.engineRejectedReason(
        message,
      ),
      _ => engineErrorMessage(l10n, error),
    };
  }
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

/// Asks for an `ip:port` address and, if [askName], an optional name.
/// `null` if cancelled.
Future<(NetworkEndpoint, String?)?> showEndpointDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  bool askName = false,
}) => showDialog<(NetworkEndpoint, String?)>(
  context: context,
  builder: (_) => _EndpointDialog(
    title: title,
    confirmLabel: confirmLabel,
    askName: askName,
  ),
);

/// Asks for an `http(s)` URL, prefilled with [initialUrl]. `null` if cancelled.
Future<String?> showUrlDialog(
  BuildContext context, {
  required String title,
  required String initialUrl,
  String? note,
}) => showDialog<String>(
  context: context,
  builder: (_) => _UrlDialog(title: title, initialUrl: initialUrl, note: note),
);

class _EndpointDialog extends HookWidget {
  const _EndpointDialog({
    required this.title,
    required this.confirmLabel,
    required this.askName,
  });

  final String title;
  final String confirmLabel;
  final bool askName;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final address = useTextEditingController();
    final name = useTextEditingController();
    final invalid = useState(false);

    void submit() {
      final endpoint = NetworkEndpoint.tryParse(address.text);
      if (endpoint == null) {
        invalid.value = true;
        return;
      }
      final typedName = name.text.trim();
      Navigator.of(
        context,
      ).pop((endpoint, typedName.isEmpty ? null : typedName));
    }

    return AlertDialog(
      title: Text(title),
      // Scrollable: with enlarged text the two fields and the error do not fit.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: address,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.serverAddressLabel,
                hintText: l10n.serverAddressHint,
                errorText: invalid.value ? l10n.serverAddressInvalid : null,
                errorMaxLines: 3,
              ),
              onChanged: (_) => invalid.value = false,
              onSubmitted: askName ? null : (_) => submit(),
            ),
            if (askName) ...[
              const SizedBox(height: AppMetrics.spaceMd),
              TextField(
                controller: name,
                decoration: InputDecoration(labelText: l10n.serverNameLabel),
                onSubmitted: (_) => submit(),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        TextButton(onPressed: submit, child: Text(confirmLabel)),
      ],
    );
  }
}

class _UrlDialog extends HookWidget {
  const _UrlDialog({required this.title, required this.initialUrl, this.note});

  final String title;
  final String initialUrl;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final url = useTextEditingController(text: initialUrl);
    final invalid = useState(false);
    final note = this.note;

    void submit() {
      final typed = url.text.trim();
      if (!isHttpUrl(typed)) {
        invalid.value = true;
        return;
      }
      Navigator.of(context).pop(typed);
    }

    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (note != null) ...[
              Text(
                note,
                style: textTheme.bodySmall?.copyWith(
                  color: AppTokens.textSecondary,
                ),
              ),
              const SizedBox(height: AppMetrics.spaceSm),
            ],
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: l10n.urlLabel,
                errorText: invalid.value ? l10n.urlInvalid : null,
                errorMaxLines: 3,
              ),
              onChanged: (_) => invalid.value = false,
              onSubmitted: (_) => submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        TextButton(onPressed: submit, child: Text(l10n.actionUpdate)),
      ],
    );
  }
}
