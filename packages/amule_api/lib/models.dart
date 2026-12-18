/// The engine's domain models and its exceptions: everything a UI may see, and
/// nothing else.
///
/// A library of its own, and not just `amule_api.dart`, because a UI should
/// not reach the services or the repository. With a single barrel, a screen
/// importing a model would have `EngineSyncService` in hand too; with this
/// one, a host app can require its UI to import only this library.
library;

export 'src/exceptions/amule_exception.dart';
export 'src/models/download_detail.dart';
export 'src/models/download_item.dart';
export 'src/models/ed2k_server.dart';
export 'src/models/engine_event.dart';
export 'src/models/engine_health.dart';
export 'src/models/engine_preferences.dart';
export 'src/models/engine_status.dart';
export 'src/models/export_check.dart';
export 'src/models/reconnect_outcome.dart';
export 'src/models/search_downloads_outcome.dart';
export 'src/models/search_result.dart';
export 'src/models/search_state.dart';
export 'src/models/shared_file_target.dart';
export 'src/models/synced_value.dart';
