/// The surface output's decisions: which mpv properties, in which order, and
/// when a frame rate is voted and a surface reference released.
///
/// Pure, and without media_kit: the gateway applies what these functions
/// return (see `docs/plans/tv_video_plane.md`, decisions 7 and 8). The order
/// of mpv's properties is media_kit_video 2.0.1's
/// (`AndroidVideoController`), read in its source: a rule found by a crash
/// there, and kept here by a test rather than by memory.
library;

import '../models/preview_playback.dart';

/// One mpv property and its value, in the order they are set.
typedef MpvProperty = (String name, String value);

/// The video output on a surface: one for every codec. `mediacodec_embed`
/// costs less CPU but shows black for what decodes in software (XviD), and
/// would need a VO chosen per file (the plan, decision 2).
const surfaceVideoOutput = 'gpu';

/// What media_kit_video's Android controller sets when it is created, which
/// the surface output does not build: set once, before the first file.
///
/// `vo=null` first: a VO initialized before `wid` names a surface makes
/// libmpv crash (media_kit's own comment). `vid=auto`: media_kit's `Player`
/// creates mpv with `vid=no`, and without it there is no picture. Without
/// `hwdec` and `hwdec-codecs`, which the controller sets too: `mpvOptionsFor`
/// owns them, at every load.
const List<MpvProperty> surfaceOutputSetup = [
  ('vo', 'null'),
  ('vid', 'auto'),
  ('opengl-es', 'yes'),
  ('force-window', 'yes'),
  ('gpu-context', 'android'),
  ('sub-use-margins', 'no'),
  ('sub-font-provider', 'none'),
  ('sub-scale-with-window', 'yes'),
];

/// Gives mpv a surface: [wid] is the address of a JNI global reference to an
/// `android.view.Surface`, [width] × [height] its size in pixels.
///
/// The order is media_kit_video's `widListener`: `vo=null` first, so that
/// the VO is created again after the size; the size before `wid`; `wid`
/// before the VO that reads it. A size of 0 is sent as 1, as media_kit does
/// before it knows one.
List<MpvProperty> surfaceAttachSequence({
  required int wid,
  required int width,
  required int height,
}) => [
  ('vo', 'null'),
  ('android-surface-size', '${_atLeastOne(width)}x${_atLeastOne(height)}'),
  ('wid', '$wid'),
  ('vo', surfaceVideoOutput),
];

/// Takes the surface away from mpv: the VO first, then the reference it
/// reads. With `wid=0` and a VO still set libmpv crashes (media_kit's
/// comment), so `vo=null` comes first.
const List<MpvProperty> surfaceDetachSequence = [('vo', 'null'), ('wid', '0')];

int _atLeastOne(int pixels) => pixels < 1 ? 1 : pixels;

/// The slowest and fastest content rates voted: below 10 or above 120
/// `container-fps` is not a video's rate (an audio file's cover, a
/// variable-rate file's guess), and a vote would move the display for
/// nothing.
const minVotedFrameRate = 10.0;
const maxVotedFrameRate = 120.0;

/// The rate to vote for [containerFps], mpv's `container-fps` as a string,
/// or null for no vote: absent, not a number, not finite, or outside
/// [minVotedFrameRate]..[maxVotedFrameRate].
double? frameRateToVote(String? containerFps) {
  final rate = double.tryParse(containerFps?.trim() ?? '');
  if (rate == null || !rate.isFinite) return null;
  if (rate < minVotedFrameRate || rate > maxVotedFrameRate) return null;
  return rate;
}

/// How finely the position reaches the UI with the surface output: a time
/// on screen is shown in seconds.
const surfacePositionStep = Duration(seconds: 1);

