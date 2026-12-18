package amule.engine

import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.embedding.engine.plugins.lifecycle.HiddenLifecycleReference
import io.flutter.plugin.common.PluginRegistry

/**
 * The plugin's entry point: the app writes nothing in its Activity. The bridge lives as long as
 * the Flutter engine; the Activity, with its results and its return to the foreground, arrives
 * here from the binding and is handed to the bridge.
 */
class AmuleEnginePlugin : FlutterPlugin, ActivityAware {
    private var bridge: EngineBridge? = null
    private var binding: ActivityPluginBinding? = null
    private var lifecycle: Lifecycle? = null

    private val activityResults = PluginRegistry.ActivityResultListener { requestCode, resultCode, data ->
        bridge?.onActivityResult(requestCode, resultCode, data) == true
    }

    private val permissionResults = PluginRegistry.RequestPermissionsResultListener { requestCode, _, _ ->
        if (requestCode != EngineBridge.NOTIFICATION_PERMISSION_REQUEST) return@RequestPermissionsResultListener false
        bridge?.onNotificationsMaybeChanged()
        true
    }

    /**
     * In onResume and not in onCreate: after a crash or giving up the Activity may stay alive,
     * and whoever brings the app back to the foreground expects it to try again. Not after
     * a user stop, though: see [shouldStartOnResume]. It is when the system allows starting a
     * foreground service, and repeating it is harmless: if the daemon is alive the start is
     * skipped. Without a config (the first start, before Dart) nothing starts: `configure` does it.
     */
    private val resumeObserver = object : DefaultLifecycleObserver {
        override fun onResume(owner: LifecycleOwner) {
            val activity = binding?.activity ?: return
            if (AmuleEngineConfigStore.load(activity)?.autoStartOnResume == true) {
                AmuleForegroundService.startOnResume(activity)
            }
            // Wanted sharing comes back up even after a user stop, or after a sticky restart the system
            // denied the foreground to: without ever going through the engine's start.
            if (AmuleLanSharing.isWanted(activity)) AmuleForegroundService.serve(activity)
            bridge?.onNotificationsMaybeChanged()
        }
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        bridge = EngineBridge(flutterPluginBinding.applicationContext, flutterPluginBinding.binaryMessenger)
            .also { it.attach() }
    }

    override fun onDetachedFromEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        bridge?.detach()
        bridge = null
    }

    override fun onAttachedToActivity(activityBinding: ActivityPluginBinding) = attachActivity(activityBinding)

    override fun onReattachedToActivityForConfigChanges(activityBinding: ActivityPluginBinding) =
        attachActivity(activityBinding)

    override fun onDetachedFromActivityForConfigChanges() = detachActivity()

    override fun onDetachedFromActivity() = detachActivity()

    private fun attachActivity(activityBinding: ActivityPluginBinding) {
        binding = activityBinding
        bridge?.activity = activityBinding.activity
        activityBinding.addActivityResultListener(activityResults)
        activityBinding.addRequestPermissionsResultListener(permissionResults)
        lifecycle = (activityBinding.lifecycle as HiddenLifecycleReference).lifecycle
            .also { it.addObserver(resumeObserver) }
    }

    private fun detachActivity() {
        lifecycle?.removeObserver(resumeObserver)
        lifecycle = null
        binding?.removeActivityResultListener(activityResults)
        binding?.removeRequestPermissionsResultListener(permissionResults)
        binding = null
        bridge?.activity = null
    }
}
