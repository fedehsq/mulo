/// The domain models of the engine as seen from the side that starts it: all
/// the UI may see, and nothing else.
///
/// A library of its own, like `package:amule_api/models.dart`, because the UI
/// must not reach the gateway or the services: with a single library, a
/// screen importing a model would also have in hand what controls the
/// engine. A guard test requires the UI to import only this one from the
/// plugin.
library;

export 'src/models/engine_lifecycle.dart';
export 'src/models/file_export.dart';
export 'src/models/lan_sharing.dart';
export 'src/models/lan_tls_front.dart';
export 'src/models/preview.dart';
export 'src/models/save_folder.dart';
