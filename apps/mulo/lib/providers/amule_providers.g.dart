// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'amule_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Repository to query and command the local `amuleapi` daemon.
///
/// Stub: the instance is built by `bootstrap.dart`, because the services on top
/// of it are born before the first frame and there must stay one instance.
/// Typed on the interface, like the services: a screen is tested with the fake
/// repository.

@ProviderFor(amuleRepository)
final amuleRepositoryProvider = AmuleRepositoryProvider._();

/// Repository to query and command the local `amuleapi` daemon.
///
/// Stub: the instance is built by `bootstrap.dart`, because the services on top
/// of it are born before the first frame and there must stay one instance.
/// Typed on the interface, like the services: a screen is tested with the fake
/// repository.

final class AmuleRepositoryProvider
    extends
        $FunctionalProvider<
          P2pEngineRepository,
          P2pEngineRepository,
          P2pEngineRepository
        >
    with $Provider<P2pEngineRepository> {
  /// Repository to query and command the local `amuleapi` daemon.
  ///
  /// Stub: the instance is built by `bootstrap.dart`, because the services on top
  /// of it are born before the first frame and there must stay one instance.
  /// Typed on the interface, like the services: a screen is tested with the fake
  /// repository.
  AmuleRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'amuleRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$amuleRepositoryHash();

  @$internal
  @override
  $ProviderElement<P2pEngineRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  P2pEngineRepository create(Ref ref) {
    return amuleRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(P2pEngineRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<P2pEngineRepository>(value),
    );
  }
}

String _$amuleRepositoryHash() => r'2c4cf57f5868ededfec13c92b1a52aa8d9192a4e';

/// State of the eD2k and Kad networks: `EngineSyncService` owns it, here it is
/// mirrored.

@ProviderFor(EngineStatusNotifier)
final engineStatusProvider = EngineStatusNotifierProvider._();

/// State of the eD2k and Kad networks: `EngineSyncService` owns it, here it is
/// mirrored.
final class EngineStatusNotifierProvider
    extends $NotifierProvider<EngineStatusNotifier, SyncedValue<EngineStatus>> {
  /// State of the eD2k and Kad networks: `EngineSyncService` owns it, here it is
  /// mirrored.
  EngineStatusNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineStatusProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineStatusNotifierHash();

  @$internal
  @override
  EngineStatusNotifier create() => EngineStatusNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SyncedValue<EngineStatus> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SyncedValue<EngineStatus>>(value),
    );
  }
}

String _$engineStatusNotifierHash() =>
    r'4bb932152d81f4da49d272fb596f2145014ffbe5';

/// State of the eD2k and Kad networks: `EngineSyncService` owns it, here it is
/// mirrored.

abstract class _$EngineStatusNotifier
    extends $Notifier<SyncedValue<EngineStatus>> {
  SyncedValue<EngineStatus> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<SyncedValue<EngineStatus>, SyncedValue<EngineStatus>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SyncedValue<EngineStatus>, SyncedValue<EngineStatus>>,
              SyncedValue<EngineStatus>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Where the engine stands as seen from the side that starts it: the gateway
/// owns it, here it is mirrored.

@ProviderFor(EngineLifecycleNotifier)
final engineLifecycleProvider = EngineLifecycleNotifierProvider._();

/// Where the engine stands as seen from the side that starts it: the gateway
/// owns it, here it is mirrored.
final class EngineLifecycleNotifierProvider
    extends $NotifierProvider<EngineLifecycleNotifier, EngineLifecycle> {
  /// Where the engine stands as seen from the side that starts it: the gateway
  /// owns it, here it is mirrored.
  EngineLifecycleNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineLifecycleProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineLifecycleNotifierHash();

  @$internal
  @override
  EngineLifecycleNotifier create() => EngineLifecycleNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EngineLifecycle value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EngineLifecycle>(value),
    );
  }
}

String _$engineLifecycleNotifierHash() =>
    r'9ea5b457757c68fd364e81d687db5aff9c12b639';

/// Where the engine stands as seen from the side that starts it: the gateway
/// owns it, here it is mirrored.

abstract class _$EngineLifecycleNotifier extends $Notifier<EngineLifecycle> {
  EngineLifecycle build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<EngineLifecycle, EngineLifecycle>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<EngineLifecycle, EngineLifecycle>,
              EngineLifecycle,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The copies in the public folder: the gateway owns them, here they are mirrored.

@ProviderFor(FileExportsNotifier)
final fileExportsProvider = FileExportsNotifierProvider._();

/// The copies in the public folder: the gateway owns them, here they are mirrored.
final class FileExportsNotifierProvider
    extends $NotifierProvider<FileExportsNotifier, FileExports> {
  /// The copies in the public folder: the gateway owns them, here they are mirrored.
  FileExportsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'fileExportsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$fileExportsNotifierHash();

  @$internal
  @override
  FileExportsNotifier create() => FileExportsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FileExports value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FileExports>(value),
    );
  }
}

