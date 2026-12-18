package amule.engine

import android.content.Context
import android.content.pm.ApplicationInfo
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.Process as AndroidProcess
import android.os.SystemClock
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicInteger

internal fun Context.isDebuggable(): Boolean =
    applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0

/**
 * Starts and supervises `libamuled.so` (which in turn launches `libamuleapi.so`
 * on the loopback, on the [EngineConfig] port) using the application's private folders.
 *
 * If `server.met` or `nodes.dat` is missing it downloads them from trusted HTTPS endpoints
 * (validating the binary header), with the APK's assets as the offline fallback.
 *
 * Every start and stop goes through [lifecycle], a single thread: it is the lock. A
 * stop request queues behind a start in progress, which checks [shouldKeepRunning]
 * right before launching the process; so no wait for the network or for SIGTERM can
 * block the main thread or overlap another one.
 */
object AmuleDaemonRunner {
    private const val TAG = "AmuleDaemonRunner"
    // The loopback, not configurable: amuleapi must never listen on a network interface.
    private const val API_HOST = "127.0.0.1"
    private const val BOOTSTRAP_DOWNLOAD_DEADLINE_MS = 20_000L
    private const val ADMIN_PASSWORD_TIMEOUT_SECONDS = 15L

    // On SIGTERM amuled saves credits, queues and the routing table before exiting: too
    // little time means losing them. Never send a second SIGTERM while waiting: the
    // first resets SIG_DFL and the second would kill it on the spot.
    private const val GRACEFUL_EXIT_TIMEOUT_MS = 15_000L
    private const val FORCED_EXIT_TIMEOUT_MS = 2_000L
    private const val SIGTERM = 15

    // A starting amuled stays LowID if the port is not open when it introduces itself to
    // the server, and with Autoconnect=1 it does so at once. Past this budget it starts anyway:
    // the mapping goes on in the queue, and amuled benefits from it only at its next check.
    private const val PORT_MAPPING_BUDGET_MS = 8_000L

    private const val PREFS_NAME = "amule_engine"
    private const val PREF_BASE_DIR = "base_dir"

    // Stable key string: changing it turns the Wi-Fi-only switch back on for whoever turned it off.
    private const val PREF_WIFI_ONLY = "wifi_only"
    private const val PREF_NOTIFICATIONS_ASKED = "notifications_asked"

    // Stable key strings: changing them sends the copies back to the copies folder in Download for whoever had
    // chosen a folder, and the permission on that one stays taken for nothing.
    private const val PREF_SAVE_FOLDER_URI = "save_folder_tree_uri"
    private const val PREF_SAVE_FOLDER_NAME = "save_folder_name"
    private const val PREF_STOPPED_BY_USER = "stopped_by_user"
    private const val PREF_ENGINE_WANTED = "engine_wanted"

    private val lifecycle = Executors.newSingleThreadScheduledExecutor { runnable ->
        Thread(runnable, "amule-daemon-lifecycle").apply { isDaemon = true }
    }

    @Volatile
    private var daemonProcess: Process? = null

    // False until someone asks for a start: a network callback arriving from a
    // service just recreated for a stop must not restart the daemon.
    @Volatile
    private var shouldKeepRunning: Boolean = false

    private val consecutiveFailures = AtomicInteger(0)

    // Wi-Fi only, on a metered network. Distinct from shouldKeepRunning, which stays true:
    // the engine is still wanted, and must resume on its own when the network changes.
    @Volatile
    private var suspendedForNetwork: Boolean = false

    private val timers by lazy { Handler(Looper.getMainLooper()) }
    private var pendingSuspend: Runnable? = null

    @Volatile
    private var onMeteredWifi: Boolean = false

    @Volatile
    private var failure: EngineFailure? = null

    @Volatile
    private var storageProblem: Boolean = false

    /** Called when retrying stops: nobody will keep the daemon up any more. */
    @Volatile
    var onGaveUp: (() -> Unit)? = null

    /** Called from any thread on every state change: the state is read back. */
    internal val stateListeners = ListenerSet()

    /** The suspension changed: the service is the one holding the lock and the notification. */
    @Volatile
    var onSuspensionChanged: (() -> Unit)? = null

    val isWanted: Boolean get() = shouldKeepRunning

    val isSuspended: Boolean get() = suspendedForNetwork

    val isOnMeteredWifi: Boolean get() = onMeteredWifi

