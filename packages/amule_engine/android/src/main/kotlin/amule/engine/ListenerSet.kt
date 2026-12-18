package amule.engine

import java.util.concurrent.CopyOnWriteArraySet

/**
 * Who listens to one of the engine's global objects: one per bridge, and there is one bridge
 * per Flutter engine. With a single field a second engine (a headless one, for instance) took
 * over the first one's listener, and detaching removed only its own: the first stayed deaf.
 *
 * Listeners are added and removed from any thread, and notified while others do so.
 */
internal class ListenerSet {
    private val listeners = CopyOnWriteArraySet<() -> Unit>()

    fun add(listener: () -> Unit) {
        listeners.add(listener)
    }

    fun remove(listener: () -> Unit) {
        listeners.remove(listener)
    }

    fun notifyListeners() {
        for (listener in listeners) listener()
    }
}
