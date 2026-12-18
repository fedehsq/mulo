import 'package:go_router/go_router.dart';

/// Where the router really is, even after a `push`.
///
/// `currentConfiguration.uri` answers with the **base** route: a route opened
/// imperatively stays an `ImperativeRouteMatch` on top of the stack and does
/// not rewrite that uri. As soon as a screen opens with `push` instead of
/// `go`, asserting on that uri answers with the starting route while the
/// other one is on screen — and the test passes saying something false.

String currentLocation(GoRouter router) {
  final configuration = router.routerDelegate.currentConfiguration;
  final top = configuration.last;

  return top is ImperativeRouteMatch
      ? top.matches.uri.toString()
      : configuration.uri.toString();
}
