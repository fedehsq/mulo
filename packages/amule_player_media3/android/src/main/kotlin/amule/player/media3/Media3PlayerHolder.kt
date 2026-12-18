package amule.player.media3

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.SurfaceView
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import androidx.media3.extractor.DefaultExtractorsFactory

/**
 * One ExoPlayer: built, listened to, reported to Dart, released. Every call on the main thread,
 * where pigeon's host calls and the platform views run.
 *
 * It opens one progressive file over HTTP and nothing else: a [ProgressiveMediaSource] over
 * [DefaultHttpDataSource] (cross-protocol redirects off, its default), never a
 * `DefaultMediaSourceFactory` or a `DefaultDataSource`, which would let a URL reach `file://`,
 * `content://`, HLS or DASH (guarded).
 */
@OptIn(UnstableApi::class)
internal class Media3PlayerHolder(
    context: Context,
    private val events: Media3PlayerEvents,
) : Player.Listener {
    private val sources = ProgressiveMediaSource.Factory(
        DefaultHttpDataSource.Factory(),
        // An MP3 without a Xing header seeks too.
        DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true),
    ).setLoadErrorHandlingPolicy(PhoneLoadErrorPolicy())

    private val player: ExoPlayer = ExoPlayer.Builder(context)
        .setTrackSelector(
            DefaultTrackSelector(context).apply {
                // Tunneled where the device and both tracks allow it, plain otherwise: on the
                // TCL a tunneled video is what reaches the video plane (the plan, section 10).
                // Media3's own frame-rate strategy (only if seamless) stays: no call of ours.
                setParameters(buildUponParameters().setTunnelingEnabled(true))
            },
        )
        .setMediaSourceFactory(sources)
        .setLoadControl(
            PHONE_STREAM_BUFFER.let {
                DefaultLoadControl.Builder()
                    .setBufferDurationsMsForStreaming(
                        it.minBufferMs,
                        it.maxBufferMs,
                        it.bufferForPlaybackMs,
                        it.bufferForPlaybackAfterRebufferMs,
                    )
                    .build()
            },
        )
        .build()
        .also { it.addListener(this) }

    private val handler = Handler(Looper.getMainLooper())

    // Kotlin keeps the position's clock: Dart keeps none.
    private val tick = Runnable { reportState() }

    /** The request of the last open or seek: every event carries it. */
    private var request = 0L

    /** The current open's tracks have been reported. */
    private var tracksReported = true
    private var released = false
    private var view: SurfaceView? = null

    fun open(url: String, startMs: Long, request: Long) {
        if (released) return
        this.request = request
        tracksReported = false
        player.setMediaSource(sources.createMediaSource(MediaItem.fromUri(Uri.parse(url))), startMs)
        // Paused: nothing plays before Dart has decided the file stays on Media3.
        player.playWhenReady = false
        player.prepare()
        reportState()
    }

    fun seekTo(positionMs: Long, request: Long) {
        if (released) return
        this.request = request
        player.seekTo(positionMs)
        reportState()
    }

    fun setPlaying(playing: Boolean) {
        if (!released) player.playWhenReady = playing
    }

    fun stop() {
        if (released) return
        // Events from here on belong to no request Dart still waits for.
        tracksReported = true
        player.stop()
    }

    fun release() {
        if (released) return
        released = true
        handler.removeCallbacks(tick)
        view?.keepScreenOn = false
        view = null
        player.removeListener(this)
        player.release()
    }

    /** The view of this player: Media3 registers its own holder callback on it. */
    fun attach(surfaceView: SurfaceView) {
        if (released) return
        view = surfaceView
        player.setVideoSurfaceView(surfaceView)
        updateScreen()
    }

    /** The view's surface exists and Media3 has it: Dart may start the player now. */
    fun surfaceReady() {
        if (!released && view != null) events.onSurfaceReady {}
    }

    fun detach(surfaceView: SurfaceView) {
        if (view !== surfaceView) return
        view = null
        surfaceView.keepScreenOn = false
        if (!released) player.clearVideoSurfaceView(surfaceView)
    }

    override fun onTracksChanged(tracks: Tracks) = maybeReportTracks()

    override fun onTimelineChanged(timeline: Timeline, reason: Int) = maybeReportTracks()

    override fun onPlaybackStateChanged(playbackState: Int) {
        maybeReportTracks()
        reportState()
    }

    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) = reportState()

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        if (videoSize.width > 0 && videoSize.height > 0) {
            events.onVideoSize(
                videoSize.width.toLong(),
                videoSize.height.toLong(),
                videoSize.pixelWidthHeightRatio.toDouble(),
            ) {}
        }
    }

    override fun onPlayerError(error: PlaybackException) {
        events.onError(request, error.errorCode.toLong(), error.message ?: error.errorCodeName) {}
    }

    private fun maybeReportTracks() {
        if (tracksReported || released) return
        val tracks = player.currentTracks
        val timeline = player.currentTimeline
        val placeholder = timeline.isEmpty ||
            timeline.getWindow(player.currentMediaItemIndex, Timeline.Window()).isPlaceholder
        if (!tracksKnown(!tracks.isEmpty, placeholder, player.playbackState)) return
        tracksReported = true
        val duration = player.duration
        events.onTracks(
            request,
            Media3TrackFacts(
                hasVideo = tracks.containsType(C.TRACK_TYPE_VIDEO),
                // What the selector would select: exceeding capabilities allowed.
                videoSupported = tracks.isTypeSupported(C.TRACK_TYPE_VIDEO, true),
                hasAudio = tracks.containsType(C.TRACK_TYPE_AUDIO),
                audioSupported = tracks.isTypeSupported(C.TRACK_TYPE_AUDIO, true),
                seekable = player.isCurrentMediaItemSeekable,
                durationMs = if (duration == C.TIME_UNSET) null else duration,
            ),
        ) {}
        // The selected video's size from its format: tunneled, the decoder's output size may
        // never be reported.
        for (group in tracks.groups) {
            if (group.type != C.TRACK_TYPE_VIDEO) continue
            for (i in 0 until group.length) {
                if (!group.isTrackSelected(i)) continue
                val format = group.getTrackFormat(i)
                if (format.width > 0 && format.height > 0) {
                    events.onVideoSize(
                        format.width.toLong(),
                        format.height.toLong(),
                        format.pixelWidthHeightRatio.toDouble(),
                    ) {}
                    return
                }
            }
        }
    }

    private fun reportState() {
        handler.removeCallbacks(tick)
        if (released) return
        val state = player.playbackState
        val playing = player.playWhenReady
        events.onState(request, playbackStateOf(state), playing, player.currentPosition) {}
        updateScreen()
        if (ticksPosition(playing, state)) handler.postDelayed(tick, 1_000)
    }

    private fun updateScreen() {
        view?.keepScreenOn = keepsScreenOn(player.playWhenReady, player.playbackState)
    }
}

/** HTTP errors from the phone are final, but `503 too_many_streams`: see [retryDelayFor]. */
@OptIn(UnstableApi::class)
private class PhoneLoadErrorPolicy : DefaultLoadErrorHandlingPolicy() {
    override fun getRetryDelayMsFor(loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
        val error = loadErrorInfo.exception as? HttpDataSource.InvalidResponseCodeException
        val retryAfter = error?.headerFields?.entries
            ?.firstOrNull { it.key.equals("Retry-After", ignoreCase = true) }
            ?.value?.firstOrNull()
        return retryDelayFor(
            httpStatus = error?.responseCode,
            retryAfter = retryAfter,
            defaultDelayMs = super.getRetryDelayMsFor(loadErrorInfo),
        ) ?: C.TIME_UNSET
    }
}
