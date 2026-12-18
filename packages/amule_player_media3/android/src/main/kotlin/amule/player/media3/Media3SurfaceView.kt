package amule.player.media3

import android.content.Context
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import io.flutter.plugin.platform.PlatformView

/**
 * A `SurfaceView` a Media3 player draws on, in a Flutter platform view (Hybrid Composition):
 * a real layer of SurfaceFlinger, which a tunneled decoder turns into a sideband stream on the
 * video plane.
 *
 * Media3's own holder callback clears the surface when it is destroyed, synchronously on the
 * main thread: no reference crosses to Dart, and no acknowledgement is needed (unlike
 * amule_player's mpv surface). Not focusable: the keys stay with Flutter, where the controls
 * are.
 */
internal class Media3SurfaceView(
    context: Context,
    private val playerId: Long,
    private val players: (Long) -> Media3PlayerHolder?,
) : PlatformView, SurfaceHolder.Callback {
    private val view = SurfaceView(context).apply {
        isFocusable = false
        isFocusableInTouchMode = false
    }

    init {
        // A view created for a player already released attaches nothing. Media3 registers its
        // own holder callback in `attach`, before this one: by the time `surfaceCreated` reaches
        // us, Media3 has the surface.
        players(playerId)?.let { player ->
            player.attach(view)
            view.holder.addCallback(this)
            if (view.holder.surface?.isValid == true) player.surfaceReady()
        }
    }

    override fun surfaceCreated(holder: SurfaceHolder) {
        players(playerId)?.surfaceReady()
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}

    override fun surfaceDestroyed(holder: SurfaceHolder) {}

    override fun getView(): View = view

    // The player and its view go away in either order.
    override fun dispose() {
        view.holder.removeCallback(this)
        players(playerId)?.detach(view)
        view.keepScreenOn = false
    }
}
