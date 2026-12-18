// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'tv_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The phones paired with this TV: `PairedPhonesService` owns them, here they
/// are mirrored.

@ProviderFor(PairedPhonesNotifier)
final pairedPhonesProvider = PairedPhonesNotifierProvider._();

/// The phones paired with this TV: `PairedPhonesService` owns them, here they
/// are mirrored.
final class PairedPhonesNotifierProvider
    extends $NotifierProvider<PairedPhonesNotifier, PairedPhones> {
  /// The phones paired with this TV: `PairedPhonesService` owns them, here they
  /// are mirrored.
  PairedPhonesNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pairedPhonesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pairedPhonesNotifierHash();

  @$internal
  @override
  PairedPhonesNotifier create() => PairedPhonesNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PairedPhones value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PairedPhones>(value),
    );
  }
}

String _$pairedPhonesNotifierHash() =>
    r'c3bcfab1727acc66f78fde5d71397fed2f9f6a37';

/// The phones paired with this TV: `PairedPhonesService` owns them, here they
/// are mirrored.

abstract class _$PairedPhonesNotifier extends $Notifier<PairedPhones> {
  PairedPhones build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PairedPhones, PairedPhones>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PairedPhones, PairedPhones>,
              PairedPhones,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// A paired phone's finished files, while its screen looks at them. Entering
/// reads them again: the phone may have finished other files, or changed
/// address.

@ProviderFor(PhoneFilesController)
final phoneFilesControllerProvider = PhoneFilesControllerFamily._();

/// A paired phone's finished files, while its screen looks at them. Entering
/// reads them again: the phone may have finished other files, or changed
/// address.
final class PhoneFilesControllerProvider
    extends $AsyncNotifierProvider<PhoneFilesController, PhoneFilesResult> {
  /// A paired phone's finished files, while its screen looks at them. Entering
  /// reads them again: the phone may have finished other files, or changed
  /// address.
  PhoneFilesControllerProvider._({
    required PhoneFilesControllerFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'phoneFilesControllerProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$phoneFilesControllerHash();

  @override
  String toString() {
    return r'phoneFilesControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PhoneFilesController create() => PhoneFilesController();

  @override
  bool operator ==(Object other) {
    return other is PhoneFilesControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$phoneFilesControllerHash() =>
    r'0c3412f080422c6445d56a2a2d8f0f97cdc040cb';

/// A paired phone's finished files, while its screen looks at them. Entering
/// reads them again: the phone may have finished other files, or changed
/// address.

final class PhoneFilesControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          PhoneFilesController,
          AsyncValue<PhoneFilesResult>,
          PhoneFilesResult,
          FutureOr<PhoneFilesResult>,
          String
        > {
  PhoneFilesControllerFamily._()
    : super(
        retry: null,
        name: r'phoneFilesControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A paired phone's finished files, while its screen looks at them. Entering
  /// reads them again: the phone may have finished other files, or changed
  /// address.

  PhoneFilesControllerProvider call(String pin) =>
      PhoneFilesControllerProvider._(argument: pin, from: this);

  @override
  String toString() => r'phoneFilesControllerProvider';
}

/// A paired phone's finished files, while its screen looks at them. Entering
/// reads them again: the phone may have finished other files, or changed
/// address.

abstract class _$PhoneFilesController extends $AsyncNotifier<PhoneFilesResult> {
  late final _$args = ref.$arg as String;
  String get pin => _$args;

  FutureOr<PhoneFilesResult> build(String pin);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<PhoneFilesResult>, PhoneFilesResult>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<PhoneFilesResult>, PhoneFilesResult>,
              AsyncValue<PhoneFilesResult>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// A phone's pairing, while the QR screen looks at it.
///
/// It opens the listener in `build()`, like the phone app (CLAUDE.md,
/// *Riverpod*, the exceptions): the LAN listener must exist *only* while the
/// QR is on screen, and `autoDispose` closes it when the screen goes away.

@ProviderFor(PhonePairing)
final phonePairingProvider = PhonePairingProvider._();

/// A phone's pairing, while the QR screen looks at it.
///
/// It opens the listener in `build()`, like the phone app (CLAUDE.md,
/// *Riverpod*, the exceptions): the LAN listener must exist *only* while the
/// QR is on screen, and `autoDispose` closes it when the screen goes away.
final class PhonePairingProvider
    extends $NotifierProvider<PhonePairing, PhonePairingState> {
  /// A phone's pairing, while the QR screen looks at it.
  ///
  /// It opens the listener in `build()`, like the phone app (CLAUDE.md,
  /// *Riverpod*, the exceptions): the LAN listener must exist *only* while the
  /// QR is on screen, and `autoDispose` closes it when the screen goes away.
  PhonePairingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phonePairingProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phonePairingHash();

  @$internal
  @override
  PhonePairing create() => PhonePairing();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhonePairingState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhonePairingState>(value),
    );
  }
}

String _$phonePairingHash() => r'a81141898442a2da84cf12a9465897dc685f5ef4';

/// A phone's pairing, while the QR screen looks at it.
///
/// It opens the listener in `build()`, like the phone app (CLAUDE.md,
/// *Riverpod*, the exceptions): the LAN listener must exist *only* while the
/// QR is on screen, and `autoDispose` closes it when the screen goes away.

abstract class _$PhonePairing extends $Notifier<PhonePairingState> {
  PhonePairingState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PhonePairingState, PhonePairingState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PhonePairingState, PhonePairingState>,
              PhonePairingState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// A phone's file in the player, while its screen looks at it: the same
/// exception, for the same reason — the loopback proxy and the player exist
/// only while someone is watching. If the app goes to the background
/// `PhonePlaybacks` closes them first, and here the state says so.

@ProviderFor(PhonePlayback)
final phonePlaybackProvider = PhonePlaybackFamily._();

/// A phone's file in the player, while its screen looks at it: the same
/// exception, for the same reason — the loopback proxy and the player exist
/// only while someone is watching. If the app goes to the background
/// `PhonePlaybacks` closes them first, and here the state says so.
final class PhonePlaybackProvider
    extends $NotifierProvider<PhonePlayback, TvPlayback> {
  /// A phone's file in the player, while its screen looks at it: the same
  /// exception, for the same reason — the loopback proxy and the player exist
  /// only while someone is watching. If the app goes to the background
  /// `PhonePlaybacks` closes them first, and here the state says so.
  PhonePlaybackProvider._({
    required PhonePlaybackFamily super.from,
    required (String, String) super.argument,
  }) : super(
         retry: null,
         name: r'phonePlaybackProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$phonePlaybackHash();

  @override
  String toString() {
    return r'phonePlaybackProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  PhonePlayback create() => PhonePlayback();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TvPlayback value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TvPlayback>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PhonePlaybackProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$phonePlaybackHash() => r'2777617ea6c603b47e419373ad44152ebdd1d553';

/// A phone's file in the player, while its screen looks at it: the same
/// exception, for the same reason — the loopback proxy and the player exist
/// only while someone is watching. If the app goes to the background
/// `PhonePlaybacks` closes them first, and here the state says so.

final class PhonePlaybackFamily extends $Family
    with
        $ClassFamilyOverride<
          PhonePlayback,
          TvPlayback,
          TvPlayback,
          TvPlayback,
          (String, String)
        > {
  PhonePlaybackFamily._()
    : super(
        retry: null,
        name: r'phonePlaybackProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A phone's file in the player, while its screen looks at it: the same
  /// exception, for the same reason — the loopback proxy and the player exist
  /// only while someone is watching. If the app goes to the background
  /// `PhonePlaybacks` closes them first, and here the state says so.

  PhonePlaybackProvider call(String pin, String fileId) =>
      PhonePlaybackProvider._(argument: (pin, fileId), from: this);

  @override
  String toString() => r'phonePlaybackProvider';
}

/// A phone's file in the player, while its screen looks at it: the same
/// exception, for the same reason — the loopback proxy and the player exist
/// only while someone is watching. If the app goes to the background
/// `PhonePlaybacks` closes them first, and here the state says so.

abstract class _$PhonePlayback extends $Notifier<TvPlayback> {
  late final _$args = ref.$arg as (String, String);
  String get pin => _$args.$1;
  String get fileId => _$args.$2;

  TvPlayback build(String pin, String fileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TvPlayback, TvPlayback>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TvPlayback, TvPlayback>,
              TvPlayback,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args.$1, _$args.$2));
  }
}
