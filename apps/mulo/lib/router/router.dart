import 'package:amule_lan/amule_lan.dart' show PairingOffer, parsePairingQuery;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:go_router/go_router.dart';

import '../screens/home/home_screen.dart';
import '../screens/pair_confirm/pair_confirm_screen.dart';
import '../screens/phone_files/phone_files_screen.dart';
import '../screens/phone_pairing/phone_pairing_screen.dart';
import '../screens/phone_play/phone_play_screen.dart';
import '../screens/preview/preview_screen.dart';
import '../screens/technical_details/technical_details_screen.dart';
import 'args/phone_play_args.dart';
import 'routes.dart';

/// The application's navigation graph.
///
/// Built once, by `bootstrap.dart`: a `GoRouter` recreated at every rebuild
/// would lose the navigation stack, and one born inside a provider would be out
/// of reach of the services bootstrap wires.
///
/// [stubs] is for tests, and the app does not pass it: it replaces the screen
/// of a route — the key is its constant in `Routes` — leaving the graph real.
/// So the screen under test really navigates, and the destination does not
/// bring its own dependencies along.
///
/// [onPairingLink] receives the offer read from the pairing link (`null` if
/// the grammar rejected it): `bootstrap()` wires it to
/// `PairingOfferService.receive`. The redirect of [Routes.pairLink] calls it
/// and goes to [Routes.pairConfirm], so the secret does not stay in the
/// location.
///
/// [phoneClient] says whether this device acts as a home sharing client
/// (`bootstrap()` knows, having built the phones' service or not). Without it,
/// the `/phones/...` routes go back home: on the phone the activity is
/// exported, and an explicit intent from another app reaches any route — even
/// the one that would open the pairing listener on the LAN.
GoRouter createRouter({
  Map<String, GoRouterWidgetBuilder> stubs = const {},
  void Function(PairingOffer? offer)? onPairingLink,
  bool phoneClient = false,
}) {
  GoRouterWidgetBuilder destination(String path, GoRouterWidgetBuilder real) =>
      stubs[path] ?? real;
  String? onlyForPhoneClient(BuildContext context, GoRouterState state) =>
      phoneClient ? null : Routes.home;

  return GoRouter(
    initialLocation: Routes.home,
    routes: [
      GoRoute(
        path: Routes.home,
        builder: destination(
          Routes.home,
          (context, state) => const HomeScreen(),
        ),
      ),
      GoRoute(
        path: Routes.technicalDetails,
        builder: destination(
          Routes.technicalDetails,
          (context, state) => const TechnicalDetailsScreen(),
        ),
      ),
      GoRoute(
        path: Routes.preview,
        builder: destination(
          Routes.preview,
          // The segment is required: without it go_router does not pick the route.
          (context, state) =>
              PreviewScreen(hash: state.pathParameters['hash']!),
        ),
      ),
      // A redirect only, no screen: the query carries the secret, and the
      // location must change before a frame draws it or the history keeps it.
      // The only route that reads the query, and only with the protocol's
      // parser, which gets its raw form (`uri.query`, not `queryParameters`:
      // it does the decoding itself, with its own rules).
      GoRoute(
        path: Routes.pairLink,
        redirect: (context, state) {
          onPairingLink?.call(parsePairingQuery(state.uri.query));
          return Routes.pairConfirm;
        },
      ),
      GoRoute(
        path: Routes.pairConfirm,
        builder: destination(
          Routes.pairConfirm,
          (context, state) => const PairConfirmScreen(),
        ),
      ),
      // Before [Routes.phoneFiles]: there `pair` would pass for a pin.
      GoRoute(
        path: Routes.phonePairing,
        redirect: onlyForPhoneClient,
        builder: destination(
          Routes.phonePairing,
          (context, state) => const PhonePairingScreen(),
        ),
      ),
      GoRoute(
        path: Routes.phoneFiles,
        redirect: onlyForPhoneClient,
        builder: destination(
          Routes.phoneFiles,
          // The segment is required: without it go_router does not pick the route.
          (context, state) =>
              PhoneFilesScreen(pin: state.pathParameters['pin']!),
        ),
      ),
      GoRoute(
        path: Routes.phonePlay,
        redirect: onlyForPhoneClient,
        builder: destination(
          Routes.phonePlay,
          (context, state) => PhonePlayScreen(args: PhonePlayArgs.of(state)),
        ),
      ),
    ],
  );
}
