import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../services/phone_playbacks.dart';

part 'phone_playbacks.g.dart';

/// How a phone's file is opened in the player, and who stops it when the app
/// goes to the background: `bootstrap.dart` builds it with the real player,
/// the tests with their own.
@Riverpod(keepAlive: true)
PhonePlaybacks phonePlaybacks(Ref ref) =>
    throw UnimplementedError('overridden in bootstrap.dart');
