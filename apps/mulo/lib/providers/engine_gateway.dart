import 'package:amule_engine/amule_engine.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'engine_gateway.g.dart';

/// The side that starts the engine. Built by `bootstrap.dart`.
@Riverpod(keepAlive: true)
EngineGateway engineGateway(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
