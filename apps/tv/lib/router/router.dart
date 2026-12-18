import 'package:go_router/go_router.dart';

import '../screens/pairing/pairing_screen.dart';
import '../screens/phone_files/phone_files_screen.dart';
import '../screens/phone_play/phone_play_screen.dart';
import '../screens/phones/phones_screen.dart';
import 'args/phone_play_args.dart';
import 'routes.dart';

/// The TV's navigation graph.
///
/// Built once only, by `bootstrap.dart`. [stubs] is for tests: it replaces a
/// route's screen — the key is its constant in `Routes` — leaving the graph
/// real.
///
/// The remote's "back" key is the system's: go_router pops the top screen,
/// and from the first one the app is left.
GoRouter createRouter({Map<String, GoRouterWidgetBuilder> stubs = const {}}) {
  GoRouterWidgetBuilder destination(String path, GoRouterWidgetBuilder real) =>
      stubs[path] ?? real;

  return GoRouter(
    initialLocation: Routes.home,
    routes: [
      GoRoute(
        path: Routes.home,
        builder: destination(
          Routes.home,
          (context, state) => const PhonesScreen(),
        ),
      ),
      GoRoute(
        path: Routes.pairing,
        builder: destination(
          Routes.pairing,
          (context, state) => const PairingScreen(),
        ),
      ),
      GoRoute(
        path: Routes.phoneFiles,
        builder: destination(
          Routes.phoneFiles,
          // The segment is required: without it, go_router does not match the
          // route.
          (context, state) =>
              PhoneFilesScreen(pin: state.pathParameters['pin']!),
        ),
      ),
      GoRoute(
        path: Routes.phonePlay,
        builder: destination(
          Routes.phonePlay,
          (context, state) => PhonePlayScreen(args: PhonePlayArgs.of(state)),
        ),
      ),
    ],
  );
}
