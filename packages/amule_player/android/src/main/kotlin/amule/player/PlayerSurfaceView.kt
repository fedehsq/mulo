package amule.player

import android.content.Context
import android.util.Log
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import io.flutter.plugin.platform.PlatformView

/**
 * A `SurfaceView` mpv draws on, in a Flutter platform view (Hybrid Composition): SurfaceFlinger
 * latches mpv's buffers directly, instead of waiting for a Flutter frame, and a frame-rate vote
 * on its layer is what moves a TV's composer to the content's rate (the plan, section 2).
 *
 * It decides nothing: it makes one global reference per surface, tells Dart, and leaves the
 * reference in [surfaces] until Dart releases it. Not focusable: the keys stay with Flutter,
 * where the controls are.
 */
internal class PlayerSurfaceView(
    context: Context,
    private val viewId: Long,
    private val events: PlayerSurfaceEvents,
    private val surfaces: SurfaceRefTable<Surface>,
) : PlatformView, SurfaceHolder.Callback {
    private val view = SurfaceView(context).apply {
        isFocusable = false
        isFocusableInTouchMode = false
    }

    /** The live surface's handle, from its first `surfaceChanged` to its `surfaceDestroyed`. */
    private var current: SurfaceHandle? = null

    init {
        view.holder.addCallback(this)
    }

    override fun getView(): View = view

    /** While mpv plays on it, the screen stays on (Dart decides: `keepsScreenOnFor`). */
    fun setKeepScreenOn(on: Boolean) {
        view.keepScreenOn = on
    }

    // The callback stays registered after `dispose`: removing the view from the window
    // destroys its surface, and Dart has to hear it to detach and release.
    override fun dispose() {}

    override fun surfaceCreated(holder: SurfaceHolder) {}

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        // A handle Dart already released (its reference deleted) is not sent again: a new
        // reference is made instead.
        val handle = current?.takeIf { surfaces.surface(it.id) != null }
            ?: newHandle(holder.surface)?.also { current = it } ?: return
        events.onSurfaceChanged(handle.id, handle.ref, width.toLong(), height.toLong()) {}
    }

    // Returns at once, as Android requires: mpv keeps its own reference to the window, so until
    // Dart detaches its swaps fail with EGL errors rather than crash, and the global reference
    // stays in the table until the acknowledgement.
    override fun surfaceDestroyed(holder: SurfaceHolder) {
        val handle = current ?: return
        current = null
        events.onSurfaceDestroyed(handle.id) {}
    }

    private fun newHandle(surface: Surface): SurfaceHandle? {
        // After `releaseView` no reference is handed out: no player would ever release it.
        if (!surfaces.accepts(viewId)) return null
        val ref = MediaKitGlobalRefs.create(surface)
        if (ref == 0L) {
            events.onSurfaceUnavailable("no global reference from media_kit's Android helper") {}
            return null
        }
        return surfaces.add(viewId, ref, surface)
            ?.also { Log.i("amule_player", "surface ${it.id} for view $viewId, ${surfaces.size} references held") }
    }
}
