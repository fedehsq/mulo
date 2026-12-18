import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../gateway/preview_player_gateway.dart';
import '../models/preview_format.dart';
import '../models/preview_playback.dart';

/// An open requested from the fake gateway.
@immutable
class PreviewOpenCall {
  const PreviewOpenCall(
    this.url,
    this.format,
    this.start, {
    this.expectsVideo = true,
  });

  final Uri url;
  final PreviewFormat format;
  final Duration start;
  final bool expectsVideo;

  @override
  bool operator ==(Object other) =>
      other is PreviewOpenCall &&
      other.url == url &&
      other.format == format &&
      other.start == start &&
      other.expectsVideo == expectsVideo;

  @override
  int get hashCode => Object.hash(url, format, start, expectsVideo);

  @override
  String toString() =>
      'PreviewOpenCall($url, $format, $start, expectsVideo: $expectsVideo)';
}

/// The hand-written fake gateway: the test sets the state with [push] and
/// checks what was asked of it. No libmpv, which does not load in a
/// `flutter test`.
class FakePreviewPlayerGateway implements PreviewPlayerGateway {
  FakePreviewPlayerGateway([PreviewPlayback initial = const PreviewPlayback()])
    : _playback = ValueNotifier(initial);

  final ValueNotifier<PreviewPlayback> _playback;

  final List<PreviewOpenCall> opens = [];
  final List<Duration> reloads = [];
  int playOrPauseCalls = 0;
  int stops = 0;
  bool disposed = false;

  /// The state the "real" player would have just published.
  void push(PreviewPlayback playback) => _playback.value = playback;

  @override
  ValueListenable<PreviewPlayback> get playback => _playback;

  @override
  Future<void> open(
    Uri url, {
    required PreviewFormat format,
    Duration start = Duration.zero,
    bool expectsVideo = true,
  }) async => opens.add(
    PreviewOpenCall(url, format, start, expectsVideo: expectsVideo),
  );

  @override
  Future<void> reloadAt(Duration position) async => reloads.add(position);

  @override
  Future<void> playOrPause() async => playOrPauseCalls++;

  @override
  Future<void> stop() async => stops++;

  @override
  Widget buildVideo(BuildContext context) => const SizedBox.shrink();

  @override
  Future<void> dispose() async => disposed = true;
}
