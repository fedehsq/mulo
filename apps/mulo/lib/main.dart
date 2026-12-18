import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'bootstrap.dart';
import 'config/env.dart';
import 'l10n/l10n.dart';
import 'providers/app_router.dart';
import 'providers/retry_policy.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  final overrides = await bootstrap();

  runApp(
    ProviderScope(
      overrides: overrides,
      // It goes to **every** container, the tests' included: it belongs to
      // the container, not to the providers. See `retry_policy.dart`.
      retry: noAutomaticRetry,
      child: const App(),
    ),
  );
}

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      // The title the system shows above the thumbnail in the list of open
      // apps. It is a proper name, so it does not go through the translated
      // texts: it comes from `Env`, which is also what the guard test compares
      // with the launcher label in the manifest.
      title: Env.appName,

      // No `locale`: the phone picks the language, and when it is not one of
      // ours `MaterialApp` falls back to the **first** of [appLocales].
      supportedLocales: appLocales,
      localizationsDelegates: appLocalizationsDelegates,

      // One theme, light. See `AppTheme`: the missing `darkTheme` is not an
      // oversight.
      theme: AppTheme.light,

      routerConfig: ref.watch(appRouterProvider),
    );
  }
}