    fun isStoppedByUser(context: Context): Boolean =
        prefs(context).getBoolean(PREF_STOPPED_BY_USER, false)

    /**
     * The engine was wanted last time: asked for, and then not stopped, given up or refused. A
     * sticky restart reads it, arriving in a new process where [isWanted] is always false
     * (see [decideStartCommand]).
     */
    fun wasEngineWanted(context: Context): Boolean =
        prefs(context).getBoolean(PREF_ENGINE_WANTED, false)

    private fun noteEngineWanted(context: Context, wanted: Boolean) {
        prefs(context).edit().putBoolean(PREF_ENGINE_WANTED, wanted).commit()
    }

    /** Every "may I touch the network?" check: never during the suspension. */
    val canRun: Boolean get() = shouldKeepRunning && !suspendedForNetwork

    internal fun currentPhase(): EnginePhase = enginePhaseOf(
        wanted = shouldKeepRunning,
        alive = daemonProcess?.isAlive == true,
        suspended = suspendedForNetwork,
        failure = failure,
    )

    internal fun currentFailure(): EngineFailure? = failure

    // Without a configuration the engine does not start anyway: Wi-Fi only is the prudent
    // choice for the state shown meanwhile.
    fun isWifiOnly(context: Context): Boolean =
        prefs(context).getBoolean(PREF_WIFI_ONLY, AmuleEngineConfigStore.load(context)?.wifiOnlyDefault ?: true)

    fun setWifiOnly(context: Context, wifiOnly: Boolean) {
        prefs(context).edit().putBoolean(PREF_WIFI_ONLY, wifiOnly).commit()
        applyNetwork(context, currentNetwork(context), userToggled = true)
        publishState()
    }

    fun notificationsAsked(context: Context): Boolean =
        prefs(context).getBoolean(PREF_NOTIFICATIONS_ASKED, false)

    fun markNotificationsAsked(context: Context) {
        prefs(context).edit().putBoolean(PREF_NOTIFICATIONS_ASKED, true).apply()
    }

    /** The URI of the tree chosen for the copies and its readable name; null without a choice. */
    fun chosenSaveFolder(context: Context): Pair<String, String?>? {
        val prefs = prefs(context)
        val uri = prefs.getString(PREF_SAVE_FOLDER_URI, null) ?: return null
        return uri to prefs.getString(PREF_SAVE_FOLDER_NAME, null)
    }