String _$fileExportsNotifierHash() =>
    r'92dcfd7e775f8a792c30dc1539d471f478fff224';

/// The copies in the public folder: the gateway owns them, here they are mirrored.

abstract class _$FileExportsNotifier extends $Notifier<FileExports> {
  FileExports build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<FileExports, FileExports>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<FileExports, FileExports>,
              FileExports,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Where the copies go: the gateway owns it, here it is mirrored.

@ProviderFor(SaveFolderNotifier)
final saveFolderProvider = SaveFolderNotifierProvider._();

/// Where the copies go: the gateway owns it, here it is mirrored.
final class SaveFolderNotifierProvider
    extends $NotifierProvider<SaveFolderNotifier, SaveFolder> {
  /// Where the copies go: the gateway owns it, here it is mirrored.
  SaveFolderNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'saveFolderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$saveFolderNotifierHash();

  @$internal
  @override
  SaveFolderNotifier create() => SaveFolderNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SaveFolder value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SaveFolder>(value),
    );
  }
}

String _$saveFolderNotifierHash() =>
    r'104e61081a94ce398a9e670d0c8ff48b0c0d1bd5';

/// Where the copies go: the gateway owns it, here it is mirrored.

abstract class _$SaveFolderNotifier extends $Notifier<SaveFolder> {
  SaveFolder build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SaveFolder, SaveFolder>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SaveFolder, SaveFolder>,
              SaveFolder,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The phone's home sharing: the gateway owns it, here it is mirrored. Where it
/// does not exist it is `available: false`, and the UI does not show it.

@ProviderFor(LanSharingNotifier)
final lanSharingProvider = LanSharingNotifierProvider._();

/// The phone's home sharing: the gateway owns it, here it is mirrored. Where it
/// does not exist it is `available: false`, and the UI does not show it.
final class LanSharingNotifierProvider
    extends $NotifierProvider<LanSharingNotifier, LanSharing> {
  /// The phone's home sharing: the gateway owns it, here it is mirrored. Where it
  /// does not exist it is `available: false`, and the UI does not show it.
  LanSharingNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lanSharingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lanSharingNotifierHash();

  @$internal
  @override
  LanSharingNotifier create() => LanSharingNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LanSharing value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LanSharing>(value),
    );
  }
}

String _$lanSharingNotifierHash() =>
    r'48759b874b041ff154f891161169012f1241d2eb';

/// The phone's home sharing: the gateway owns it, here it is mirrored. Where it
/// does not exist it is `available: false`, and the UI does not show it.

abstract class _$LanSharingNotifier extends $Notifier<LanSharing> {
  LanSharing build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<LanSharing, LanSharing>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<LanSharing, LanSharing>,
              LanSharing,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The devices paired with the phone: the gateway owns them, here they are
/// mirrored.

@ProviderFor(LanClientsNotifier)
final lanClientsProvider = LanClientsNotifierProvider._();

/// The devices paired with the phone: the gateway owns them, here they are
/// mirrored.
final class LanClientsNotifierProvider
    extends $NotifierProvider<LanClientsNotifier, List<LanClient>> {
  /// The devices paired with the phone: the gateway owns them, here they are
  /// mirrored.
  LanClientsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lanClientsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lanClientsNotifierHash();

  @$internal
  @override
  LanClientsNotifier create() => LanClientsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LanClient> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LanClient>>(value),
    );
  }
}

String _$lanClientsNotifierHash() =>
    r'c4989951c3d58e9876ce6cadd5f3f6910ee3d099';

/// The devices paired with the phone: the gateway owns them, here they are
/// mirrored.

abstract class _$LanClientsNotifier extends $Notifier<List<LanClient>> {
  List<LanClient> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<LanClient>, List<LanClient>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<LanClient>, List<LanClient>>,
              List<LanClient>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Who is playing a file of the phone: the gateway owns it, here it is
/// mirrored. Where the phone does not serve it stays empty.

@ProviderFor(LanPlaybacksNotifier)
final lanPlaybacksProvider = LanPlaybacksNotifierProvider._();

/// Who is playing a file of the phone: the gateway owns it, here it is
/// mirrored. Where the phone does not serve it stays empty.
final class LanPlaybacksNotifierProvider
    extends $NotifierProvider<LanPlaybacksNotifier, List<LanPlayback>> {
  /// Who is playing a file of the phone: the gateway owns it, here it is
  /// mirrored. Where the phone does not serve it stays empty.
  LanPlaybacksNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'lanPlaybacksProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$lanPlaybacksNotifierHash();

  @$internal
  @override
  LanPlaybacksNotifier create() => LanPlaybacksNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<LanPlayback> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<LanPlayback>>(value),
    );
  }
}

