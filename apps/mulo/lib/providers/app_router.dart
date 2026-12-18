import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_router.g.dart';

/// The application's router.
///
/// Stub: the real instance is built by `bootstrap.dart` with `createRouter`.
/// The router has a lifecycle — it holds the navigation stack — and built in
/// here it would be out of reach of bootstrap, which is where the callback of
/// a service that must signal a route change is wired.
///
/// No `ref.onDispose(router.dispose)`, and it is not an oversight: the router
/// belongs to bootstrap, not to this provider, and lives as long as the
/// process. An override by value does not hand its ownership to Riverpod: in a
/// test whoever built it disposes it.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
