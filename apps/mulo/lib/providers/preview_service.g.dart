// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'preview_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The preview service: which downloads can already be watched. Built by the
/// engine, in `bootstrap.dart`.

@ProviderFor(previewService)
final previewServiceProvider = PreviewServiceProvider._();

/// The preview service: which downloads can already be watched. Built by the
/// engine, in `bootstrap.dart`.

final class PreviewServiceProvider
    extends $FunctionalProvider<PreviewService, PreviewService, PreviewService>
    with $Provider<PreviewService> {
  /// The preview service: which downloads can already be watched. Built by the
  /// engine, in `bootstrap.dart`.
  PreviewServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'previewServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$previewServiceHash();

  @$internal
  @override
  $ProviderElement<PreviewService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PreviewService create(Ref ref) {
    return previewService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PreviewService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PreviewService>(value),
    );
  }
}

String _$previewServiceHash() => r'17c9b7835e7c04aa9f004cbc57dabf4e5fa285f9';
