import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_router.g.dart';

/// The application's router.
///
/// Stub: `bootstrap.dart` builds the real instance with `createRouter`. The
/// router has a lifecycle — it holds the navigation stack — and built in here
/// it would be out of the bootstrap's reach.
///
/// No `ref.onDispose(router.dispose)`, and that is not an oversight: the
/// router belongs to the bootstrap, not to this provider, and lives as long as
/// the process. An override by value does not hand its ownership to Riverpod:
/// in a test, whoever built it disposes it.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
