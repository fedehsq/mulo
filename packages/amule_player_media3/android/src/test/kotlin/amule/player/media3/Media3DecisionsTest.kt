package amule.player.media3

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class Media3DecisionsTest {
    @Test
    fun aTooManyStreamsIsRetriedAfterItsRetryAfter() {
        assertEquals(2_000L, retryDelayFor(503, "2", defaultDelayMs = 5_000))
        // The protocol's second when the header is missing or not a number.
        assertEquals(1_000L, retryDelayFor(503, null, defaultDelayMs = 5_000))
        assertEquals(1_000L, retryDelayFor(503, "soon", defaultDelayMs = 5_000))
    }

    @Test
    fun aPlaybackStoppedIsFinal() {
        // A phone that said stop is not asked again.
        assertNull(retryDelayFor(409, null, defaultDelayMs = 1_000))
    }

    @Test
    fun everyOtherHttpStatusIsFinal() {
        for (status in listOf(400, 401, 403, 404, 416, 500, 502)) {
            assertNull("$status", retryDelayFor(status, "1", defaultDelayMs = 1_000))
        }
    }

    @Test
    fun anIoFailureIsRetriedAsMedia3Would() {
        assertEquals(3_000L, retryDelayFor(null, null, defaultDelayMs = 3_000))
    }

    @Test
    fun theScreenStaysOnWhilePlayingOrAboutTo() {
        assertTrue(keepsScreenOn(true, STATE_READY))
        assertTrue(keepsScreenOn(true, STATE_BUFFERING))
        assertFalse("paused", keepsScreenOn(false, STATE_READY))
        assertFalse("ended", keepsScreenOn(true, STATE_ENDED))
        assertFalse("stopped", keepsScreenOn(true, STATE_IDLE))
    }

    @Test
    fun thePositionTicksOnlyWhileItMoves() {
        assertTrue(ticksPosition(true, STATE_READY))
        assertFalse(ticksPosition(false, STATE_READY))
        assertFalse(ticksPosition(true, STATE_BUFFERING))
    }

    @Test
    fun theStatesMapOneToOne() {
        assertEquals(Media3PlaybackState.IDLE, playbackStateOf(STATE_IDLE))
        assertEquals(Media3PlaybackState.BUFFERING, playbackStateOf(STATE_BUFFERING))
        assertEquals(Media3PlaybackState.READY, playbackStateOf(STATE_READY))
        assertEquals(Media3PlaybackState.ENDED, playbackStateOf(STATE_ENDED))
        assertEquals(Media3PlaybackState.IDLE, playbackStateOf(99))
    }

    @Test
    fun tracksOnAPlaceholderTimelineWait() {
        // A placeholder says «not seekable, no duration»: reported, every file would fall back.
        assertFalse(tracksKnown(hasTracks = true, timelineIsPlaceholder = true, STATE_BUFFERING))
        assertTrue(tracksKnown(hasTracks = true, timelineIsPlaceholder = false, STATE_BUFFERING))
    }

    @Test
    fun aFileWithNoTrackIsReportedOnceReady() {
        assertFalse(tracksKnown(hasTracks = false, timelineIsPlaceholder = false, STATE_BUFFERING))
        assertTrue(tracksKnown(hasTracks = false, timelineIsPlaceholder = false, STATE_READY))
        assertTrue(tracksKnown(hasTracks = false, timelineIsPlaceholder = false, STATE_ENDED))
    }

    @Test
    fun theTvWaitsForThreeSecondsOfMediaBeforeItStarts() {
        // Media3's 1 s started, then rebuffered for 6–8 s on the TCL; 3 s started once
        // (2026-12-06, the plan's section 12).
        assertEquals(3_000, PHONE_STREAM_BUFFER.bufferForPlaybackMs)
        assertEquals(2_000, PHONE_STREAM_BUFFER.bufferForPlaybackAfterRebufferMs)
    }

    @Test
    fun theStreamBufferSatisfiesDefaultLoadControl() {
        // DefaultLoadControl.Builder throws at build otherwise, i.e. when the player is made.
        with(PHONE_STREAM_BUFFER) {
            assertTrue(bufferForPlaybackMs in 0..minBufferMs)
            assertTrue(bufferForPlaybackAfterRebufferMs in 0..minBufferMs)
            assertTrue(minBufferMs <= maxBufferMs)
        }
    }
}
