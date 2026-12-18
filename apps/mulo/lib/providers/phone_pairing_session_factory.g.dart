// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phone_pairing_session_factory.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// How a phone's pairing is opened: the real listener, with the pinned client
/// and the keychain, is wired by `bootstrap.dart`; tests put in their own.

@ProviderFor(phonePairingSessionFactory)
final phonePairingSessionFactoryProvider =
    PhonePairingSessionFactoryProvider._();

/// How a phone's pairing is opened: the real listener, with the pinned client
/// and the keychain, is wired by `bootstrap.dart`; tests put in their own.

final class PhonePairingSessionFactoryProvider
    extends
        $FunctionalProvider<
          PhonePairingSessionFactory,
          PhonePairingSessionFactory,
          PhonePairingSessionFactory
        >
    with $Provider<PhonePairingSessionFactory> {
  /// How a phone's pairing is opened: the real listener, with the pinned client
  /// and the keychain, is wired by `bootstrap.dart`; tests put in their own.
  PhonePairingSessionFactoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phonePairingSessionFactoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phonePairingSessionFactoryHash();

  @$internal
  @override
  $ProviderElement<PhonePairingSessionFactory> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PhonePairingSessionFactory create(Ref ref) {
    return phonePairingSessionFactory(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhonePairingSessionFactory value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhonePairingSessionFactory>(value),
    );
  }
}

String _$phonePairingSessionFactoryHash() =>
    r'98c40a420f81b521c062cc14ac5197d4c9ddf13d';
