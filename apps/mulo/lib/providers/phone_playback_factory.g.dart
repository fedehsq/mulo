// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phone_playback_factory.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// How a phone's file is opened in the player: the real player and the proxy
/// are wired by `bootstrap.dart`, tests put in fake ones.

@ProviderFor(phonePlaybackFactory)
final phonePlaybackFactoryProvider = PhonePlaybackFactoryProvider._();

/// How a phone's file is opened in the player: the real player and the proxy
/// are wired by `bootstrap.dart`, tests put in fake ones.

final class PhonePlaybackFactoryProvider
    extends
        $FunctionalProvider<
          PhonePlaybackFactory,
          PhonePlaybackFactory,
          PhonePlaybackFactory
        >
    with $Provider<PhonePlaybackFactory> {
  /// How a phone's file is opened in the player: the real player and the proxy
  /// are wired by `bootstrap.dart`, tests put in fake ones.
  PhonePlaybackFactoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phonePlaybackFactoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phonePlaybackFactoryHash();

  @$internal
  @override
  $ProviderElement<PhonePlaybackFactory> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PhonePlaybackFactory create(Ref ref) {
    return phonePlaybackFactory(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhonePlaybackFactory value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhonePlaybackFactory>(value),
    );
  }
}

String _$phonePlaybackFactoryHash() =>
    r'7692e740253fad35e67f8036b2a7009b4f90cac1';
