/// The aMule engine for a Flutter app: starts it (a foreground service on
/// Android, a child process on the desktop), configures it and wires
/// `amule_api`'s services on top of it.
///
/// A host calls [AmuleEngine.start] once, from its composition root.
/// The UI imports `models.dart`, which holds only the models.
library;

export 'models.dart';
export 'src/amule_engine.dart';
export 'src/config/amule_engine_config.dart';
export 'src/services/engine_gateway.dart' show EngineGateway;
export 'src/services/lan_serve_host.dart';
export 'src/services/preview_service.dart' show PreviewService, PreviewSession;
