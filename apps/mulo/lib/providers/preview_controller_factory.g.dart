// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'preview_controller_factory.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// How a download's preview is opened: the engine's session and the real
/// player are wired by `bootstrap.dart`, tests put in fake ones.

@ProviderFor(previewControllerFactory)
final previewControllerFactoryProvider = PreviewControllerFactoryProvider._();

/// How a download's preview is opened: the engine's session and the real
/// player are wired by `bootstrap.dart`, tests put in fake ones.

final class PreviewControllerFactoryProvider
    extends
        $FunctionalProvider<
          PreviewControllerFactory,
          PreviewControllerFactory,
          PreviewControllerFactory
        >
    with $Provider<PreviewControllerFactory> {
  /// How a download's preview is opened: the engine's session and the real
  /// player are wired by `bootstrap.dart`, tests put in fake ones.
  PreviewControllerFactoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'previewControllerFactoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$previewControllerFactoryHash();

  @$internal
  @override
  $ProviderElement<PreviewControllerFactory> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PreviewControllerFactory create(Ref ref) {
    return previewControllerFactory(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PreviewControllerFactory value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PreviewControllerFactory>(value),
    );
  }
}

String _$previewControllerFactoryHash() =>
    r'c0e78dc4fa3f4484a4c6c215d39b63656a03549c';
