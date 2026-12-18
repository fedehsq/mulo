import 'package:mulo_shared/services/phone_pairing_session.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'phone_pairing_session_factory.g.dart';

/// How a phone's pairing is opened: the real listener, with the pinned client
/// and the keychain, is wired by `bootstrap.dart`; tests put in their own.
@Riverpod(keepAlive: true)
PhonePairingSessionFactory phonePairingSessionFactory(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