String _$lanPlaybacksNotifierHash() =>
    r'28d33ccf6d0b7f520d3f001a522a07cefabed83a';

/// Who is playing a file of the phone: the gateway owns it, here it is
/// mirrored. Where the phone does not serve it stays empty.

abstract class _$LanPlaybacksNotifier extends $Notifier<List<LanPlayback>> {
  List<LanPlayback> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<LanPlayback>, List<LanPlayback>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<LanPlayback>, List<LanPlayback>>,
              List<LanPlayback>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The pairing offer that arrived with the QR: `PairingOfferService` owns it,
/// here it is mirrored.

@ProviderFor(PairingOfferNotifier)
final pairingOfferProvider = PairingOfferNotifierProvider._();

/// The pairing offer that arrived with the QR: `PairingOfferService` owns it,
/// here it is mirrored.
final class PairingOfferNotifierProvider
    extends $NotifierProvider<PairingOfferNotifier, PairingOfferState> {
  /// The pairing offer that arrived with the QR: `PairingOfferService` owns it,
  /// here it is mirrored.
  PairingOfferNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pairingOfferProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pairingOfferNotifierHash();

  @$internal
  @override
  PairingOfferNotifier create() => PairingOfferNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PairingOfferState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PairingOfferState>(value),
    );
  }
}

String _$pairingOfferNotifierHash() =>
    r'e53e52371765ce16c39c1d437e78a9cc4e589043';

/// The pairing offer that arrived with the QR: `PairingOfferService` owns it,
/// here it is mirrored.

