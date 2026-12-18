/// The aMule engine client: `amuleapi` (REST + SSE) in front of `amuled`.
///
/// What this library exports: the domain models and the exceptions (also
/// available on their own, in `models.dart`), the repository, the
/// authentication interceptor and the services that keep the engine's state.
/// The DTOs and the mappers stay in `src/`: they are the wire format, and
/// nothing above the repository should see them. Of the generated client only
/// the class is exported, because the composition root builds it.
library;

export 'models.dart';
export 'src/amule_endpoints.dart';
export 'src/api/amule_api_client.dart' show AmuleApiClient;
// From the files below, `show` exports only what a client uses, or what a
// user of the package needs to change one of our choices (the anti-fake
// filter's rules, to write their own starting from ours): the pure reducers
// and the services' timing constants are details tested by the package's own
// suite (which imports them from `src/`), and every extra public name is one
// more contract not to break. `MutableObservableValue` stays inside: only the
// service that owns it writes it.
export 'src/models/release_names.dart'
    show bracketedTags, releaseNoise, withoutExtension;
export 'src/observable_value.dart' show ObservableValue;
export 'src/repositories/amule_repository.dart';
export 'src/services/amule_auth_interceptor.dart' show AmuleAuthInterceptor;
export 'src/services/download_activity.dart'
    show DownloadCompletions, downloadCompletions, downloadsInProgress;
export 'src/services/engine_sync_service.dart'
    show EngineSyncService, missingSpaceFor;
export 'src/services/search_service.dart' show SearchService;
export 'src/services/server_priority_service.dart' show ServerPriorityService;
export 'src/services/suspicious_search_results.dart'
    show SuspiciousResultTest, isSuspiciousSearchResult;
export 'src/services/silent_logger.dart' show silentLogger;
