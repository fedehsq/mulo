package amule.player

import android.util.Log
import java.lang.reflect.Method

/**
 * JNI global references to a `Surface`, through media_kit's own native helper: the value libmpv
 * reads as `wid` is the address of such a reference, and media_kit_libs_android_video ships the
 * one library that makes them (`libmediakitandroidhelper.so`, loaded by its class).
 *
 * By reflection, exactly as media_kit_video's `VideoOutput.java` does: the helper is not a
 * dependency this module compiles against (it lives in a carrier the host app pins, see the
 * plan's section 4), and calling a library of our own to do the same would add native code to a
 * package that has none. A broken reflection after an upgrade fails at run time, with no
 * picture and a log line, not at build time: hence the versions below, compared by a guard with
 * the TV's pins, so that an upgrade goes red until someone has played a file on a TV.
 *
 * The only file that names media_kit's Android classes (guarded).
 *
 * Tried with media_kit_video 2.0.1 and media_kit_libs_android_video 1.3.8.
 */
internal object MediaKitGlobalRefs {
    private const val TAG = "amule_player"

    private val methods: Pair<Method, Method>? = try {
        val helper = Class.forName("com.alexmercerind.mediakitandroidhelper.MediaKitAndroidHelper")
        val create = helper.getDeclaredMethod("newGlobalObjectRef", Any::class.java)
        val delete = helper.getDeclaredMethod("deleteGlobalObjectRef", Long::class.javaPrimitiveType)
        create.isAccessible = true
        delete.isAccessible = true
        create to delete
    } catch (e: Throwable) {
        Log.e(TAG, "media_kit's Android helper not found: no surface output", e)
        null
    }

    /** The address of a new global reference to [surface], or 0 when it cannot be made. */
    fun create(surface: Any): Long = try {
        (methods?.first?.invoke(null, surface) as Long?) ?: 0L
    } catch (e: Throwable) {
        Log.e(TAG, "newGlobalObjectRef", e)
        0L
    }

    fun delete(ref: Long) {
        try {
            methods?.second?.invoke(null, ref)
        } catch (e: Throwable) {
            Log.e(TAG, "deleteGlobalObjectRef", e)
        }
    }
}
