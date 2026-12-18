// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'engine_sync_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The service that owns the engine's stream and polling.

@ProviderFor(engineSyncService)
final engineSyncServiceProvider = EngineSyncServiceProvider._();

/// The service that owns the engine's stream and polling.

final class EngineSyncServiceProvider
    extends
        $FunctionalProvider<
          EngineSyncService,
          EngineSyncService,
          EngineSyncService
        >
    with $Provider<EngineSyncService> {
  /// The service that owns the engine's stream and polling.
  EngineSyncServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineSyncServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineSyncServiceHash();

  @$internal
  @override
  $ProviderElement<EngineSyncService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  EngineSyncService create(Ref ref) {
    return engineSyncService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EngineSyncService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EngineSyncService>(value),
    );
  }
}

String _$engineSyncServiceHash() => r'2bcab0d5a697d5e529eb7d8a15cc901aba2efef3';
