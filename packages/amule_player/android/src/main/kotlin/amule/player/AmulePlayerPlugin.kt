package amule.player

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.util.Log
import android.view.Surface
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * The player's Android side: the platform view mpv draws on, and the bridge's host half.
 *
 * Registered in every app that takes the player; only a gateway built with the surface output
 * creates a view.
 */
class AmulePlayerPlugin : FlutterPlugin, PlayerSurfaceHostApi {
    private val surfaces = SurfaceRefTable<Surface>()

    /** The live views, by id, for `setKeepScreenOn`. */
    private val views = HashMap<Long, PlayerSurfaceView>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val messenger = binding.binaryMessenger
        PlayerSurfaceHostApi.setUp(messenger, this)
        binding.platformViewRegistry.registerViewFactory(
            VIEW_TYPE,
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                // The events go on a channel suffixed with the view's id: each gateway
                // listens to its own view only.
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
                    PlayerSurfaceView(
                        context,
                        viewId.toLong(),
                        PlayerSurfaceEvents(messenger, viewId.toString()),
                        surfaces,
                    ).also { views[viewId.toLong()] = it }
            },
        )
    }

    // The references still in the table stay: with the engine gone nobody can say mpv no
    // longer names them, and leaking one is safe where deleting it is not.
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        PlayerSurfaceHostApi.setUp(binding.binaryMessenger, null)
    }

    override fun releaseSurface(surfaceId: Long) {
        surfaces.release(surfaceId)?.let(MediaKitGlobalRefs::delete)
        logHeld("released surface $surfaceId")
    }

    override fun releaseView(viewId: Long) {
        // The player behind it is gone: the screen may sleep again.
        views.remove(viewId)?.setKeepScreenOn(false)
        surfaces.releaseView(viewId).forEach(MediaKitGlobalRefs::delete)
        logHeld("released view $viewId")
    }

    // The API level is checked by `frameRateCallFor`, which lint cannot follow.
    @SuppressLint("NewApi")
    override fun voteFrameRate(surfaceId: Long, rate: Double) {
        val surface = surfaces.surface(surfaceId) ?: return
        val call = frameRateCallFor(Build.VERSION.SDK_INT)
        // One line per vote: a screen that blanks (a mode switch) is matched to it in the log.
        Log.i(TAG, "frame rate $rate on surface $surfaceId: $call")
        try {
            when (call) {
                FrameRateCall.NONE -> {}
                FrameRateCall.FIXED_SOURCE ->
                    surface.setFrameRate(rate.toFloat(), Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE)
                FrameRateCall.FIXED_SOURCE_SEAMLESS_ONLY ->
                    surface.setFrameRate(
                        rate.toFloat(),
                        Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE,
                        Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS,
                    )
            }
        } catch (e: RuntimeException) {
            // A surface released between Dart's decision and this call: nothing to vote on.
            Log.w(TAG, "setFrameRate($rate)", e)
        }
    }

    override fun setKeepScreenOn(surfaceId: Long, on: Boolean) {
        val viewId = surfaces.viewOf(surfaceId) ?: return
        views[viewId]?.setKeepScreenOn(on)
    }

    // A line per release, with the references still held: what a teardown that leaks looks
    // like on a device (the plan's phase 4 counted them).
    private fun logHeld(event: String) = Log.i(TAG, "$event, ${surfaces.size} references held")

    private companion object {
        const val TAG = "amule_player"

        // Dart's `playerSurfaceViewType`: the two must be equal.
        const val VIEW_TYPE = "amule_player/surface"
    }
}
