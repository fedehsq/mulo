// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_router.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

@ProviderFor(appRouter)
final appRouterProvider = AppRouterProvider._();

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

final class AppRouterProvider
    extends $FunctionalProvider<GoRouter, GoRouter, GoRouter>
    with $Provider<GoRouter> {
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
  AppRouterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appRouterProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appRouterHash();

  @$internal
  @override
  $ProviderElement<GoRouter> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GoRouter create(Ref ref) {
    return appRouter(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GoRouter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GoRouter>(value),
    );
  }
}

String _$appRouterHash() => r'd7b20e8993abead1f04bdc2fe553261b862bab03';
