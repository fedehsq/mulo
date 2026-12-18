import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
      // It goes to **every** container, the tests' included: it belongs to the
      // container, not to the providers. See `retry_policy.dart`.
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
      // A proper name: it does not go through the translated texts. The guard
      // test compares it with the launcher label in the manifest.
      title: Env.appName,
      // No `locale`: the TV chooses the language, and when it is not one of
      // ours `MaterialApp` falls back to the **first** of [appLocales].
      supportedLocales: appLocales,
      localizationsDelegates: appLocalizationsDelegates,
      theme: AppTheme.light,
      routerConfig: ref.watch(appRouterProvider),
    );
  }
}