    /** null removes the choice: back to the copies folder in Download. */
    fun setChosenSaveFolder(context: Context, treeUri: String?, name: String?) {
        prefs(context).edit()
            .putString(PREF_SAVE_FOLDER_URI, treeUri)
            .putString(PREF_SAVE_FOLDER_NAME, name)
            .commit()
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    /** The default network right now; null if there is none. */
    internal fun currentNetwork(context: Context): NetworkFacts? {
        val connectivity = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return null
        val network = connectivity.activeNetwork ?: return null
        return connectivity.getNetworkCapabilities(network)?.let(::networkFactsOf)
    }

    internal fun networkFactsOf(capabilities: NetworkCapabilities) = NetworkFacts(
        unmetered = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED),
        wifi = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI),
    )

    /**
     * Every fact about the network goes through here. It does not block: stopping the daemon
     * takes seconds, and this is reached from the network callbacks' thread and the main thread too.
     */
    @Synchronized
    internal fun applyNetwork(context: Context, facts: NetworkFacts?, userToggled: Boolean = false) {
        val appContext = context.applicationContext
        val meteredWifi = facts != null && facts.wifi && !facts.unmetered
        val meteredWifiChanged = meteredWifi != onMeteredWifi
        onMeteredWifi = meteredWifi
        when (
            decideNetworkAction(
                isWifiOnly(appContext),
                facts?.unmetered,
                suspendedForNetwork,
                engineAlive = daemonProcess?.isAlive == true,
                suspendPending = pendingSuspend != null,
                userToggled = userToggled,
            )
        ) {
            NetworkAction.NONE -> Unit
            NetworkAction.SUSPEND_LATER -> {
                val expiry = Runnable { onSuspendGraceOver(appContext) }
                pendingSuspend = expiry
                timers.postDelayed(expiry, SUSPEND_GRACE_MS)
            }
            NetworkAction.CANCEL_PENDING -> cancelPendingSuspend()
            NetworkAction.SUSPEND_NOW -> suspendNow(appContext)
            NetworkAction.RESUME -> {
                Log.i(TAG, "Suitable network or Wi-Fi only off: resuming")
                cancelPendingSuspend()
                suspendedForNetwork = false
                // Stopping for the network is not failing: the crash count starts again from zero.
                consecutiveFailures.set(0)
                if (shouldKeepRunning) enqueueStart(appContext, delayMs = 0L)
                onSuspensionChanged?.invoke()
                publishState()
            }
        }
        // Not on every call: onCapabilitiesChanged also fires when the signal strength varies.
        if (meteredWifiChanged) {
            onSuspensionChanged?.invoke()
            publishState()
        }
    }

    private fun cancelPendingSuspend() {
        pendingSuspend?.let(timers::removeCallbacks)
        pendingSuspend = null
    }

    // The wait is over: decide again on the network as it is now, not as it was then.
    @Synchronized
    private fun onSuspendGraceOver(appContext: Context) {
        pendingSuspend = null
        val action = decideNetworkAction(
            isWifiOnly(appContext),
            currentNetwork(appContext)?.unmetered,
            suspendedForNetwork,
        )
        if (action == NetworkAction.SUSPEND_NOW) suspendNow(appContext)
    }

    private fun suspendNow(appContext: Context) {
        Log.i(TAG, "Metered network with Wi-Fi only on: stopping amuled")
        cancelPendingSuspend()
        suspendedForNetwork = true
        AmulePortMapper.forgetNetwork()
        // Not awaited: this is reached from the main thread too, and the service stays up. On the
        // mapping's own queue, the resume's mapping comes after the removal.
        if (removesPortMappings(EngineExit.NETWORK_SUSPENSION, shouldKeepRunning)) {
            AmulePortMapper.submitMappingRemoval()
        }
        lifecycle.submit {
            // The network may be back already: no point stopping just to start again.
            if (suspendedForNetwork) stopProcessAndResiduals(appContext)
        }
        onSuspensionChanged?.invoke()
        publishState()
    }

    /** An explicit start request: it also rearms exhausted respawn attempts. */
    fun ensureStarted(context: Context) {
        noteEngineWanted(context, true)
        shouldKeepRunning = true
        failure = null
        storageProblem = false
        consecutiveFailures.set(0)
        publishState()
        enqueueStart(context.applicationContext, delayMs = 0L)
    }

    /** The start was requested and the service has not arrived yet. */
    fun noteStartRequested(context: Context) {
        noteEngineWanted(context, true)
        shouldKeepRunning = true
        failure = null
        publishState()
    }

    /** The restart action revokes the stop: it is the only way to do so. */
    fun clearUserStop(context: Context) {
        prefs(context).edit().putBoolean(PREF_STOPPED_BY_USER, false).commit()
    }

    /** The system did not let the service start: Dart must know. */
    fun reportServiceRefused(context: Context) {
        noteEngineWanted(context, false)
        shouldKeepRunning = false
        failure = EngineFailure.SERVICE_REFUSED
        publishState()
    }

    fun publishState() {
        stateListeners.notifyListeners()
    }

    /** For system events (network back): it never cancels a user's stop. */
    fun startIfWanted(context: Context) {
        if (canRun) {
            enqueueStart(context.applicationContext, delayMs = 0L)
        }
    }

    /**
     * To be called at once, on the main thread, before creating [stopDaemon]'s thread: the
     * flag is enough to make a start in progress give up, and keeping it out of [stopDaemon]
     * avoids cancelling a start request that arrived meanwhile.
     */
    fun requestStop(context: Context) {
        prefs(context).edit().putBoolean(PREF_STOPPED_BY_USER, true).commit()
        noteEngineWanted(context, false)
        shouldKeepRunning = false
        failure = null
        publishState()
    }

    /**
     * Blocking, for [GRACEFUL_EXIT_TIMEOUT_MS] and more: never from the main thread.
     * The process reference is cleared by its watcher, once the exit is confirmed.
     */
    fun stopDaemon(context: Context) {
        val appContext = context.applicationContext
        lifecycle.submit { stopProcessAndResiduals(appContext) }.get()
    }

    private fun stopProcessAndResiduals(appContext: Context) {
        try {
            daemonProcess?.takeIf { it.isAlive }?.let { process ->
                process.destroy()
                if (!process.waitFor(GRACEFUL_EXIT_TIMEOUT_MS, TimeUnit.MILLISECONDS)) {
                    Log.w(TAG, "amuled did not exit after SIGTERM: terminating it")
                }
            }
            reapResiduals(ourBinaries(appContext))
        } catch (e: Exception) {
            Log.e(TAG, "Error while stopping amuled: ${describeErrorForLog(e, appContext.isDebuggable())}")
        }
    }

    /**
     * amuled's data folder (Temp, Incoming and the exports ledger), fixed at the
     * first start. The configuration is in [configDir].
     * @return null if the storage chosen then is not available now.
     */
    @Synchronized
    internal fun amuleDir(context: Context): File? {
        val prefs = prefs(context)
        val persisted = prefs.getString(PREF_BASE_DIR, null)
        val internal = context.filesDir
        val external = context.getExternalFilesDir(null)
        val baseDirPath = resolveBaseDirPath(
            persistedPath = persisted,
            persistedAvailable = persisted != null && isStorageAvailable(File(persisted), internal),
            externalPath = external?.absolutePath,
            internalPath = internal.absolutePath,
            internalHasData = File(internal, "amule/Temp").exists(),
            externalHasData = external != null && File(external, "amule/Temp").exists(),
        ) ?: return null
        if (shouldPersistBaseDir(persisted, external?.absolutePath)) {
            prefs.edit().putString(PREF_BASE_DIR, baseDirPath).commit()
        }
        return File(baseDirPath, "amule")
    }

    /**
     * The configuration folder of amuled and amuleapi: always in internal storage,
     * because it holds the secrets. On Android 10 any app with legacy storage and
     * `READ_EXTERNAL_STORAGE` can read `getExternalFilesDir`: amule.conf with `ECPassword`,
     * `amuleapi-passwords` and the private key in `cryptkey.dat` cannot live there. For those
     * whose data is in internal storage it is the same as [amuleDir].
     */
    internal fun configDir(context: Context): File = File(context.filesDir, "amule")

    // A folder deleted by hand on a mounted volume is not missing storage:
    // start again from there. All that matters is that the volume is there.
    private fun isStorageAvailable(baseDir: File, internalDir: File): Boolean =
        baseDir == internalDir || Environment.getExternalStorageState(baseDir) == Environment.MEDIA_MOUNTED

    private fun enqueueStart(appContext: Context, delayMs: Long) {
        lifecycle.schedule(
            {
                try {
                    startIfNeeded(appContext)
                } catch (e: Exception) {
                    // Disk full on amule.conf and the like: it may resolve itself, like an exit.
                    Log.e(TAG, "Error while starting amuled: ${describeErrorForLog(e, appContext.isDebuggable())}")
                    applyRespawnPlan(appContext, uptimeMs = 0L)
                }
            },
            delayMs,
            TimeUnit.MILLISECONDS,
        )
    }

    private fun startIfNeeded(context: Context) {
        val nativeDir = File(context.applicationInfo.nativeLibraryDir)
        val amuledBin = File(nativeDir, "libamuled.so")
        val amuleapiBin = File(nativeDir, "libamuleapi.so")
        val resolvedAmuleDir = amuleDir(context)
        // The service does not start without one: here only for a start arriving by another path.
        val config = AmuleEngineConfigStore.load(context)
        if (config == null) {
            Log.e(TAG, "No engine configuration: amuled does not start")
            return
        }

        // Decided on whether the process is alive, not on amuleapi's port: an orphaned amuleapi
        // keeps it open after amuled dies, and the daemon never started again.
        when (
            decideStart(
                wanted = shouldKeepRunning,
                alive = daemonProcess?.isAlive == true,
                binariesPresent = amuledBin.exists() && amuleapiBin.exists(),
                storageAvailable = resolvedAmuleDir != null,
                suspended = suspendedForNetwork,
            )
        ) {
            StartDecision.SKIP -> return
            StartDecision.GIVE_UP -> {
                Log.e(
                    TAG,
                    "Native binaries not found in ${nativeDir.absolutePath}: " +
                        "the plugin's build packages them (fetchAmuleBinaries*)",
                )
                giveUp(context, EngineFailure.MISSING_BINARIES)
                return
            }
            StartDecision.RETRY_LATER -> {
                Log.e(TAG, "The storage chosen at the first start is not available: amuled does not start")
                storageProblem = true
                applyRespawnPlan(context, uptimeMs = 0L)
                return
            }
            StartDecision.PROCEED -> storageProblem = false
        }
        val amuleDir = checkNotNull(resolvedAmuleDir)
        amuleDir.mkdirs()
        val tempDir = File(amuleDir, "Temp").apply { mkdirs() }
        val incomingDir = File(amuleDir, "Incoming").apply { mkdirs() }

        // Before touching any file: a leftover amuled rewrites amule.conf
        // and nodes.dat when it exits, over what is prepared here.
        reapResiduals(ourBinaries(context))

        val configDir = configDir(context).apply { mkdirs() }

        prepareBootstrapFile(
            context,
            "amule_engine/server.met",
            File(configDir, "server.met"),
            SERVER_MET_MIN_BYTES,
            config.serverMetUrls,
            ::isValidServerMet,
        )
        prepareBootstrapFile(
            context,
            "amule_engine/nodes.dat",
            File(configDir, "nodes.dat"),
            NODES_DAT_MIN_BYTES,
            config.nodesDatUrls,
            ::isValidNodesDat,
        )

        // After reapResiduals: no live amuled will rewrite amule.conf with the previous
        // value, and no amuleapi reads the passwords while they change.
        val secrets = AmuleSecretStore.loadOrCreate(context)
        writeOrUpdateConfig(
            config = config,
            configDir = configDir,
            tempDir = tempDir,
            incomingDir = incomingDir,
            amuleapiBin = amuleapiBin,
            ecPasswordDigest = secrets.ecPasswordDigest,
        )

        ensureAdminPassword(context, secrets, configDir = configDir, amuleapiBin = amuleapiBin)

        val lockFile = File(configDir, "muleLock")
        if (lockFile.exists()) {
            lockFile.delete()
        }

        waitForPortMapping(context)

        // The waits above are long: the stop, or a metered network, may have
        // arrived meanwhile.
        if (!canRun) {
            return
        }

        Log.i(TAG, "Starting ${amuledBin.absolutePath} with config in ${configDir.absolutePath}")
        val builder = ProcessBuilder(
            amuledBin.absolutePath,
            "--config-dir=${configDir.absolutePath}",
            "--log-stdout",
        ).directory(configDir)
            .redirectErrorStream(true)

        builder.environment()["HOME"] = configDir.absolutePath

        val process = builder.start()
        daemonProcess = process
        publishState()
        val startedAt = SystemClock.elapsedRealtime()
        val debuggable = context.isDebuggable()

        // Reader and exit wait on two threads: the end of the pipe does not coincide
        // with amuled's death, and neither must depend on the other.
        Thread(
            { drainOutput(process, logToLogcat = debuggable) },
            "amuled-stdout",
        ).apply {
            isDaemon = true
            start()
        }
        Thread(
            { superviseExit(context, process, startedAt) },
            "amuled-watcher",
        ).apply {
            isDaemon = true
            start()
        }
    }

    /**
     * The pipe must be drained in any case, or amuled blocks on a full pipe. In
     * release it does not go to logcat: it holds file names and searches, and logcat
     * can be read by anyone with a cable and `adb`.
     */
    private fun drainOutput(process: Process, logToLogcat: Boolean) {
        try {
            BufferedReader(InputStreamReader(process.inputStream)).use { reader ->
                var line: String? = reader.readLine()
                while (line != null) {
                    if (logToLogcat) {
                        Log.i("amuled", line)
                    }
                    line = reader.readLine()
                }
            }
        } catch (_: IOException) {
            // The stream closes when the process exits: that is the normal end.
        }
    }

    private fun superviseExit(context: Context, process: Process, startedAt: Long) {
        val exitCode = process.waitFor()
        Log.w(TAG, "amuled exited with code $exitCode")
        if (daemonProcess === process) {
            daemonProcess = null
        }
        publishState()
        applyRespawnPlan(context, SystemClock.elapsedRealtime() - startedAt)
    }

    private fun applyRespawnPlan(context: Context, uptimeMs: Long) {
        when (val plan = planRespawn(shouldKeepRunning, consecutiveFailures.get(), uptimeMs, suspendedForNetwork)) {
            RespawnPlan.None -> Unit
            is RespawnPlan.GiveUp -> {
                Log.e(TAG, "amuled keeps failing (${plan.failures} times in a row): no longer restarting it")
                giveUp(context, if (storageProblem) EngineFailure.STORAGE_UNAVAILABLE else EngineFailure.GAVE_UP)
            }
            is RespawnPlan.RetryAfter -> {
                consecutiveFailures.set(plan.failures)
                Log.i(TAG, "Restarting amuled in ${plan.delayMs} ms (failure no. ${plan.failures})")
                enqueueStart(context, plan.delayMs)
            }
        }
    }

    private fun giveUp(context: Context, reason: EngineFailure) {
        noteEngineWanted(context, false)
        shouldKeepRunning = false
        failure = reason
        publishState()
        onGaveUp?.invoke()
    }

    private fun ourBinaries(context: Context): Set<String> {
        val nativeDir = File(context.applicationInfo.nativeLibraryDir)
        return setOf("libamuled.so", "libamuleapi.so")
            .flatMap { name -> File(nativeDir, name).let { listOf(it.absolutePath, it.canonicalPath) } }
            .toSet()
    }

    private fun findResidualPids(binaries: Set<String>): List<Int> =
        File("/proc").listFiles().orEmpty().mapNotNull { entry ->
            val pid = entry.name.toIntOrNull() ?: return@mapNotNull null
            val exePath = try {
                File(entry, "exe").canonicalPath
            } catch (_: IOException) {
                null
            }
            val argv0 = try {
                parseCmdlineArgv0(File(entry, "cmdline").readBytes())
            } catch (_: IOException) {
                null
            }
            pid.takeIf { isOurDaemonProcess(exePath, argv0, binaries) }
        }

    /** Find, terminate and verify: a leftover holds the ports and `muleLock`. */
    private fun reapResiduals(binaries: Set<String>) {
        val residuals = findResidualPids(binaries)
        if (residuals.isEmpty()) {
            return
        }
        Log.w(TAG, "Leftover amule processes: $residuals")
        residuals.forEach { AndroidProcess.sendSignal(it, SIGTERM) }
        var left = waitUntilGone(binaries, GRACEFUL_EXIT_TIMEOUT_MS)
        if (left.isNotEmpty()) {
            left.forEach { AndroidProcess.sendSignal(it, AndroidProcess.SIGNAL_KILL) }
            left = waitUntilGone(binaries, FORCED_EXIT_TIMEOUT_MS)
        }
        if (left.isNotEmpty()) {
            Log.e(TAG, "Leftover amule processes still alive after SIGKILL: $left")
        }
    }

    private fun waitUntilGone(binaries: Set<String>, timeoutMs: Long): List<Int> {
        val deadline = SystemClock.elapsedRealtime() + timeoutMs
        var left = findResidualPids(binaries)
        while (left.isNotEmpty() && SystemClock.elapsedRealtime() < deadline) {
            Thread.sleep(200L)
            left = findResidualPids(binaries)
        }
        return left
    }

    private fun waitForPortMapping(context: Context) {
        try {
            AmulePortMapper.currentOrNewMapping(context).get(PORT_MAPPING_BUDGET_MS, TimeUnit.MILLISECONDS)
        } catch (_: TimeoutException) {
            Log.w(TAG, "Port mapping over the $PORT_MAPPING_BUDGET_MS ms budget: starting amuled anyway")
        } catch (e: Exception) {
            Log.w(TAG, "Port mapping failed before the start: ${describeErrorForLog(e, context.isDebuggable())}")
        }
    }

    private fun prepareBootstrapFile(
        context: Context,
        assetPath: String,
        target: File,
        minBytes: Long,
        urls: List<String>,
        isValid: (ByteArray) -> Boolean,
    ) {
        if (!needsBootstrapDownload(target.exists(), target.length(), minBytes)) {
            return
        }
        for (url in urls) {
            if (!canRun) {
                return
            }
            val bytes = downloadBytes(url)
            if (bytes != null && isValid(bytes)) {
                writeAtomically(target, bytes)
                Log.i(TAG, "Updated ${target.name} from $url")
                return
            }
        }
        copyAsset(context, assetPath, target)
    }

    private fun downloadBytes(url: String): ByteArray? {
        return try {
            val deadline = System.nanoTime() + BOOTSTRAP_DOWNLOAD_DEADLINE_MS * 1_000_000L
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 3000
                readTimeout = 4000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "aMule/${BuildConfig.AMULE_VERSION}")
            }
            try {
                if (conn.responseCode !in 200..299) {
                    return null
                }
                val bytes = conn.inputStream.use { readAllWithDeadline(it, deadline) }
                if (bytes == null) {
                    Log.w(TAG, "Bootstrap download from $url past the deadline or the cap")
                }
                bytes
            } finally {
                conn.disconnect()
            }
        } catch (e: Exception) {
            Log.d(TAG, "Bootstrap download from $url failed: ${e.message}")
            null
        }
    }

    internal fun writeAtomically(target: File, bytes: ByteArray) {
        val tmp = File(target.parentFile, "${target.name}.tmp")
        // Sync before the rename: without it, a power cut can leave the new name
        // on content that never reached the disk, and the old file is already lost.
        FileOutputStream(tmp).use { out ->
            out.write(bytes)
            out.fd.sync()
        }
        if (!tmp.renameTo(target)) {
            target.writeBytes(bytes)
            tmp.delete()
        }
    }

    private fun copyAsset(context: Context, assetPath: String, target: File) {
        writeAtomically(target, context.assets.open(assetPath).use { it.readBytes() })
    }

    private fun writeOrUpdateConfig(
        config: EngineConfig,
        configDir: File,
        tempDir: File,
        incomingDir: File,
        amuleapiBin: File,
        ecPasswordDigest: String,
    ) {
        val confFile = File(configDir, "amule.conf")
        val amuleapiPath = amuleapiBin.absolutePath
        val text = if (confFile.exists()) {
            withApiBindAddress(
                withPorts(
                    withEcCredentials(migrateAmuleConf(confFile.readText(), amuleapiPath), ecPasswordDigest),
                    apiPort = config.apiPort,
                    ecPort = config.ecPort,
                    tcpPort = config.tcpPort,
                    udpPort = config.udpPort,
                ),
                API_HOST,
            )
        } else {
            initialAmuleConf(
                tempDirPath = tempDir.absolutePath,
                incomingDirPath = incomingDir.absolutePath,
                amuleapiPath = amuleapiPath,
                apiHost = API_HOST,
                apiPort = config.apiPort,
                ecPort = config.ecPort,
                tcpPort = config.tcpPort,
                udpPort = config.udpPort,
                ecPasswordDigest = ecPasswordDigest,
            )
        }
        writeAtomically(confFile, text.toByteArray(Charsets.UTF_8))
    }

    /**
     * `--set-admin-pass-stdin` replaces the password without asking for the old one: that is what
     * realigns amuleapi with regenerated secrets. Tokens already issued expire (docs/vendor/amule.md):
     * Dart logs in again at the first 401.
     *
     * If it fails it throws and goes through the backoff: starting anyway would mean an engine
     * that refuses every login, and after 5 failures amuleapi blocks the address for 5 minutes.
     */
    private fun ensureAdminPassword(
        context: Context,
        secrets: AmuleSecrets,
        configDir: File,
        amuleapiBin: File,
    ) {
        val passwordsFile = File(configDir, "amuleapi-passwords")
        if (!adminPasswordNeedsApplying(passwordsFile.exists() && passwordsFile.length() > 0L, secrets.apiApplied)) {
            return
        }
        val builder = ProcessBuilder(
            amuleapiBin.absolutePath,
            "--config-dir=${configDir.absolutePath}",
            "--set-admin-pass-stdin",
        ).directory(configDir)
            .redirectErrorStream(true)
        builder.environment()["HOME"] = configDir.absolutePath

        val process = builder.start()
        process.outputStream.use { out ->
            out.write("${secrets.apiPassword}\n".toByteArray(Charsets.UTF_8))
            out.flush()
        }
        // With a bounded wait: this thread is the same one the stop goes through.
        val drain = Thread {
            try {
                process.inputStream.bufferedReader().readText()
            } catch (_: IOException) {
            }
        }.apply {
            isDaemon = true
            start()
        }
        if (!process.waitFor(ADMIN_PASSWORD_TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
            process.destroyForcibly()
            throw IOException("amuleapi password setup timed out")
        }
        drain.join(1000L)
        val code = process.exitValue()
        if (code != 0) {
            throw IOException("amuleapi password setup failed ($code)")
        }
        AmuleSecretStore.markApiApplied(context)
        Log.i(TAG, "amuleapi admin password configured")
    }
}