/// Whether [next] goes out to the UI over [current], with the surface
/// output: always when something besides the position changed, and for the
/// position only when it enters another [surfacePositionStep].
///
/// mpv reports the position at every frame, and every value published
/// rebuilds the player's widgets: a Flutter frame per video frame. Over a
/// texture that frame is drawn anyway; over a surface it is a second layer
/// changing at the video's rate, and on the TCL it cost the cadence the
/// surface was for (a third of the frames off their vsync, against a few
/// with Flutter idle) and two thirds of a core (2026-12-06, the plan's
/// phase 4). The reducer keeps the exact position: only what is published
/// is coarser.
bool publishesOverSurface(PreviewPlayback current, PreviewPlayback next) =>
    next.copyWith(position: current.position) != current ||
    next.position.inMicroseconds ~/ surfacePositionStep.inMicroseconds !=
        current.position.inMicroseconds ~/ surfacePositionStep.inMicroseconds;

/// Whether the screen stays on over the surface output: while playing, with
/// no error. media_kit keeps it on from its `Video` widget, which the
/// surface output does not build: without this a film played on the TV's
/// surface ended in the screensaver. The same rule as the Media3 player's.
bool keepsScreenOnFor(PreviewPlayback playback) =>
    playback.playing && playback.error == null;

/// The `setKeepScreenOn` to send, or null for none: [sent] is the last one
/// sent, [surfaceId] the surface mpv draws on now (null: none, and nothing to
/// set). A new surface gets the current wish; an unchanged one gets nothing;
/// a view that was never turned on is not turned off.
(int surfaceId, bool on)? keepScreenOnCall({
  required (int, bool)? sent,
  required int? surfaceId,
  required PreviewPlayback playback,
}) {
  if (surfaceId == null) return null;
  final call = (surfaceId, keepsScreenOnFor(playback));
  if (call == sent) return null;
  if (sent == null && !call.$2) return null;
  return call;
}

/// A surface the native side made a reference for: [id] names it in the
/// bridge, [wid] is the reference's address that mpv reads.
final class SurfaceRef {
  const SurfaceRef({
    required this.id,
    required this.wid,
    required this.width,
    required this.height,
  });

  final int id;
  final int wid;
  final int width;
  final int height;
}

/// What happened to the surface or to the player.
sealed class SurfaceEvent {
  const SurfaceEvent();
}

/// The native side has a surface, new or resized: it made a reference for a
/// new one, and kept the same [SurfaceRef.id] for a resize.
final class SurfaceChanged extends SurfaceEvent {
  const SurfaceChanged(this.ref);
  final SurfaceRef ref;
}

/// The surface [id] is gone. The native side keeps its reference until it is
/// released: mpv may still be naming it.
final class SurfaceDestroyed extends SurfaceEvent {
  const SurfaceDestroyed(this.id);
  final int id;
}

/// mpv reports the file's `container-fps` (a new file, a reload).
final class ContentRateChanged extends SurfaceEvent {
  const ContentRateChanged(this.containerFps);
  final String? containerFps;
}

/// The player is about to be disposed: mpv must not name a surface after.
final class SurfaceOutputDisposed extends SurfaceEvent {
  const SurfaceOutputDisposed();
}

/// What the gateway does, in order.
sealed class SurfaceEffect {
  const SurfaceEffect();
}

final class SetMpvProperties extends SurfaceEffect {
  const SetMpvProperties(this.properties);
  final List<MpvProperty> properties;
}

/// `Surface.setFrameRate` on the surface [surfaceId].
final class VoteFrameRate extends SurfaceEffect {
  const VoteFrameRate(this.surfaceId, this.rate);
  final int surfaceId;
  final double rate;
}

/// The acknowledgement: mpv no longer names [surfaceId], and the native side
/// may delete its reference.
final class ReleaseSurface extends SurfaceEffect {
  const ReleaseSurface(this.surfaceId);
  final int surfaceId;
}

/// Which surface mpv is drawing on, and what was voted on it.
final class SurfaceLink {
  const SurfaceLink({
    this.attached,
    this.votedRate,
    this.contentRate,
    this.disposed = false,
    this.released = const {},
  });

  /// The surface whose reference mpv's `wid` holds, or null.
  final SurfaceRef? attached;

  /// The rate voted on [attached]: a vote is once per surface and rate.
  final double? votedRate;

  /// The current file's rate, when it is one worth voting.
  final double? contentRate;

