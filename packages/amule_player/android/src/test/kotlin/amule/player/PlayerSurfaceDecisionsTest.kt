package amule.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FrameRateCallTest {
    @Test
    fun `no vote below API 30, where setFrameRate does not exist`() {
        // Fire OS 6 and 7 (API 25, 28): the SurfaceView alone.
        assertEquals(FrameRateCall.NONE, frameRateCallFor(25))
        assertEquals(FrameRateCall.NONE, frameRateCallFor(29))
    }

    @Test
    fun `API 30 has only the two-argument call`() {
        assertEquals(FrameRateCall.FIXED_SOURCE, frameRateCallFor(30))
    }

    @Test
    fun `from API 31 the vote is seamless only`() {
        // A vote that switches the HDMI mode blanks the screen: never from 31 on.
        assertEquals(FrameRateCall.FIXED_SOURCE_SEAMLESS_ONLY, frameRateCallFor(31))
        assertEquals(FrameRateCall.FIXED_SOURCE_SEAMLESS_ONLY, frameRateCallFor(36))
    }
}

class SurfaceRefTableTest {
    @Test
    fun `each surface gets its own id and keeps its reference`() {
        val table = SurfaceRefTable<String>()
        val first = table.add(viewId = 7, ref = 0x100, surface = "a")!!
        val second = table.add(viewId = 7, ref = 0x200, surface = "b")!!
        assertNotEquals(first.id, second.id)
        assertEquals(0x100L, first.ref)
        assertEquals("a", table.surface(first.id))
        assertEquals("b", table.surface(second.id))
    }

    @Test
    fun `a reference comes out once, on the acknowledgement`() {
        // A second delete of the same global reference is a JNI error: a double release from
        // Dart (a surface released by its replacement, then by its destroy) deletes nothing.
        val table = SurfaceRefTable<String>()
        val handle = table.add(viewId = 1, ref = 0x100, surface = "a")!!
        assertEquals(0x100L, table.release(handle.id))
        assertNull(table.release(handle.id))
        assertNull(table.surface(handle.id))
        assertNull(table.release(999))
    }

    @Test
    fun `releasing a view deletes its references only, and it hands out no more`() {
        val table = SurfaceRefTable<String>()
        val mine = table.add(viewId = 1, ref = 0x100, surface = "a")!!
        table.add(viewId = 1, ref = 0x101, surface = "b")!!
        val other = table.add(viewId = 2, ref = 0x200, surface = "c")!!

        assertEquals(listOf(0x100L, 0x101L), table.releaseView(1))
        assertNull(table.release(mine.id))
        assertEquals("c", table.surface(other.id))
        // What the device log counts after every release: a leak would make it grow.
        assertEquals(1, table.size)

        // A surface the view gets after its player is gone would be released by nobody.
        assertFalse(table.accepts(1))
        assertNull(table.add(viewId = 1, ref = 0x102, surface = "d"))
        assertTrue(table.accepts(2))
        assertEquals(emptyList<Long>(), table.releaseView(1))
    }

    @Test
    fun `keep-screen-on reaches the view that owns the surface, while its reference is held`() {
        // `setKeepScreenOn(surfaceId)` must find the right view, and none once released: a
        // view whose player is gone must not keep the screen on.
        val table = SurfaceRefTable<String>()
        val first = table.add(viewId = 7, ref = 0x100, surface = "a")!!
        val second = table.add(viewId = 9, ref = 0x200, surface = "b")!!
        assertEquals(7L, table.viewOf(first.id))
        assertEquals(9L, table.viewOf(second.id))
        table.release(first.id)
        assertNull(table.viewOf(first.id))
        assertNull(table.viewOf(999))
    }
}
