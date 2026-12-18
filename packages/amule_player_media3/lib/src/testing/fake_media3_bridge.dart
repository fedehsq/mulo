import 'dart:async';

import 'package:flutter/widgets.dart';

import '../gateway/media3_bridge.dart';
import '../gateway/media3_decisions.dart';

/// A call the gateway made on the bridge, in order.
typedef Media3BridgeCall = (String method, List<Object?> arguments);

/// The hand-written fake bridge: it records the calls, and the test sends
/// the Kotlin player's events through [listener]. No Android.
class FakeMedia3Bridge implements Media3Bridge {
  final List<Media3BridgeCall> calls = [];

  /// The listener of each player, as the gateway set it.
  final Map<int, Media3BridgeListener?> listeners = {};

  int _nextId = 1;

  /// When set, `release` waits for the test to complete it: what a stop or
  /// a dispose during a fallback races with.
  Completer<void>? holdRelease;

  /// When set, `create` waits for the test to complete it: what a dispose
  /// races with.
  Completer<void>? holdCreate;

  /// The listener of the last player created: what Kotlin would talk to.
  Media3BridgeListener get listener => listeners[_nextId - 1]!;

  /// The methods called, in order.
  List<String> get methods => [for (final (method, _) in calls) method];

  /// The requests sent with `open` and `seekTo`, in order.
  List<int> get requests => [
    for (final (method, arguments) in calls)
      if (method == 'open' || method == 'seekTo') arguments.last! as int,
  ];

  /// The last request sent: what Kotlin would tag its events with.
  int get lastRequest => requests.last;

  @override
  Future<int> create() async {
    final id = _nextId++;
    calls.add(('create', [id]));
    await holdCreate?.future;
    return id;
  }

  @override
  void listen(int playerId, Media3BridgeListener? listener) =>
      listeners[playerId] = listener;

  @override
  Future<void> open(int playerId, Uri url, Duration start, int request) async =>
      calls.add(('open', [playerId, url, start, request]));

  @override
  Future<void> seekTo(int playerId, Duration position, int request) async =>
      calls.add(('seekTo', [playerId, position, request]));

  @override
  Future<void> setPlaying(int playerId, bool playing) async =>
      calls.add(('setPlaying', [playerId, playing]));

  @override
  Future<void> stop(int playerId) async => calls.add(('stop', [playerId]));

  @override
  Future<void> release(int playerId) async {
    calls.add(('release', [playerId]));
    await holdRelease?.future;
  }

  /// A placeholder, keyed by the player: a test finds it by its key.
  @override
  Widget buildView(int playerId) =>
      SizedBox.expand(key: ValueKey('media3-view-$playerId'));

  /// A file with one playable video and one playable audio track, seekable.
  static const playableTracks = Media3Tracks(
    hasVideo: true,
    videoSupported: true,
    hasAudio: true,
    audioSupported: true,
    seekable: true,
    duration: Duration(minutes: 52),
  );
}
