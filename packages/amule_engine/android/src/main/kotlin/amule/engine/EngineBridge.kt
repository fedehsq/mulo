package amule.engine

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.BinaryMessenger
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * The native side of the bridge to Dart: it translates the generated types and nothing else. The
 * decisions are in AmuleDaemonDecisions, the effects in the runner and the service.
 *
 * It lives as long as the Flutter engine the plugin is attached to; the Activity comes and goes
 * on its own (see [AmuleEnginePlugin]), and what needs it without having it answers with an
 * error or does nothing. The service does not depend on it: with the screen off, and without Dart,
 * everything keeps working.
 */
internal class EngineBridge(
    context: Context,
    private val messenger: BinaryMessenger,
) : EngineHostApi {
    private val context = context.applicationContext

    /** The current Activity; null between a detach and the reattach (rotation, closing). */
    var activity: Activity? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val background = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "engine-bridge").apply { isDaemon = true }
    }

    // Separate: a comparison takes tens of seconds, and the password cannot wait for it or
    // the login times out.
    private val comparisons = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "engine-bridge-compare").apply { isDaemon = true }
    }

    // These are separate too: a slow MediaStore query must not keep the password waiting.
    private val exports = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "engine-bridge-exports").apply { isDaemon = true }
    }
    private val events = EngineEvents(messenger)
    private var lastNotifications: NotificationState? = null

    // The state is computed inside the `post`: old queued messages must not deliver an
    // outdated value, nor arrive out of order.
    private val stateListener: () -> Unit = {
        mainHandler.post { events.onEngineStateChanged(getEngineState()) {} }
    }
    private val exportsListener: () -> Unit = {
        mainHandler.post { events.onExportsChanged(nativeExports()) {} }
    }

    // The state is read from the provider, so off the main thread; it is delivered on the main thread.
    private val saveFolderListener: () -> Unit = {
        try {
            exports.execute {
                val folder = runCatching { nativeSaveFolder() }.getOrNull()
                if (folder != null) mainHandler.post { events.onSaveFolderChanged(folder) {} }
            }
        } catch (_: RejectedExecutionException) {
            // Bridge already detached: no Dart to tell.
        }
    }

    // The state is computed inside the `post`, like the engine's.
    private val lanSharingListener: () -> Unit = {
        mainHandler.post { events.onLanSharingChanged(getLanSharing()) {} }
    }

    // The clients are read from the file, so off the main thread; they are delivered on the main thread.
    // The listener set is the state's, which changes often: the list goes out only if it
    // changed. Always read and compared on the same thread ([exports]).
    private var lastLanClients: List<LanClientRecord>? = null
    private val lanClientsListener: () -> Unit = {
        try {
            exports.execute {
                val clients = runCatching { AmuleLanSharing.clientList(context) }.getOrNull()
                if (clients != null && clients != lastLanClients) {
                    lastLanClients = clients
                    val native = clients.map(::nativeLanClient)
                    mainHandler.post { events.onLanClientsChanged(native) {} }
                }
            }
        } catch (_: RejectedExecutionException) {
        }
    }

    // Like the clients: the list goes out only if it changed, always compared on [exports].
    private var lastLanPlaybacks: List<LanPlaybackView>? = null
    private val lanPlaybacksListener: () -> Unit = {
        try {
            exports.execute {
                val playbacks = runCatching { AmuleLanSharing.playbacks(context) }.getOrNull()
                if (playbacks != null && playbacks != lastLanPlaybacks) {
                    lastLanPlaybacks = playbacks
                    val native = playbacks.map(::nativeLanPlayback)
                    mainHandler.post { events.onLanPlaybacksChanged(native) {} }
                }
            }
        } catch (_: RejectedExecutionException) {
        }
    }

    /** Whoever is waiting for the folder choice; null if the picker was not opened from here. */
    private var pendingFolderChoice: ((Result<NativeSaveFolder>) -> Unit)? = null

    fun attach() {
        EngineHostApi.setUp(messenger, this)
        AmuleDaemonRunner.stateListeners.add(stateListener)
        AmuleExportRegistry.listeners.add(exportsListener)
        AmuleSaveFolder.listeners.add(saveFolderListener)
        AmuleLanSharing.listeners.add(lanSharingListener)
        AmuleLanSharing.listeners.add(lanClientsListener)
        AmuleLanSharing.listeners.add(lanPlaybacksListener)
    }

    fun detach() {
        EngineHostApi.setUp(messenger, null)
        // Only ours: the other attached Flutter engines keep listening.
        AmuleDaemonRunner.stateListeners.remove(stateListener)
        AmuleExportRegistry.listeners.remove(exportsListener)
        AmuleSaveFolder.listeners.remove(saveFolderListener)
        AmuleLanSharing.listeners.remove(lanSharingListener)
        AmuleLanSharing.listeners.remove(lanClientsListener)
        AmuleLanSharing.listeners.remove(lanPlaybacksListener)
        background.shutdown()
        comparisons.shutdown()
        exports.shutdown()
    }

    override fun configure(config: NativeEngineConfig) {
        val engineConfig = EngineConfig(
            apiPort = config.apiPort.toInt(),
            ecPort = config.ecPort.toInt(),
            tcpPort = config.tcpPort.toInt(),
            udpPort = config.udpPort.toInt(),
            wifiOnlyDefault = config.wifiOnlyDefault,
            portMappingDescription = config.portMappingDescription,
            serverMetUrls = config.serverMetUrls,
            nodesDatUrls = config.nodesDatUrls,
            exportFolderName = config.exportFolderName,
            autoStartOnResume = config.autoStartOnResume,
            lanShare = config.lanShare?.let {
                LanShareConfig(
                    port = it.port.toInt(),
                    serviceType = it.serviceType,
                    streamUploadCapKibps = it.streamUploadCapKibps.toInt(),
                )
            },
        )
        AmuleEngineConfigStore.save(context, engineConfig)
        // A new configuration may turn sharing on or off, or change its port.
        AmuleLanSharing.refresh()
        // At the app's first start the return to the foreground has already passed without a
        // configuration: this is where the engine starts. Afterwards, repeating it is harmless.
        if (engineConfig.autoStartOnResume) AmuleForegroundService.startOnResume(context)
    }

    override fun getApiPassword(callback: (Result<String>) -> Unit) {
        background.execute {
            val result = runCatching { AmuleSecretStore.loadOrCreate(context).apiPassword }
            mainHandler.post { callback(result) }
        }
    }

    override fun getEngineState(): NativeEngineState {
        val failure = AmuleDaemonRunner.currentFailure()
        return NativeEngineState(
            phase = when (AmuleDaemonRunner.currentPhase()) {
                EnginePhase.STOPPED -> NativeEnginePhase.STOPPED
                EnginePhase.STARTING -> NativeEnginePhase.STARTING
                EnginePhase.RUNNING -> NativeEnginePhase.RUNNING
                EnginePhase.WAITING_FOR_WIFI -> NativeEnginePhase.WAITING_FOR_WIFI
                EnginePhase.FAILED -> NativeEnginePhase.FAILED
            },
            failure = when (failure) {
                null -> NativeEngineFailure.NONE
                EngineFailure.MISSING_BINARIES -> NativeEngineFailure.MISSING_BINARIES
                EngineFailure.GAVE_UP -> NativeEngineFailure.GAVE_UP
                EngineFailure.STORAGE_UNAVAILABLE -> NativeEngineFailure.STORAGE_UNAVAILABLE
                EngineFailure.SERVICE_REFUSED -> NativeEngineFailure.SERVICE_REFUSED
            },
            wifiOnly = AmuleDaemonRunner.isWifiOnly(context),
            onMeteredWifi = AmuleDaemonRunner.isOnMeteredWifi,
            notifications = when (notificationState()) {
                NotificationState.GRANTED -> NativeNotificationState.GRANTED
                NotificationState.CAN_ASK -> NativeNotificationState.CAN_ASK
                NotificationState.DENIED -> NativeNotificationState.DENIED
            },
            // A failed engine is restarted by the service: «Riavvia» works.
            restartable = true,
            // The foreground service keeps the engine running whatever the
            // app does: there is no switch to offer.
            backgroundKeepAliveAvailable = false,
            backgroundKeepAlive = false,
        )
    }

    // The ledger is read from disk: on the main thread it blocked the first frame.
    override fun getExports(callback: (Result<List<NativeFileExport>>) -> Unit) {
        exports.execute {
            val result = runCatching {
                AmuleDaemonRunner.amuleDir(context)?.let(AmuleExportRegistry::load)
                nativeExports()
            }
            mainHandler.post { callback(result) }
        }
    }

    override fun startEngine() {
        AmuleForegroundService.start(context)
    }

    override fun stopEngine() {
        AmuleForegroundService.stop(context)
    }

    override fun setWifiOnly(wifiOnly: Boolean) {
        AmuleDaemonRunner.setWifiOnly(context, wifiOnly)
    }

    // Not available here (`backgroundKeepAliveAvailable` false): nothing to keep.
    override fun setBackgroundKeepAlive(enabled: Boolean) {}

    private fun incomingFile(fileName: String): File? =
        AmuleDaemonRunner.amuleDir(context)?.let { File(File(it, "Incoming"), fileName) }

    // The MediaStore query and opening the descriptor go off the main thread;
    // startActivity and the answer to Dart stay on the main thread, where Android and Pigeon want them.
    override fun openExport(fileName: String, sizeBytes: Long, callback: (Result<NativeOpenResult>) -> Unit) {
        exports.execute {
            val prepared = runCatching { prepareOpen(fileName, sizeBytes) }
            mainHandler.post {
                callback(
                    prepared.map { step ->
                        when (step) {
                            is OpenStep.Done -> step.result
                            is OpenStep.Launch -> launchViewer(step.intent)
                        }
                    },
                )
            }
        }
    }

    // Without an Activity the viewer would start outside the app's task: answer as for a file
    // no app can open, and whoever tapped tries again with the app in front.
    private fun launchViewer(intent: Intent): NativeOpenResult = try {
        val current = activity ?: return NativeOpenResult.NO_APP
        current.startActivity(intent)
        NativeOpenResult.OPENED
    } catch (_: ActivityNotFoundException) {
        NativeOpenResult.NO_APP
    }

    /** The slow part of [openExport]: the Intent to launch, or the outcome if there is nothing to open. */
    private fun prepareOpen(fileName: String, sizeBytes: Long): OpenStep {
        val original = incomingFile(fileName)?.takeIf { it.isFile && it.length() == sizeBytes }
        val entry = (original?.let(AmuleExportRegistry::entryForFile))
            ?: AmuleExportRegistry.lastEntryFor(fileName, sizeBytes)
            ?: return OpenStep.Done(NativeOpenResult.MISSING)
        if (!canOpenFile(entry.name, entry.mimeType)) return OpenStep.Done(NativeOpenResult.NOT_ALLOWED)
        val state = AmuleMediaStore.liveCopy(context, entry)
        val openUri = when (val action = openExportAction(state, entry.uri, originalPresent = original != null)) {
            OpenExportAction.Recopy -> {
                AmuleDaemonRunner.amuleDir(context)?.let { AmuleExportRegistry.drop(it, entry) }
                return OpenStep.Done(NativeOpenResult.RECOPYING)
            }
            OpenExportAction.Missing -> return OpenStep.Done(NativeOpenResult.MISSING)
            is OpenExportAction.Open -> action.uri
        }
        val mimeType = entry.mimeType ?: mimeTypeFor(entry.name, MimeTypeMap.getSingleton()::getMimeTypeFromExtension)
        return OpenStep.Launch(AmuleMediaStore.viewIntent(openUri, mimeType))
    }

    private sealed interface OpenStep {
        class Done(val result: NativeOpenResult) : OpenStep
        class Launch(val intent: Intent) : OpenStep
    }

    // Android's copy lives in MediaStore or a chosen tree, not a folder the app can show: the button
    // is not drawn here (the copies are not in place), and the answer says so if it ever is.
    override fun showExportInFolder(fileName: String, sizeBytes: Long, callback: (Result<NativeOpenResult>) -> Unit) {
        callback(Result.success(NativeOpenResult.NOT_ALLOWED))
    }

    override fun confirmExported(fileName: String, sizeBytes: Long, callback: (Result<NativeExportCheck>) -> Unit) {
        comparisons.execute {
            val result = runCatching { checkExport(fileName, sizeBytes) }
            mainHandler.post { callback(result) }
        }
    }

    /**
     * The last step before deleting the only original. The bytes are always compared,
     * even if it takes long: a ledger row may have adopted someone else's file with
     * the same name and the same size, and the mistake could not be undone.
     */
    private fun checkExport(fileName: String, sizeBytes: Long): NativeExportCheck {
        val amuleDir = AmuleDaemonRunner.amuleDir(context) ?: return check(NativeExportCheckStatus.UNVERIFIABLE)
        val original = File(File(amuleDir, "Incoming"), fileName)
        val originalMatches = original.isFile && original.length() == sizeBytes
        val ownEntry = if (originalMatches) AmuleExportRegistry.entryForFile(original) else null
        val start = exportCheckStart(
            originalMatches = originalMatches,
            ownEntry = ownEntry,
            hasEntryWithSameName = AmuleExportRegistry.lastEntryFor(fileName, sizeBytes) != null,
        )
        val entry = when (start) {
            ExportCheckStart.ContentDiffers -> return check(NativeExportCheckStatus.CONTENT_DIFFERS)
            ExportCheckStart.Unverifiable -> return check(NativeExportCheckStatus.UNVERIFIABLE)
            is ExportCheckStart.Compare -> start.entry
        }
        val before = AmuleMediaStore.liveCopy(context, entry)
        val comparison = if (before == LiveCopyState.LIVE) {
            AmuleMediaStore.compareContent(context, Uri.parse(entry.uri), original)
        } else {
            null
        }
        val after = if (comparison == ContentComparison.IDENTICAL) AmuleMediaStore.liveCopy(context, entry) else null
        val verdict = exportVerdict(before, comparison, after)
        if (verdict.dropsLedgerRow) AmuleExportRegistry.drop(amuleDir, entry)
        return when (verdict) {
            ExportVerdict.CONFIRMED -> NativeExportCheck(
                NativeExportCheckStatus.CONFIRMED,
                File(amuleDir, "Incoming").absolutePath,
            )
            ExportVerdict.COPY_MISSING -> check(NativeExportCheckStatus.COPY_MISSING)
            ExportVerdict.CONTENT_DIFFERS -> check(NativeExportCheckStatus.CONTENT_DIFFERS)
            ExportVerdict.UNVERIFIABLE -> check(NativeExportCheckStatus.UNVERIFIABLE)
        }
    }

    private fun check(status: NativeExportCheckStatus) = NativeExportCheck(status)

    override fun getSaveFolder(callback: (Result<NativeSaveFolder>) -> Unit) {
        exports.execute {
            val result = runCatching { nativeSaveFolder() }
            mainHandler.post { callback(result) }
        }
    }

    override fun chooseSaveFolder(callback: (Result<NativeSaveFolder>) -> Unit) {
        // A second tap with the picker already open does not open another one.
        if (pendingFolderChoice != null) return getSaveFolder(callback)
        val current = activity
            ?: return callback(Result.failure(IllegalStateException("No Activity for the picker")))
        pendingFolderChoice = callback
        try {
            current.startActivityForResult(AmuleSaveFolder.pickIntent(), SAVE_FOLDER_REQUEST)
        } catch (e: ActivityNotFoundException) {
            pendingFolderChoice = null
            callback(Result.failure(e))
        }
    }

    /**
     * The choice is applied even with nobody waiting for it: an Activity recreated while the
     * picker was open receives the result here, and Dart learns it from the event.
     *
     * @return false if the result was not the picker's.
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != SAVE_FOLDER_REQUEST) return false
        val callback = pendingFolderChoice
        pendingFolderChoice = null
        val tree = data?.data?.takeIf { resultCode == Activity.RESULT_OK }
        exports.execute {
            val result = runCatching {
                if (tree != null) AmuleSaveFolder.choose(context, tree)
                nativeSaveFolder()
            }
            mainHandler.post { callback?.invoke(result) }
        }
        return true
    }

    override fun resetSaveFolder(callback: (Result<NativeSaveFolder>) -> Unit) {
        exports.execute {
            val result = runCatching {
                AmuleSaveFolder.reset(context)
                nativeSaveFolder()
            }
            mainHandler.post { callback(result) }
        }
    }

    private fun nativeSaveFolder(): NativeSaveFolder {
        val state = AmuleSaveFolder.state(context)
        return NativeSaveFolder(
            kind = when (state.kind) {
                ExportDestinationKind.DOWNLOADS -> NativeSaveFolderKind.DOWNLOADS
                ExportDestinationKind.CHOSEN -> NativeSaveFolderKind.CHOSEN
                ExportDestinationKind.CHOSEN_UNAVAILABLE -> NativeSaveFolderKind.UNAVAILABLE
            },
            name = state.name,
        )
    }

    override fun requestNotificationPermission() {
        if (notificationState() != NotificationState.CAN_ASK) return
        val current = activity ?: return
        AmuleDaemonRunner.markNotificationsAsked(context)
        ActivityCompat.requestPermissions(
            current,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST,
        )
    }

    override fun declineNotificationPermission() {
        AmuleDaemonRunner.markNotificationsAsked(context)
        AmuleDaemonRunner.publishState()
    }

    override fun openNotificationSettings() {
        activity?.startActivity(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName),
        )
    }

    /** From the dialog or the system settings: an answer nobody tells us about. */
    fun onNotificationsMaybeChanged() {
        val current = notificationState()
        if (current == lastNotifications) return
        val wasKnown = lastNotifications != null
        lastNotifications = current
        if (wasKnown && current == NotificationState.GRANTED) {
            AmuleForegroundService.onNotificationsGranted?.invoke()
        }
        AmuleDaemonRunner.publishState()
    }

    private fun notificationState(): NotificationState {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return notificationStateOf(
            enabled = manager.areNotificationsEnabled(),
            canPrompt = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU,
            alreadyAsked = AmuleDaemonRunner.notificationsAsked(context),
        )
    }

    private fun nativeExports(): List<NativeFileExport> = AmuleExportRegistry.views().map {
        NativeFileExport(
            fileName = it.name,
            sizeBytes = it.sizeBytes,
            phase = when (it.phase) {
                ExportPhase.PENDING -> NativeExportPhase.PENDING
                ExportPhase.EXPORTED -> NativeExportPhase.EXPORTED
                ExportPhase.FAILED_NO_SPACE -> NativeExportPhase.FAILED_NO_SPACE
                ExportPhase.FAILED -> NativeExportPhase.FAILED
            },
            canOpen = it.canOpen,
        )
    }

    override fun getLanSharing(): NativeLanSharing {
        val view = AmuleLanSharing.view(context)
        return NativeLanSharing(
            available = view.available,
            enabled = view.enabled,
            listening = view.listening,
            reason = when (view.reason) {
                null -> NativeLanReason.NONE
                LanPauseReason.OFF -> NativeLanReason.OFF
                LanPauseReason.SERVICE_STOPPED -> NativeLanReason.SERVICE_STOPPED
                LanPauseReason.NO_WIFI -> NativeLanReason.NO_WIFI
                LanPauseReason.NO_IPV4 -> NativeLanReason.NO_IPV4
                LanPauseReason.UNKNOWN_NETWORK -> NativeLanReason.UNKNOWN_NETWORK
                LanPauseReason.BIND_FAILED -> NativeLanReason.BIND_FAILED
            },
            wifiPrefix = view.wifiPrefix,
            onKnownNetwork = view.onKnownNetwork,
            port = view.port?.toLong(),
            uploadLowered = view.uploadLowered,
        )
    }

    override fun getLanClients(callback: (Result<List<NativeLanClient>>) -> Unit) {
        exports.execute {
            val result = runCatching { nativeLanClients() }
            mainHandler.post { callback(result) }
        }
    }

    override fun setLanSharing(enabled: Boolean) {
        AmuleLanSharing.setWanted(context, enabled)
    }

    override fun revokeLanClient(id: String, callback: (Result<Unit>) -> Unit) {
        exports.execute {
            val result = runCatching { AmuleLanSharing.revoke(id) }
            mainHandler.post { callback(result) }
        }
    }

    override fun cancelPairing() {
        AmuleLanSharing.cancelPairing()
    }

    override fun beginPairing(
        host: String,
        port: Long,
        secret: String,
        name: String,
        callback: (Result<NativePairingOutcome>) -> Unit,
    ) {
        val portNumber = port.takeIf { it in 1L..65535L }?.toInt()
            ?: return callback(Result.failure(IllegalArgumentException("Invalid port")))
        try {
            AmuleLanSharing.beginPairing(context, host, portNumber, secret, name) { outcome ->
                mainHandler.post { callback(Result.success(nativePairingOutcome(outcome))) }
            }
        } catch (e: IllegalArgumentException) {
            callback(Result.failure(e))
        }
    }

    // The system camera reads the QR and hands the link to the app: no library and no
    // CAMERA permission. startActivity needs no <queries>, and a missing app arrives as an exception.
    override fun openCamera(): NativeCameraResult = try {
        val current = activity ?: return NativeCameraResult.NO_APP
        current.startActivity(Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA))
        NativeCameraResult.OPENED
    } catch (_: ActivityNotFoundException) {
        NativeCameraResult.NO_APP
    }

    override fun getLanPlaybacks(): List<NativeLanPlayback> =
        AmuleLanSharing.playbacks(context).map(::nativeLanPlayback)

    override fun stopLanPlayback(clientId: String) {
        AmuleLanSharing.stopPlayback(clientId)
    }

    // The TLS front is iOS's (a Dart server behind it): here the server is native, above.
    override fun hasLanFront(): Boolean = false

    override fun prepareLanFront(callback: (Result<NativeLanFrontInfo?>) -> Unit) {
        callback(Result.success(null))
    }

    override fun getLanFrontFacts(): NativeLanFrontFacts =
        NativeLanFrontFacts(held = false, wifiUp = false, dnsServers = emptyList())

    override fun openLanFront(
        address: String,
        port: Long,
        serviceType: String,
        relayPort: Long,
        relaySecret: String,
        advertise: Boolean,
        callback: (Result<NativeLanFrontOpen>) -> Unit,
    ) {
        callback(Result.success(NativeLanFrontOpen.BIND_FAILED))
    }

    override fun closeLanFront() = Unit

    override fun setLanStreaming(streaming: Boolean) = Unit

    private fun nativeLanPlayback(playback: LanPlaybackView) =
        NativeLanPlayback(clientId = playback.clientId, clientName = playback.clientName, fileName = playback.fileName)

    private fun nativePairingOutcome(outcome: PairingOutcome): NativePairingOutcome = when (outcome) {
        PairingOutcome.PAIRED -> NativePairingOutcome.PAIRED
        PairingOutcome.UNAVAILABLE -> NativePairingOutcome.UNAVAILABLE
        PairingOutcome.SHARING_OFF -> NativePairingOutcome.SHARING_OFF
        PairingOutcome.SERVICE_STOPPED -> NativePairingOutcome.SERVICE_STOPPED
        PairingOutcome.BIND_FAILED -> NativePairingOutcome.BIND_FAILED
        PairingOutcome.NO_WIFI -> NativePairingOutcome.NO_WIFI
        PairingOutcome.NO_IPV4 -> NativePairingOutcome.NO_IPV4
        PairingOutcome.NOT_SAME_NETWORK -> NativePairingOutcome.NOT_SAME_NETWORK
        PairingOutcome.ANNOUNCE_FAILED -> NativePairingOutcome.ANNOUNCE_FAILED
        PairingOutcome.EXPIRED -> NativePairingOutcome.EXPIRED
        PairingOutcome.CANCELLED -> NativePairingOutcome.CANCELLED
    }

    private fun nativeLanClients(): List<NativeLanClient> = AmuleLanSharing.clientList(context).map(::nativeLanClient)

    private fun nativeLanClient(client: LanClientRecord) =
        NativeLanClient(id = client.id, name = client.name, pairedAtMs = client.pairedAtMs)

    companion object {
        // The plugin's request codes: the Activity sees them pass along with the app's and
        // the other plugins', and each recognises only its own. Arbitrary values, far from the
        // small numbers an app usually picks.
        const val NOTIFICATION_PERMISSION_REQUEST = 0x4A11
        const val SAVE_FOLDER_REQUEST = 0x4A12
    }
}
