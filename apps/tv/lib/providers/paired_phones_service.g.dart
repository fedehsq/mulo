// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'paired_phones_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The phones paired with this TV. `bootstrap.dart` always builds it: the TV
/// is only a home sharing client.

@ProviderFor(pairedPhonesService)
final pairedPhonesServiceProvider = PairedPhonesServiceProvider._();

/// The phones paired with this TV. `bootstrap.dart` always builds it: the TV
/// is only a home sharing client.

final class PairedPhonesServiceProvider
    extends
        $FunctionalProvider<
          PairedPhonesService,
          PairedPhonesService,
          PairedPhonesService
        >
    with $Provider<PairedPhonesService> {
  /// The phones paired with this TV. `bootstrap.dart` always builds it: the TV
  /// is only a home sharing client.
  PairedPhonesServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pairedPhonesServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pairedPhonesServiceHash();

  @$internal
  @override
  $ProviderElement<PairedPhonesService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PairedPhonesService create(Ref ref) {
    return pairedPhonesService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PairedPhonesService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PairedPhonesService>(value),
    );
  }
}

String _$pairedPhonesServiceHash() =>
    r'0f53f7ff8abb325a1a177779c57d82aae1d55d5d';
