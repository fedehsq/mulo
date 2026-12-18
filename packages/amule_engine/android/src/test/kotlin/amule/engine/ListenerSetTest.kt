package amule.engine

import org.junit.Assert.assertEquals
import org.junit.Test

class ListenerSetTest {
    @Test
    fun `a second bridge does not steal the first one's listener, and leaving removes only its own`() {
        val listeners = ListenerSet()
        val heard = mutableListOf<String>()
        val first: () -> Unit = { heard += "first" }
        val second: () -> Unit = { heard += "second" }

        listeners.add(first)
        listeners.add(second)
        listeners.notifyListeners()
        assertEquals(listOf("first", "second"), heard)

        heard.clear()
        listeners.remove(second)
        listeners.notifyListeners()
        assertEquals(listOf("first"), heard)
    }

    @Test
    fun `a listener that leaves while being notified does not break the round`() {
        val listeners = ListenerSet()
        var heard = 0
        lateinit var leaving: () -> Unit
        leaving = { listeners.remove(leaving); heard++ }
        listeners.add(leaving)
        listeners.add { heard++ }

        listeners.notifyListeners()

        assertEquals(2, heard)
    }
}
