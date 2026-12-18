import 'package:mulo_shared/services/paired_phones_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'paired_phones_service.g.dart';

/// The phones paired with this TV. `bootstrap.dart` always builds it: the TV
/// is only a home sharing client.
@Riverpod(keepAlive: true)
PairedPhonesService pairedPhonesService(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
