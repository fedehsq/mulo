// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'paired_phones_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The phones paired with this computer. Built by `bootstrap.dart`, only where
/// this device acts as a home sharing client: `null` elsewhere, and «Sul
/// telefono» is not there (protocol, §13: by capability, never by platform).

@ProviderFor(pairedPhonesService)
final pairedPhonesServiceProvider = PairedPhonesServiceProvider._();

/// The phones paired with this computer. Built by `bootstrap.dart`, only where
/// this device acts as a home sharing client: `null` elsewhere, and «Sul
/// telefono» is not there (protocol, §13: by capability, never by platform).

final class PairedPhonesServiceProvider
    extends
        $FunctionalProvider<
          PairedPhonesService?,
          PairedPhonesService?,
          PairedPhonesService?
        >
    with $Provider<PairedPhonesService?> {
  /// The phones paired with this computer. Built by `bootstrap.dart`, only where
  /// this device acts as a home sharing client: `null` elsewhere, and «Sul
  /// telefono» is not there (protocol, §13: by capability, never by platform).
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
  $ProviderElement<PairedPhonesService?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PairedPhonesService? create(Ref ref) {
    return pairedPhonesService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PairedPhonesService? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PairedPhonesService?>(value),
    );
  }
}

String _$pairedPhonesServiceHash() =>
    r'744d2b33e4733cb74bba9d0d4e0e6205232dc41f';