abstract class _$PairingOfferNotifier extends $Notifier<PairingOfferState> {
  PairingOfferState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PairingOfferState, PairingOfferState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PairingOfferState, PairingOfferState>,
              PairingOfferState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// What the confirmation shows for the current offer, with the current
/// sharing: decided again at every change of either (sharing turned on from
/// here, the Wi-Fi arriving).

@ProviderFor(pairingOfferDecision)
final pairingOfferDecisionProvider = PairingOfferDecisionProvider._();

/// What the confirmation shows for the current offer, with the current
/// sharing: decided again at every change of either (sharing turned on from
/// here, the Wi-Fi arriving).

final class PairingOfferDecisionProvider
    extends
        $FunctionalProvider<
          PairingOfferDecision,
          PairingOfferDecision,
          PairingOfferDecision
        >
    with $Provider<PairingOfferDecision> {
  /// What the confirmation shows for the current offer, with the current
  /// sharing: decided again at every change of either (sharing turned on from
  /// here, the Wi-Fi arriving).
  PairingOfferDecisionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pairingOfferDecisionProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pairingOfferDecisionHash();

  @$internal
  @override
  $ProviderElement<PairingOfferDecision> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PairingOfferDecision create(Ref ref) {
    return pairingOfferDecision(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PairingOfferDecision value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PairingOfferDecision>(value),
    );
  }
}

String _$pairingOfferDecisionHash() =>
    r'2aa13a1a7bd89d5725e4ccd5336d84173b5ad2ce';

/// This device acts as a home sharing client: «Sul telefono» is shown.
/// `bootstrap()` decides, by building the service or not.

@ProviderFor(phoneClientAvailable)
final phoneClientAvailableProvider = PhoneClientAvailableProvider._();

/// This device acts as a home sharing client: «Sul telefono» is shown.
/// `bootstrap()` decides, by building the service or not.

final class PhoneClientAvailableProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// This device acts as a home sharing client: «Sul telefono» is shown.
  /// `bootstrap()` decides, by building the service or not.
  PhoneClientAvailableProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phoneClientAvailableProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phoneClientAvailableHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return phoneClientAvailable(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$phoneClientAvailableHash() =>
    r'c2cfe143db108e260e3d175320ed749b14dfa3ff';

/// The phones paired with this computer: `PairedPhonesService` owns them, here
/// they are mirrored.

@ProviderFor(PairedPhonesNotifier)
final pairedPhonesProvider = PairedPhonesNotifierProvider._();

/// The phones paired with this computer: `PairedPhonesService` owns them, here
/// they are mirrored.
final class PairedPhonesNotifierProvider
    extends $NotifierProvider<PairedPhonesNotifier, PairedPhones> {
  /// The phones paired with this computer: `PairedPhonesService` owns them, here
  /// they are mirrored.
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
    r'ad168da195fc5498af5d1d153b1e45aacee177ba';

/// The phones paired with this computer: `PairedPhonesService` owns them, here
/// they are mirrored.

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

/// The finished files of a paired phone, while its screen looks at them.
/// Whoever enters re-reads them: the phone may have finished other files, or
/// changed address.

@ProviderFor(PhoneFilesController)
final phoneFilesControllerProvider = PhoneFilesControllerFamily._();

/// The finished files of a paired phone, while its screen looks at them.
/// Whoever enters re-reads them: the phone may have finished other files, or
/// changed address.
final class PhoneFilesControllerProvider
    extends $AsyncNotifierProvider<PhoneFilesController, PhoneFilesResult> {
  /// The finished files of a paired phone, while its screen looks at them.
  /// Whoever enters re-reads them: the phone may have finished other files, or
  /// changed address.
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
    r'f66050db5202ea8b6ada3f98f87d13d89fb321ca';

/// The finished files of a paired phone, while its screen looks at them.
/// Whoever enters re-reads them: the phone may have finished other files, or
/// changed address.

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

  /// The finished files of a paired phone, while its screen looks at them.
  /// Whoever enters re-reads them: the phone may have finished other files, or
  /// changed address.

  PhoneFilesControllerProvider call(String pin) =>
      PhoneFilesControllerProvider._(argument: pin, from: this);

  @override
  String toString() => r'phoneFilesControllerProvider';
}

/// The finished files of a paired phone, while its screen looks at them.
/// Whoever enters re-reads them: the phone may have finished other files, or
/// changed address.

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
/// The second exception, after [Preview], to opening something in `build()`
/// (docs/plans/home_streaming_protocol.md, §13): the listener on the LAN must
/// exist *only* while the QR is on screen, and `autoDispose` closes it when the
/// screen goes. Before the screen there is nothing to listen to.

@ProviderFor(PhonePairing)
final phonePairingProvider = PhonePairingProvider._();

/// A phone's pairing, while the QR screen looks at it.
///
/// The second exception, after [Preview], to opening something in `build()`
/// (docs/plans/home_streaming_protocol.md, §13): the listener on the LAN must
/// exist *only* while the QR is on screen, and `autoDispose` closes it when the
/// screen goes. Before the screen there is nothing to listen to.
final class PhonePairingProvider
    extends $NotifierProvider<PhonePairing, PhonePairingState> {
  /// A phone's pairing, while the QR screen looks at it.
  ///
  /// The second exception, after [Preview], to opening something in `build()`
  /// (docs/plans/home_streaming_protocol.md, §13): the listener on the LAN must
  /// exist *only* while the QR is on screen, and `autoDispose` closes it when the
  /// screen goes. Before the screen there is nothing to listen to.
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
/// The second exception, after [Preview], to opening something in `build()`
/// (docs/plans/home_streaming_protocol.md, §13): the listener on the LAN must
/// exist *only* while the QR is on screen, and `autoDispose` closes it when the
/// screen goes. Before the screen there is nothing to listen to.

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
/// exception as [Preview], for the same reason — the loopback proxy and the
/// player exist only while someone is watching.

@ProviderFor(PhonePlayback)
final phonePlaybackProvider = PhonePlaybackFamily._();

/// A phone's file in the player, while its screen looks at it: the same
/// exception as [Preview], for the same reason — the loopback proxy and the
/// player exist only while someone is watching.
final class PhonePlaybackProvider
    extends $NotifierProvider<PhonePlayback, PhonePlaybackState> {
  /// A phone's file in the player, while its screen looks at it: the same
  /// exception as [Preview], for the same reason — the loopback proxy and the
  /// player exist only while someone is watching.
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
  Override overrideWithValue(PhonePlaybackState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhonePlaybackState>(value),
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

String _$phonePlaybackHash() => r'd2fb3f0c4abd1d98ec9e736bb0384de50a5e0622';

/// A phone's file in the player, while its screen looks at it: the same
/// exception as [Preview], for the same reason — the loopback proxy and the
/// player exist only while someone is watching.

final class PhonePlaybackFamily extends $Family
    with
        $ClassFamilyOverride<
          PhonePlayback,
          PhonePlaybackState,
          PhonePlaybackState,
          PhonePlaybackState,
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
  /// exception as [Preview], for the same reason — the loopback proxy and the
  /// player exist only while someone is watching.

  PhonePlaybackProvider call(String pin, String fileId) =>
      PhonePlaybackProvider._(argument: (pin, fileId), from: this);

  @override
  String toString() => r'phonePlaybackProvider';
}

/// A phone's file in the player, while its screen looks at it: the same
/// exception as [Preview], for the same reason — the loopback proxy and the
/// player exist only while someone is watching.

abstract class _$PhonePlayback extends $Notifier<PhonePlaybackState> {
  late final _$args = ref.$arg as (String, String);
  String get pin => _$args.$1;
  String get fileId => _$args.$2;

  PhonePlaybackState build(String pin, String fileId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PhonePlaybackState, PhonePlaybackState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PhonePlaybackState, PhonePlaybackState>,
              PhonePlaybackState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args.$1, _$args.$2));
  }
}

/// The engine answers, and the daemon behind `amuleapi` is attached: with
/// `ec_connected:false` `/status` answers and little else (`503`). A boolean of
/// its own so that whoever depends on it rebuilds only on a change, not at
/// every speed update.

@ProviderFor(engineReachable)
final engineReachableProvider = EngineReachableProvider._();

/// The engine answers, and the daemon behind `amuleapi` is attached: with
/// `ec_connected:false` `/status` answers and little else (`503`). A boolean of
/// its own so that whoever depends on it rebuilds only on a change, not at
/// every speed update.

final class EngineReachableProvider
    extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  /// The engine answers, and the daemon behind `amuleapi` is attached: with
  /// `ec_connected:false` `/status` answers and little else (`503`). A boolean of
  /// its own so that whoever depends on it rebuilds only on a change, not at
  /// every speed update.
  EngineReachableProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineReachableProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineReachableHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return engineReachable(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$engineReachableHash() => r'5f22fcba75da613e1231af7bad4205f051a42e0b';

/// The search in progress: [SearchService] owns it, here it is mirrored.

@ProviderFor(SearchController)
final searchControllerProvider = SearchControllerProvider._();

/// The search in progress: [SearchService] owns it, here it is mirrored.
final class SearchControllerProvider
    extends $NotifierProvider<SearchController, SearchState> {
  /// The search in progress: [SearchService] owns it, here it is mirrored.
  SearchControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchControllerHash();

  @$internal
  @override
  SearchController create() => SearchController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SearchState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SearchState>(value),
    );
  }
}

String _$searchControllerHash() => r'002403b5009b4e0275a36bca6814a7513f791a04';

/// The search in progress: [SearchService] owns it, here it is mirrored.

abstract class _$SearchController extends $Notifier<SearchState> {
  SearchState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<SearchState, SearchState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<SearchState, SearchState>,
              SearchState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The results of the search shown, gathered into series
/// (docs/plans/series_grouping.md): empty until there are some.
///
/// Derived here and not in the tab, so grouping happens once per read of the
/// search and not at every rebuild of the tab. From the results already past
/// the anti-fake filter: a suspicious file does not become an episode.

@ProviderFor(searchEntries)
final searchEntriesProvider = SearchEntriesProvider._();

/// The results of the search shown, gathered into series
/// (docs/plans/series_grouping.md): empty until there are some.
///
/// Derived here and not in the tab, so grouping happens once per read of the
/// search and not at every rebuild of the tab. From the results already past
/// the anti-fake filter: a suspicious file does not become an episode.

final class SearchEntriesProvider
    extends
        $FunctionalProvider<
          List<SearchEntry>,
          List<SearchEntry>,
          List<SearchEntry>
        >
    with $Provider<List<SearchEntry>> {
  /// The results of the search shown, gathered into series
  /// (docs/plans/series_grouping.md): empty until there are some.
  ///
  /// Derived here and not in the tab, so grouping happens once per read of the
  /// search and not at every rebuild of the tab. From the results already past
  /// the anti-fake filter: a suspicious file does not become an episode.
  SearchEntriesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'searchEntriesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$searchEntriesHash();

  @$internal
  @override
  $ProviderElement<List<SearchEntry>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<SearchEntry> create(Ref ref) {
    return searchEntries(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<SearchEntry> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<SearchEntry>>(value),
    );
  }
}

String _$searchEntriesHash() => r'678de124f242eb67105e054d99f13b42b5d43a17';

/// The files «Scarica N episodi» would start for season [season] of series
/// [seriesKey] (`null`: the episodes without a season); empty if nothing is
/// left to download or if the series is no longer among the results.
///
/// By key and number, not by [SeasonGroup]: the series is rebuilt at every
/// read of the search, and the season is found again from here. It also
/// follows the downloads and the requested ones, like each episode's button.

@ProviderFor(seasonDownloads)
final seasonDownloadsProvider = SeasonDownloadsFamily._();

/// The files «Scarica N episodi» would start for season [season] of series
/// [seriesKey] (`null`: the episodes without a season); empty if nothing is
/// left to download or if the series is no longer among the results.
///
/// By key and number, not by [SeasonGroup]: the series is rebuilt at every
/// read of the search, and the season is found again from here. It also
/// follows the downloads and the requested ones, like each episode's button.

final class SeasonDownloadsProvider
    extends
        $FunctionalProvider<
          List<SearchResultItem>,
          List<SearchResultItem>,
          List<SearchResultItem>
        >
    with $Provider<List<SearchResultItem>> {
  /// The files «Scarica N episodi» would start for season [season] of series
  /// [seriesKey] (`null`: the episodes without a season); empty if nothing is
  /// left to download or if the series is no longer among the results.
  ///
  /// By key and number, not by [SeasonGroup]: the series is rebuilt at every
  /// read of the search, and the season is found again from here. It also
  /// follows the downloads and the requested ones, like each episode's button.
  SeasonDownloadsProvider._({
    required SeasonDownloadsFamily super.from,
    required (String, int?) super.argument,
  }) : super(
         retry: null,
         name: r'seasonDownloadsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$seasonDownloadsHash();

  @override
  String toString() {
    return r'seasonDownloadsProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $ProviderElement<List<SearchResultItem>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<SearchResultItem> create(Ref ref) {
    final argument = this.argument as (String, int?);
    return seasonDownloads(ref, argument.$1, argument.$2);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<SearchResultItem> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<SearchResultItem>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SeasonDownloadsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$seasonDownloadsHash() => r'b5af45851cead0dc6fff74460a1333c8dd8a7eeb';

/// The files «Scarica N episodi» would start for season [season] of series
/// [seriesKey] (`null`: the episodes without a season); empty if nothing is
/// left to download or if the series is no longer among the results.
///
/// By key and number, not by [SeasonGroup]: the series is rebuilt at every
/// read of the search, and the season is found again from here. It also
/// follows the downloads and the requested ones, like each episode's button.

final class SeasonDownloadsFamily extends $Family
    with $FunctionalFamilyOverride<List<SearchResultItem>, (String, int?)> {
  SeasonDownloadsFamily._()
    : super(
        retry: null,
        name: r'seasonDownloadsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The files «Scarica N episodi» would start for season [season] of series
  /// [seriesKey] (`null`: the episodes without a season); empty if nothing is
  /// left to download or if the series is no longer among the results.
  ///
  /// By key and number, not by [SeasonGroup]: the series is rebuilt at every
  /// read of the search, and the season is found again from here. It also
  /// follows the downloads and the requested ones, like each episode's button.

  SeasonDownloadsProvider call(String seriesKey, int? season) =>
      SeasonDownloadsProvider._(argument: (seriesKey, season), from: this);

  @override
  String toString() => r'seasonDownloadsProvider';
}

/// The hashes of the downloads that can already be previewed.

@ProviderFor(PreviewableDownloads)
final previewableDownloadsProvider = PreviewableDownloadsProvider._();

/// The hashes of the downloads that can already be previewed.
final class PreviewableDownloadsProvider
    extends $NotifierProvider<PreviewableDownloads, Set<String>> {
  /// The hashes of the downloads that can already be previewed.
  PreviewableDownloadsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'previewableDownloadsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$previewableDownloadsHash();

  @$internal
  @override
  PreviewableDownloads create() => PreviewableDownloads();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$previewableDownloadsHash() =>
    r'45b27dc525c21841561d5d78160df29ba831dcdf';

/// The hashes of the downloads that can already be previewed.

abstract class _$PreviewableDownloads extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// A download's preview, while the screen looks at it.
///
/// Here, and not in `bootstrap()`, the session is born: it is the one thing
/// that must exist *only* while someone is watching — the loopback server
/// listens and the engine is re-read every two seconds while the screen is
/// open, and `autoDispose` closes them when it goes. It is not listening to an
/// external source that the laziness of `build()` would lose (CLAUDE.md,
/// *External Event Sources*): before the screen there is nothing to listen to.
/// What to do and in which order is decided by `PreviewController`, not by
/// this notifier.

@ProviderFor(Preview)
final previewProvider = PreviewFamily._();

/// A download's preview, while the screen looks at it.
///
/// Here, and not in `bootstrap()`, the session is born: it is the one thing
/// that must exist *only* while someone is watching — the loopback server
/// listens and the engine is re-read every two seconds while the screen is
/// open, and `autoDispose` closes them when it goes. It is not listening to an
/// external source that the laziness of `build()` would lose (CLAUDE.md,
/// *External Event Sources*): before the screen there is nothing to listen to.
/// What to do and in which order is decided by `PreviewController`, not by
/// this notifier.
final class PreviewProvider extends $NotifierProvider<Preview, PreviewState> {
  /// A download's preview, while the screen looks at it.
  ///
  /// Here, and not in `bootstrap()`, the session is born: it is the one thing
  /// that must exist *only* while someone is watching — the loopback server
  /// listens and the engine is re-read every two seconds while the screen is
  /// open, and `autoDispose` closes them when it goes. It is not listening to an
  /// external source that the laziness of `build()` would lose (CLAUDE.md,
  /// *External Event Sources*): before the screen there is nothing to listen to.
  /// What to do and in which order is decided by `PreviewController`, not by
  /// this notifier.
  PreviewProvider._({
    required PreviewFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'previewProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$previewHash();

  @override
  String toString() {
    return r'previewProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  Preview create() => Preview();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PreviewState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PreviewState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PreviewProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$previewHash() => r'0b19d29bd55a7a36da8f33940b39fc963d595ac7';

/// A download's preview, while the screen looks at it.
///
/// Here, and not in `bootstrap()`, the session is born: it is the one thing
/// that must exist *only* while someone is watching — the loopback server
/// listens and the engine is re-read every two seconds while the screen is
/// open, and `autoDispose` closes them when it goes. It is not listening to an
/// external source that the laziness of `build()` would lose (CLAUDE.md,
/// *External Event Sources*): before the screen there is nothing to listen to.
/// What to do and in which order is decided by `PreviewController`, not by
/// this notifier.

final class PreviewFamily extends $Family
    with
        $ClassFamilyOverride<
          Preview,
          PreviewState,
          PreviewState,
          PreviewState,
          String
        > {
  PreviewFamily._()
    : super(
        retry: null,
        name: r'previewProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A download's preview, while the screen looks at it.
  ///
  /// Here, and not in `bootstrap()`, the session is born: it is the one thing
  /// that must exist *only* while someone is watching — the loopback server
  /// listens and the engine is re-read every two seconds while the screen is
  /// open, and `autoDispose` closes them when it goes. It is not listening to an
  /// external source that the laziness of `build()` would lose (CLAUDE.md,
  /// *External Event Sources*): before the screen there is nothing to listen to.
  /// What to do and in which order is decided by `PreviewController`, not by
  /// this notifier.

  PreviewProvider call(String hash) =>
      PreviewProvider._(argument: hash, from: this);

  @override
  String toString() => r'previewProvider';
}

/// A download's preview, while the screen looks at it.
///
/// Here, and not in `bootstrap()`, the session is born: it is the one thing
/// that must exist *only* while someone is watching — the loopback server
/// listens and the engine is re-read every two seconds while the screen is
/// open, and `autoDispose` closes them when it goes. It is not listening to an
/// external source that the laziness of `build()` would lose (CLAUDE.md,
/// *External Event Sources*): before the screen there is nothing to listen to.
/// What to do and in which order is decided by `PreviewController`, not by
/// this notifier.

abstract class _$Preview extends $Notifier<PreviewState> {
  late final _$args = ref.$arg as String;
  String get hash => _$args;

  PreviewState build(String hash);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PreviewState, PreviewState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PreviewState, PreviewState>,
              PreviewState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// The hashes the engine accepted that are not among the downloads yet.

@ProviderFor(RequestedDownloads)
final requestedDownloadsProvider = RequestedDownloadsProvider._();

/// The hashes the engine accepted that are not among the downloads yet.
final class RequestedDownloadsProvider
    extends $NotifierProvider<RequestedDownloads, Set<String>> {
  /// The hashes the engine accepted that are not among the downloads yet.
  RequestedDownloadsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'requestedDownloadsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$requestedDownloadsHash();

  @$internal
  @override
  RequestedDownloads create() => RequestedDownloads();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Set<String> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Set<String>>(value),
    );
  }
}

String _$requestedDownloadsHash() =>
    r'9743f0fa89abe1eabbca5d5aeedf5eb1e89bff34';

/// The hashes the engine accepted that are not among the downloads yet.

abstract class _$RequestedDownloads extends $Notifier<Set<String>> {
  Set<String> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Set<String>, Set<String>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Set<String>, Set<String>>,
              Set<String>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The returns to the foreground that re-read (not those with the engine held
/// stopped, nor after the service's dispose): `EngineSyncService` counts them,
/// here they are mirrored. For whoever holds a value the stream does not update.

@ProviderFor(EngineResumes)
final engineResumesProvider = EngineResumesProvider._();

/// The returns to the foreground that re-read (not those with the engine held
/// stopped, nor after the service's dispose): `EngineSyncService` counts them,
/// here they are mirrored. For whoever holds a value the stream does not update.
final class EngineResumesProvider
    extends $NotifierProvider<EngineResumes, int> {
  /// The returns to the foreground that re-read (not those with the engine held
  /// stopped, nor after the service's dispose): `EngineSyncService` counts them,
  /// here they are mirrored. For whoever holds a value the stream does not update.
  EngineResumesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'engineResumesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$engineResumesHash();

  @$internal
  @override
  EngineResumes create() => EngineResumes();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$engineResumesHash() => r'2295155da83dd7d88c6d9ff19a22d216a4fb4b63';

/// The returns to the foreground that re-read (not those with the engine held
/// stopped, nor after the service's dispose): `EngineSyncService` counts them,
/// here they are mirrored. For whoever holds a value the stream does not update.

abstract class _$EngineResumes extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The list of active and completed downloads: `EngineSyncService` owns it,
/// here it is mirrored.

@ProviderFor(DownloadsController)
final downloadsControllerProvider = DownloadsControllerProvider._();

/// The list of active and completed downloads: `EngineSyncService` owns it,
/// here it is mirrored.
final class DownloadsControllerProvider
    extends
        $NotifierProvider<
          DownloadsController,
          SyncedValue<List<DownloadItem>>
        > {
  /// The list of active and completed downloads: `EngineSyncService` owns it,
  /// here it is mirrored.
  DownloadsControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'downloadsControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$downloadsControllerHash();

  @$internal
  @override
  DownloadsController create() => DownloadsController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SyncedValue<List<DownloadItem>> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SyncedValue<List<DownloadItem>>>(
        value,
      ),
    );
  }
}

String _$downloadsControllerHash() =>
    r'89d1d31814d115f8c445e120962a9dae6c194228';

/// The list of active and completed downloads: `EngineSyncService` owns it,
/// here it is mirrored.

abstract class _$DownloadsController
    extends $Notifier<SyncedValue<List<DownloadItem>>> {
  SyncedValue<List<DownloadItem>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              SyncedValue<List<DownloadItem>>,
              SyncedValue<List<DownloadItem>>
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                SyncedValue<List<DownloadItem>>,
                SyncedValue<List<DownloadItem>>
              >,
              SyncedValue<List<DownloadItem>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The list of eD2k servers amuled knows, for the technical details.
///
/// It lives as long as the screen that looks at it: whoever enters re-reads it
/// from scratch, and every write below invalidates it after writing.
/// Writes throw instead of ending up in the state: whoever asked for them says so.

@ProviderFor(ServerListController)
final serverListControllerProvider = ServerListControllerProvider._();

/// The list of eD2k servers amuled knows, for the technical details.
///
/// It lives as long as the screen that looks at it: whoever enters re-reads it
/// from scratch, and every write below invalidates it after writing.
/// Writes throw instead of ending up in the state: whoever asked for them says so.
final class ServerListControllerProvider
    extends $AsyncNotifierProvider<ServerListController, List<Ed2kServer>> {
  /// The list of eD2k servers amuled knows, for the technical details.
  ///
  /// It lives as long as the screen that looks at it: whoever enters re-reads it
  /// from scratch, and every write below invalidates it after writing.
  /// Writes throw instead of ending up in the state: whoever asked for them says so.
  ServerListControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'serverListControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$serverListControllerHash();

  @$internal
  @override
  ServerListController create() => ServerListController();
}

String _$serverListControllerHash() =>
    r'72a2c41ddddb68bfb384b018caf51b26e97d2903';

/// The list of eD2k servers amuled knows, for the technical details.
///
/// It lives as long as the screen that looks at it: whoever enters re-reads it
/// from scratch, and every write below invalidates it after writing.
/// Writes throw instead of ending up in the state: whoever asked for them says so.

abstract class _$ServerListController extends $AsyncNotifier<List<Ed2kServer>> {
  FutureOr<List<Ed2kServer>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<Ed2kServer>>, List<Ed2kServer>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<Ed2kServer>>, List<Ed2kServer>>,
              AsyncValue<List<Ed2kServer>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Reads and updates the P2P engine's settings (`/api/v1/preferences`).
///
/// Writes throw instead of ending up in the state: a failed save does not
/// make the settings already shown unreadable.

@ProviderFor(EnginePreferencesController)
final enginePreferencesControllerProvider =
    EnginePreferencesControllerProvider._();

/// Reads and updates the P2P engine's settings (`/api/v1/preferences`).
///
/// Writes throw instead of ending up in the state: a failed save does not
/// make the settings already shown unreadable.
final class EnginePreferencesControllerProvider
    extends
        $AsyncNotifierProvider<EnginePreferencesController, EnginePreferences> {
  /// Reads and updates the P2P engine's settings (`/api/v1/preferences`).
  ///
  /// Writes throw instead of ending up in the state: a failed save does not
  /// make the settings already shown unreadable.
  EnginePreferencesControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'enginePreferencesControllerProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$enginePreferencesControllerHash();

  @$internal
  @override
  EnginePreferencesController create() => EnginePreferencesController();
}

String _$enginePreferencesControllerHash() =>
    r'a8c4107f3280be734f06e5c3883c04bfdcad7595';

/// Reads and updates the P2P engine's settings (`/api/v1/preferences`).
///
/// Writes throw instead of ending up in the state: a failed save does not
/// make the settings already shown unreadable.

abstract class _$EnginePreferencesController
    extends $AsyncNotifier<EnginePreferences> {
  FutureOr<EnginePreferences> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<EnginePreferences>, EnginePreferences>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<EnginePreferences>, EnginePreferences>,
              AsyncValue<EnginePreferences>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