  final bool disposed;

  /// The surfaces already released: their references are deleted, and a
  /// `wid` naming one would be a use-after-free.
  final Set<int> released;
}

final class SurfaceTransition {
  const SurfaceTransition(this.link, this.effects);
  final SurfaceLink link;
  final List<SurfaceEffect> effects;
}

/// The surface's lifecycle (the plan's decision 8) and the vote (decision 7).
///
/// - A reference is released only after the detach that stops mpv naming it,
///   in the same list of effects: deleting a JNI global reference that `wid`
///   still names is a use-after-free in libmpv, the next time it creates a
///   VO. media_kit's own answer is to delete it 5 s later; this one waits for
///   the detach instead, with no timer.
/// - A reference the gateway never attached (replaced before, or arriving
///   after the dispose) is released at once.
/// - The vote is once per surface and rate: a `reloadAt` of the same file
///   reports the same rate and votes nothing, so it cannot switch the
///   display mode again; a new surface or a new rate does vote.
/// - A surface already released is never attached again: a view that still
///   held it (one replaced by another view's surface, then resized) would
///   hand mpv a deleted reference.
SurfaceTransition reduceSurface(SurfaceLink link, SurfaceEvent event) {
  if (event case SurfaceChanged(
    :final ref,
  ) when link.released.contains(ref.id)) {
    return SurfaceTransition(link, const []);
  }
  final transition = _reduceSurface(link, event);
  final next = transition.link;
  return SurfaceTransition(
    SurfaceLink(
      attached: next.attached,
      votedRate: next.votedRate,
      contentRate: next.contentRate,
      disposed: next.disposed,
      released: {
        ...link.released,
        for (final effect in transition.effects)
          if (effect is ReleaseSurface) effect.surfaceId,
      },
    ),
    transition.effects,
  );
}

SurfaceTransition _reduceSurface(SurfaceLink link, SurfaceEvent event) {
  switch (event) {
    case SurfaceChanged(:final ref):
      if (link.disposed) {
        return SurfaceTransition(link, [ReleaseSurface(ref.id)]);
      }
      final previous = link.attached;
      final sameSurface = previous?.id == ref.id;
      final effects = <SurfaceEffect>[
        if (previous != null && !sameSurface) ...[
          const SetMpvProperties(surfaceDetachSequence),
          ReleaseSurface(previous.id),
        ],
        SetMpvProperties(
          surfaceAttachSequence(
            wid: ref.wid,
            width: ref.width,
            height: ref.height,
          ),
        ),
      ];
      var voted = sameSurface ? link.votedRate : null;
      final rate = link.contentRate;
      if (rate != null && rate != voted) {
        effects.add(VoteFrameRate(ref.id, rate));
        voted = rate;
      }
      return SurfaceTransition(
        SurfaceLink(
          attached: ref,
          votedRate: voted,
          contentRate: link.contentRate,
        ),
        effects,
      );
    case SurfaceDestroyed(:final id):
      if (link.attached?.id != id) {
        return SurfaceTransition(link, [ReleaseSurface(id)]);
      }
      return SurfaceTransition(
        SurfaceLink(contentRate: link.contentRate, disposed: link.disposed),
        [const SetMpvProperties(surfaceDetachSequence), ReleaseSurface(id)],
      );
    case ContentRateChanged(:final containerFps):
      final rate = frameRateToVote(containerFps);
      final attached = link.attached;
      final votes = rate != null && attached != null && rate != link.votedRate;
      return SurfaceTransition(
        SurfaceLink(
          attached: attached,
          votedRate: votes ? rate : link.votedRate,
          contentRate: rate,
          disposed: link.disposed,
        ),
        [if (votes) VoteFrameRate(attached.id, rate)],
      );
    case SurfaceOutputDisposed():
      final attached = link.attached;
      return SurfaceTransition(const SurfaceLink(disposed: true), [
        if (attached != null) ...[
          const SetMpvProperties(surfaceDetachSequence),
          ReleaseSurface(attached.id),
        ],
      ]);
  }
}
