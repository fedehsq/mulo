import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'paired_phones_service.g.dart';

/// The phones paired with this computer. Built by `bootstrap.dart`, only where
/// this device acts as a home sharing client: `null` elsewhere, and «Sul
/// telefono» is not there (protocol, §13: by capability, never by platform).
@Riverpod(keepAlive: true)
PairedPhonesService? pairedPhonesService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
