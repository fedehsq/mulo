package amule.engine

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AmuleLanPlaybacksTest {
    private val film = LanStreamFact("mac", "f1")
    private val song = LanStreamFact("tv", "f2")

    private fun step(
        previous: List<LanStreamFact>,
        streams: List<LanStreamFact>,
        lingering: Map<LanStreamFact, Long> = emptyMap(),
        blocked: Set<String> = emptySet(),
        nowMs: Long,
    ) = lanPlaybacksOf(previous, streams, lingering, blocked, nowMs)

    @Test
    fun `an open stream is a playback, once per client and file`() {
        // Two streams of the same file (a seek with the old read still open) are one line.
        val result = step(previous = emptyList(), streams = listOf(film, film), nowMs = 0)
        assertEquals(listOf(film), result.shown)
        assertTrue(result.lingering.isEmpty())
        assertNull(result.nextExpiryMs)
    }

    @Test
    fun `a stream that closes lingers, so a seek does not make the banner flicker`() {
        val closed = step(previous = listOf(film), streams = emptyList(), nowMs = 1_000)
        assertEquals(listOf(film), closed.shown)
        assertEquals(mapOf(film to 1_000L), closed.lingering)
        assertEquals(1_000L + LAN_PLAYBACK_LINGER_MS, closed.nextExpiryMs)

        // mpv reconnects: the tail goes, the line stays the same.
        val reopened = step(previous = emptyList(), streams = listOf(film), lingering = closed.lingering, nowMs = 1_400)
        assertEquals(listOf(film), reopened.shown)
        assertTrue(reopened.lingering.isEmpty())
    }

    @Test
    fun `a linger expires after ten seconds without a stream`() {
        val closed = step(previous = listOf(film), streams = emptyList(), nowMs = 1_000)
        val before = step(previous = emptyList(), streams = emptyList(), lingering = closed.lingering, nowMs = 1_000 + LAN_PLAYBACK_LINGER_MS - 1)
        assertEquals(listOf(film), before.shown)
        val after = step(previous = emptyList(), streams = emptyList(), lingering = closed.lingering, nowMs = 1_000 + LAN_PLAYBACK_LINGER_MS)
        assertTrue(after.shown.isEmpty())
        assertTrue(after.lingering.isEmpty())
        assertNull(after.nextExpiryMs)
    }

    @Test
    fun `a linger keeps the time of the first close, not of every re-evaluation`() {
        // An expiry recomputed every time would never arrive.
        val closed = step(previous = listOf(film), streams = emptyList(), nowMs = 1_000)
        val again = step(previous = listOf(film), streams = emptyList(), lingering = closed.lingering, nowMs = 5_000)
        assertEquals(mapOf(film to 1_000L), again.lingering)
    }

    @Test
    fun `two clients are two playbacks, each with its own linger`() {
        val both = step(previous = emptyList(), streams = listOf(song, film), nowMs = 0)
        // In a fixed order: the banner does not swap lines when one moves to its tail.
        assertEquals(listOf(film, song), both.shown)
        val oneClosed = step(previous = listOf(song, film), streams = listOf(song), nowMs = 2_000)
        assertEquals(listOf(film, song), oneClosed.shown)
        assertEquals(mapOf(film to 2_000L), oneClosed.lingering)
        val expired = step(previous = listOf(song), streams = listOf(song), lingering = oneClosed.lingering, nowMs = 2_000 + LAN_PLAYBACK_LINGER_MS)
        assertEquals(listOf(song), expired.shown)
    }

    @Test
    fun `a stopped client leaves at once, its linger dropped, and the others stay`() {
        val closing = step(previous = listOf(film), streams = emptyList(), nowMs = 1_000)
        val stopped = step(
            previous = listOf(song),
            streams = listOf(song, film),
            lingering = closing.lingering,
            blocked = setOf("mac"),
            nowMs = 1_100,
        )
        assertEquals(listOf(song), stopped.shown)
        assertFalse(film in stopped.lingering)
        // And the stream the server closes after the phone stops that playback does not come back as a tail.
        val closed = step(previous = listOf(song, film), streams = listOf(song), lingering = stopped.lingering, blocked = setOf("mac"), nowMs = 1_200)
        assertEquals(listOf(song), closed.shown)
        assertTrue(closed.lingering.isEmpty())
    }

    @Test
    fun `a client that switches file is one playback, its old tail dropped`() {
        // The Mac goes from f1 to f3: without this the notification said «Playing on 2 devices»
        // and the banner had two lines for ten seconds.
        val next = LanStreamFact("mac", "f3")
        val switched = step(previous = listOf(film), streams = listOf(next), nowMs = 1_000)
        assertEquals(listOf(next), switched.shown)
        assertTrue(switched.lingering.isEmpty())

        // The other order: the old stream closes first, the new file opens within the tail.
        val closed = step(previous = listOf(film, song), streams = listOf(song), nowMs = 1_000)
        val reopened = step(previous = listOf(song), streams = listOf(song, next), lingering = closed.lingering, nowMs = 1_500)
        assertEquals(listOf(next, song), reopened.shown)
        assertTrue(reopened.lingering.isEmpty())
    }

    @Test
    fun `a stopped client is refused until it lists the files again`() {
        val blocked = lanBlockedAfter(emptySet(), "mac", LanBlockEvent.STOPPED)
        assertEquals(setOf("mac"), blocked)
        // Another client's list does not lift this one's block.
        assertEquals(setOf("mac"), lanBlockedAfter(blocked, "tv", LanBlockEvent.FILES_LISTED))
        assertTrue(lanBlockedAfter(blocked, "mac", LanBlockEvent.FILES_LISTED).isEmpty())
    }
}
