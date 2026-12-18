// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phone_playbacks.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// How a phone's file is opened in the player, and who stops it when the app
/// goes to the background: `bootstrap.dart` builds it with the real player,
/// the tests with their own.

@ProviderFor(phonePlaybacks)
final phonePlaybacksProvider = PhonePlaybacksProvider._();

/// How a phone's file is opened in the player, and who stops it when the app
/// goes to the background: `bootstrap.dart` builds it with the real player,
/// the tests with their own.

final class PhonePlaybacksProvider
    extends $FunctionalProvider<PhonePlaybacks, PhonePlaybacks, PhonePlaybacks>
    with $Provider<PhonePlaybacks> {
  /// How a phone's file is opened in the player, and who stops it when the app
  /// goes to the background: `bootstrap.dart` builds it with the real player,
  /// the tests with their own.
  PhonePlaybacksProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phonePlaybacksProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phonePlaybacksHash();

  @$internal
  @override
  $ProviderElement<PhonePlaybacks> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PhonePlaybacks create(Ref ref) {
    return phonePlaybacks(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhonePlaybacks value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhonePlaybacks>(value),
    );
  }
}

String _$phonePlaybacksHash() => r'4125457b2d3e5b1bca33d59f80770279ee3fcd2b';
