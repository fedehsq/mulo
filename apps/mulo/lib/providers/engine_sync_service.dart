import 'package:amule_api/amule_api.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'engine_sync_service.g.dart';

/// The service that owns the engine's stream and polling.
@Riverpod(keepAlive: true)
EngineSyncService engineSyncService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
