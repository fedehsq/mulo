import 'package:mulo_shared/services/phone_playback_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'phone_playback_factory.g.dart';

/// How a phone's file is opened in the player: the real player and the proxy
/// are wired by `bootstrap.dart`, tests put in fake ones.
@Riverpod(keepAlive: true)
PhonePlaybackFactory phonePlaybackFactory(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
