package amule.player

/** Which `Surface.setFrameRate` the API level offers. */
enum class FrameRateCall {
    /** Below API 30: no vote, the SurfaceView alone at the composer's own rate. */
    NONE,

    /**
     * API 30: the two-argument call, `FRAME_RATE_COMPATIBILITY_FIXED_SOURCE`. It has no
     * seamlessness flag; as far as known Android 11 changes the rate only within the current
     * mode group (the plan's phase 6 checks it on the Fire TV).
     */
    FIXED_SOURCE,

    /**
     * API 31 and later: the same, with `CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS` said explicitly,
     * as Media3 does by default: a vote that would switch the HDMI mode, and blank the
     * screen, is not taken.
     */
    FIXED_SOURCE_SEAMLESS_ONLY,
}

fun frameRateCallFor(sdkInt: Int): FrameRateCall = when {
    sdkInt >= 31 -> FrameRateCall.FIXED_SOURCE_SEAMLESS_ONLY
    sdkInt >= 30 -> FrameRateCall.FIXED_SOURCE
    else -> FrameRateCall.NONE
}

/** A surface's reference as handed to Dart: [id] names it in the bridge, [ref] is mpv's `wid`. */
data class SurfaceHandle(val id: Long, val ref: Long)

/**
 * The JNI global references made for the views' surfaces, until Dart releases them.
 *
 * A reference is deleted only when Dart says mpv no longer names it (`releaseSurface`, after
 * `vo=null` and `wid=0`), or when the view's player is gone (`releaseView`); never when the
 * surface is destroyed, which happens on Android's schedule and cannot wait for Dart. Deleting
 * it while `wid` still names it would be a use-after-free in libmpv the next time it creates a
 * VO (the plan's decision 8). Each reference comes out of the table once: a second release of
 * the same id deletes nothing.
 *
 * Generic in the surface ([S]) so that the JUnit suite runs with no Android runtime; the
 * plugin holds `android.view.Surface`s. Used on the main thread only.
 */
class SurfaceRefTable<S> {
    private class Entry<S>(val viewId: Long, val ref: Long, val surface: S)

    private val entries = LinkedHashMap<Long, Entry<S>>()
    private val releasedViews = HashSet<Long>()
    private var nextId = 1L

    /** Whether [viewId] may still hand references to Dart: not after `releaseView`. */
    fun accepts(viewId: Long): Boolean = viewId !in releasedViews

    /** Records [ref], made for [surface] of [viewId]; null if the view no longer accepts. */
    fun add(viewId: Long, ref: Long, surface: S): SurfaceHandle? {
        if (!accepts(viewId)) return null
        val id = nextId++
        entries[id] = Entry(viewId, ref, surface)
        return SurfaceHandle(id, ref)
    }

    /** How many references are held: what a leak would make grow. */
    val size: Int get() = entries.size

    /** The surface to vote on, while its reference is held. */
    fun surface(id: Long): S? = entries[id]?.surface

    /** The view that made [id]'s reference, while it is held. */
    fun viewOf(id: Long): Long? = entries[id]?.viewId

    /** The reference to delete for [id], once; null if unknown or already released. */
    fun release(id: Long): Long? = entries.remove(id)?.ref

    /** Every reference of [viewId] to delete; the view hands out no more. */
    fun releaseView(viewId: Long): List<Long> {
        releasedViews += viewId
        val ids = entries.filterValues { it.viewId == viewId }.keys.toList()
        return ids.mapNotNull { release(it) }
    }
}
