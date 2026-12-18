// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'pairing_offer_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The pairing offer that arrived with the QR's link, and its clock. Built by
/// `bootstrap.dart`: the link arrives whenever it likes, even before any
/// screen.

@ProviderFor(pairingOfferService)
final pairingOfferServiceProvider = PairingOfferServiceProvider._();

/// The pairing offer that arrived with the QR's link, and its clock. Built by
/// `bootstrap.dart`: the link arrives whenever it likes, even before any
/// screen.

final class PairingOfferServiceProvider
    extends
        $FunctionalProvider<
          PairingOfferService,
          PairingOfferService,
          PairingOfferService
        >
    with $Provider<PairingOfferService> {
  /// The pairing offer that arrived with the QR's link, and its clock. Built by
  /// `bootstrap.dart`: the link arrives whenever it likes, even before any
  /// screen.
  PairingOfferServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pairingOfferServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pairingOfferServiceHash();

  @$internal
  @override
  $ProviderElement<PairingOfferService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PairingOfferService create(Ref ref) {
    return pairingOfferService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PairingOfferService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PairingOfferService>(value),
    );
  }
}

String _$pairingOfferServiceHash() =>
    r'6cd1d9237ee304bc8dfe90aa08cecf9555d43542';
