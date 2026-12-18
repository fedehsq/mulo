// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'engine_gateway.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The side that starts the engine. Built by `bootstrap.dart`.

@ProviderFor(engineGateway)
final engineGatewayProvider = EngineGatewayProvider._();

/// The side that starts the engine. Built by `bootstrap.dart`.

final class EngineGatewayProvider
    extends $FunctionalProvider<EngineGateway, EngineGateway, EngineGateway>
    with $Provider<EngineGateway> {
  /// The side that starts the engine. Built by `bootstrap.dart`.
  EngineGatewayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineGatewayProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineGatewayHash();

  @$internal
  @override
  $ProviderElement<EngineGateway> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  EngineGateway create(Ref ref) {
    return engineGateway(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EngineGateway value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EngineGateway>(value),
    );
  }
}

String _$engineGatewayHash() => r'd42e15d32c4cfb37c8b6a4400ed5dd2dd25f2271';
