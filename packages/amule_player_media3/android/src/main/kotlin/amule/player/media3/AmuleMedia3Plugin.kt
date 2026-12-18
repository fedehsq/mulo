package amule.player.media3

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * The Media3 player's Android side: the bridge's host half, the table of players, and the
 * platform view each one draws on.
 */
class AmuleMedia3Plugin : FlutterPlugin, Media3PlayerHostApi {
    private val players = HashMap<Long, Media3PlayerHolder>()
    private var nextId = 1L
    private var context: Context? = null
    private var messenger: BinaryMessenger? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        messenger = binding.binaryMessenger
        Media3PlayerHostApi.setUp(binding.binaryMessenger, this)
        binding.platformViewRegistry.registerViewFactory(
            VIEW_TYPE,
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                // The creation parameter is the player's id: the view attaches to that player,
                // or to nothing if it is already released.
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
                    Media3SurfaceView(context, (args as Number).toLong(), players::get)
            },
        )
    }

    // With the engine gone nobody will release them: the players go with it.
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        Media3PlayerHostApi.setUp(binding.binaryMessenger, null)
        players.values.forEach(Media3PlayerHolder::release)
        players.clear()
        context = null
        messenger = null
    }

    override fun create(): Long {
        val id = nextId++
        // Events on a channel suffixed with the player's id: each gateway hears its own.
        players[id] = Media3PlayerHolder(
            checkNotNull(context),
            Media3PlayerEvents(checkNotNull(messenger), id.toString()),
        )
        return id
    }

    override fun open(playerId: Long, url: String, startMs: Long, request: Long) {
        players[playerId]?.open(url, startMs, request)
    }

    override fun seekTo(playerId: Long, positionMs: Long, request: Long) {
        players[playerId]?.seekTo(positionMs, request)
    }

    override fun setPlaying(playerId: Long, playing: Boolean) {
        players[playerId]?.setPlaying(playing)
    }

    override fun stop(playerId: Long) {
        players[playerId]?.stop()
    }

    override fun release(playerId: Long) {
        players.remove(playerId)?.release()
    }

    private companion object {
        // Dart's `media3SurfaceViewType`: the two must be equal.
        const val VIEW_TYPE = "amule_player_media3/surface"
    }
}
