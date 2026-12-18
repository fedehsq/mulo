package amule.player.media3

// The Kotlin player's decisions, pure and on plain types: tested in plain JUnit, with no
// Android runtime. The holder converts Media3's types at the edge.

/** Media3's `Player.STATE_*` values, written out so that this file needs no Media3. */
internal const val STATE_IDLE = 1
internal const val STATE_BUFFERING = 2
internal const val STATE_READY = 3
internal const val STATE_ENDED = 4

/** The retry after a `503 too_many_streams` without a `Retry-After` (protocol §10: 1 s). */
internal const val TOO_MANY_STREAMS_RETRY_MS = 1_000L

/**
 * When to retry a load that failed, in milliseconds, or null for never.
 *
 * [httpStatus] is the server's status, null when the failure is not an HTTP answer (an I/O
 * exception), which is retried after [defaultDelayMs], Media3's own. An HTTP status from the
 * phone is final, but `503`: the phone serves a client two streams and refuses a third
 * (`too_many_streams`) for a second, its `Retry-After`. Media3's default would retry a `409
 * playback_stopped` with delays, asking again a phone that said stop.
 */
internal fun retryDelayFor(httpStatus: Int?, retryAfter: String?, defaultDelayMs: Long): Long? =
    when (httpStatus) {
        null -> defaultDelayMs
        503 -> retryAfter?.trim()?.toLongOrNull()?.takeIf { it >= 0 }?.times(1_000)
            ?: TOO_MANY_STREAMS_RETRY_MS
        else -> null
    }

/**
 * Whether the screen stays on: while the film plays or is about to (buffering, or ready,
 * with `playWhenReady`). A film must not end in the TV's screensaver; a paused one may.
 */
internal fun keepsScreenOn(playWhenReady: Boolean, state: Int): Boolean =
    playWhenReady && (state == STATE_BUFFERING || state == STATE_READY)

/** Whether the position is reported once a second: only while it moves. */
internal fun ticksPosition(playWhenReady: Boolean, state: Int): Boolean =
    playWhenReady && state == STATE_READY

/** Media3's state as the bridge's enum; an unknown value is idle. */
internal fun playbackStateOf(state: Int): Media3PlaybackState = when (state) {
    STATE_BUFFERING -> Media3PlaybackState.BUFFERING
    STATE_READY -> Media3PlaybackState.READY
    STATE_ENDED -> Media3PlaybackState.ENDED
    else -> Media3PlaybackState.IDLE
}

/**
 * Whether the file's tracks can be reported: once the tracks are known and the timeline is
 * the file's own (a placeholder says «not seekable, no duration», and the fallback would
 * take it for an MKV without cues), or once the player is ready or ended whatever it found
 * — a file with no track at all changes no `Tracks`.
 */
internal fun tracksKnown(
    hasTracks: Boolean,
    timelineIsPlaceholder: Boolean,
    state: Int,
): Boolean = (hasTracks && !timelineIsPlaceholder) || state == STATE_READY || state == STATE_ENDED

/**
 * Media3's buffer for a file from the phone, in milliseconds of media: what
 * `DefaultLoadControl.Builder.setBufferDurationsMsForStreaming` takes (a loopback `http://` URL
 * is «streaming» to Media3, not «local playback»).
 */
internal data class StreamBufferMs(
    val minBufferMs: Int,
    val maxBufferMs: Int,
    val bufferForPlaybackMs: Int,
    val bufferForPlaybackAfterRebufferMs: Int,
)

/**
 * The buffer the TV starts with. Media3's default starts after 1 s of media; on the TCL, through
 * `LanStreamProxy`, that first frame (4.8–6.0 s after OK) was followed by a 6–8 s rebuffer,
 * playback continuous only from ~12–15 s. Waiting for 3 s of media instead starts once: on the
 * TCL (2026-12-06) 3 s played from 12.8 s after OK with no rebuffer, 5 s from 15.7 s with none
 * either; 3 s is the smaller (`docs/plans/tv_video_plane.md` §12). After a rebuffer Media3's
 * default 2 s stays. The bounds are Media3's defaults (50 s); `DefaultLoadControl` requires both
 * start thresholds to be at most `minBufferMs`, and `minBufferMs` at most `maxBufferMs`.
 */
internal val PHONE_STREAM_BUFFER = StreamBufferMs(
    minBufferMs = 50_000,
    maxBufferMs = 50_000,
    bufferForPlaybackMs = 3_000,
    bufferForPlaybackAfterRebufferMs = 2_000,
)
