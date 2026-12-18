package amule.engine

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.MediaStore
import android.text.format.Formatter
import android.util.Log
import android.webkit.MimeTypeMap
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Foreground Service that keeps `amuled` + `amuleapi` alive even with the screen
 * off or the app in the background:
 * - acquires `PARTIAL_WAKE_LOCK` and a high-performance `WifiLock` so as not to lose
 *   Kad UDP packets and the position in the eD2k queues. Up to Android 13 the lock keeps
 *   the Wi-Fi out of power saving even with the screen off; from Android 14 the system
 *   downgrades it to low latency, which applies only with the screen on and the app in the foreground
 *   (see [acquireLocks]): with the screen off the wake lock remains, and the Wi-Fi may go into
 *   power saving, with more latency and some UDP packets lost;
 * - listens for network changes (Wi-Fi <-> 4G/5G) to relaunch the automatic
 *   port mapping (NAT-PMP / PCP / UPnP);
 * - automatically exports into the copies folder under Android's `Download`
 *   every file completed in `amule/Incoming` through `MediaStore`, or into the
 *   folder the person chose (see [AmuleSaveFolder]);
 * - keeps home sharing up ([AmuleLanSharing]), even with amuled stopped: in that case
 *   the service stays in the foreground only to serve files to the paired devices. A user stop
 *   turns it off too: to share with the engine stopped it is turned on again from the settings;
 * - shows the speeds and the active downloads in the notification ([AmuleTransferStats]).
 */
class AmuleForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var scheduler: ScheduledExecutorService? = null
    private var mappingScheduler: ScheduledExecutorService? = null

    private var pendingRenewal: ScheduledFuture<*>? = null
    private var lastCopyCheckAt = Long.MIN_VALUE / 2
    private var lastGrantCheckAt = Long.MIN_VALUE / 2
    private val lastReexportAt = HashMap<String, Long>()
    private val mainHandler by lazy { Handler(Looper.getMainLooper()) }
    private val debuggable by lazy { applicationContext.isDebuggable() }

    // shutdownNow stops neither `copyTo` nor our own copy: this flag does.
    @Volatile
    private var exportCancelled = false

    private var foregroundDenied = false
    private var destroyed = false
    private var shownNotification: ShownNotification? = null

    // Main thread only: the last speeds read, kept even when the reads
    // stop (see [transferSampleKept]); [transferSampleLive] says whether it comes from the ones in progress.
    private var transferPolling = false
    private var transferSample: TransferSample? = null
    private var transferSampleLive = false
    private var transferFailures = 0
    private var screenReceiver: BroadcastReceiver? = null

    // An amuled just come alive may have an upload to restore (§5.5); and the notification goes from
    // «starting» to «ready», and the speeds start being read.
    private val engineStateListener: () -> Unit = {
        AmuleLanUpload.onEngineStateChanged(applicationContext)
        mainHandler.post(::syncWithSuspension)
    }

    // The copies folder, set when the exporter starts: null, no copies.
    @Volatile
    private var exportRelativePath: String? = null

    override fun onCreate() {
        super.onCreate()
        // A sticky restart can arrive with the app in the background: from Android 12 the system
        // denies the foreground with an exception (IllegalStateException), and without a service in
        // the foreground amuled must not start. Reopening the app starts again normally.
        try {
            startAsForeground()
        } catch (e: IllegalStateException) {
            Log.w(TAG, "Foreground denied by the system: the service stops: ${describeErrorForLog(e, debuggable)}")
            foregroundDenied = true
            // Without it, whoever opened the app would stay on «starting» forever. Only if an engine
            // start was requested in this process: a sharing-only restart denied in the
            // background is not a refused start, and reporting it as one would turn off the wanted engine.
            if (AmuleDaemonRunner.isWanted) AmuleDaemonRunner.reportServiceRefused(applicationContext)
            stopSelf()
            return
        }
        AmuleDaemonRunner.onGaveUp = { mainHandler.post(::stopAfterGivingUp) }
        AmuleDaemonRunner.onSuspensionChanged = { mainHandler.post(::syncWithSuspension) }
        onNotificationsGranted = { mainHandler.post(::repostServiceNotification) }
        AmulePortMapper.outcomeListener = ::onMappingOutcome
        AmuleLanSharing.onServiceStateChanged = { mainHandler.post(::syncWithSuspension) }
        AmuleDaemonRunner.stateListeners.add(engineStateListener)
        AmuleLanSharing.attachService(applicationContext)
        AmuleTransferStats.onSample = { sample -> mainHandler.post { onTransferSample(sample) } }
        registerScreenReceiver()
        registerNetworkHandoverCallback()
        // Without a copies folder (the app's choice) no exporter, and so no
        // «ready» notification: the files stay in Incoming, where amuled writes them.
        exportRelativePath = AmuleEngineConfigStore.exportRelativePath(applicationContext)
        if (exportRelativePath != null) startIncomingExporterLoop()
        startPortMappingRenewal()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val sharingWanted = AmuleLanSharing.isWanted(applicationContext)
        val decision = decideStartCommand(
            foregroundDenied = foregroundDenied,
            hasConfig = AmuleEngineConfigStore.load(applicationContext) != null,
            isStopAction = intent?.action == ACTION_STOP,
            isStopSharingAction = intent?.action == ACTION_STOP_SHARING,
            isServeAction = intent?.action == ACTION_SERVE,
            stoppedByUser = AmuleDaemonRunner.isStoppedByUser(applicationContext),
            sharingWanted = sharingWanted,
            isStickyRestart = intent == null,
            engineWasWanted = AmuleDaemonRunner.wasEngineWanted(applicationContext),
        )
        val sticky = startCommandSticky(decision, AmuleDaemonRunner.isWanted)
        val stickiness = if (sticky) START_STICKY else START_NOT_STICKY
        when (decision) {
            StartCommandDecision.IGNORE -> return START_NOT_STICKY
            StartCommandDecision.STOP_SHARING -> {
                Log.i(TAG, "Sharing stopped")
                AmuleLanSharing.stopSharing(applicationContext)
                stopUnlessNeeded(startId)
                return stickiness
            }
            // A user stop stops everything, sharing included: a phone that stays up serving
            // after it looks like an app that never closes. To share with the engine stopped
            // the person turns it on again from the settings (`ACTION_SERVE`).
            StartCommandDecision.STOP_BY_USER -> {
                Log.i(TAG, "Stop requested by the user")
                AmuleLanSharing.stopSharing(applicationContext)
                stopDaemonThenSelf(startId)
                return stickiness
            }
            // The app chooses the ports and the folder: without them an engine would start with
            // values Dart does not know. It happens only if the app's data were cleared
            // between a start and a sticky restart; reopening the app, `configure` writes them again.
            StartCommandDecision.REFUSE_NO_CONFIG -> {
                Log.w(TAG, "No engine configuration: the service stops")
                // Without it, whoever asked for the start would stay on «starting» forever: for Dart it is
                // a failed start, and the app's next return retries `configure`.
                AmuleDaemonRunner.reportServiceRefused(applicationContext)
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf(startId)
                return START_NOT_STICKY
            }
            // A sticky restart does not undo a user stop. Nor does an `ACTION_SERVE` without
            // configuration tell Dart of a refusal: nobody asked for the engine.
            StartCommandDecision.STAY_STOPPED -> {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf(startId)
                return START_NOT_STICKY
            }
            // Only to serve: an amuled already alive stays as it is, a stopped one does not start.
            StartCommandDecision.SERVE_ONLY -> {
                AmuleLanSharing.refresh()
                syncWithSuspension()
                stopUnlessNeeded(startId)
                return stickiness
            }
            StartCommandDecision.START -> Unit
        }
        AmuleLanSharing.refresh()

        // Before the start: the network callback arrives later, on another thread, and meanwhile
        // amuled would already have started on mobile data.
        AmuleDaemonRunner.applyNetwork(applicationContext, AmuleDaemonRunner.currentNetwork(applicationContext))
        syncWithSuspension()
        AmuleDaemonRunner.ensureStarted(applicationContext)
        return stickiness
    }

    /** The service stays up while the engine or sharing needs it (see [serviceNeeded]). */
    private fun stopUnlessNeeded(startId: Int) {
        if (serviceNeeded(AmuleDaemonRunner.isWanted, AmuleLanSharing.isWanted(applicationContext))) {
            syncWithSuspension()
            return
        }
        if (stopSelfResult(startId)) stopForeground(STOP_FOREGROUND_REMOVE)
    }

    override fun onDestroy() {
        // A suspension change already queued on the main thread must not take the locks again.
        destroyed = true
        exportCancelled = true
        AmuleDaemonRunner.onGaveUp = null
        AmuleDaemonRunner.onSuspensionChanged = null
        onNotificationsGranted = null
        AmulePortMapper.outcomeListener = null
        AmuleLanSharing.onServiceStateChanged = null
        AmuleDaemonRunner.stateListeners.remove(engineStateListener)
        AmuleTransferStats.onSample = null
        AmuleTransferStats.stop()
        unregisterScreenReceiver()
        // Only if onCreate attached it: a denied foreground has nothing to detach.
        if (!foregroundDenied) AmuleLanSharing.detachService()
        unregisterNetworkHandoverCallback()
        scheduler?.shutdownNow()
        scheduler = null
        mappingScheduler?.shutdownNow()
        mappingScheduler = null
        // For exits that go through neither stop nor giving up (the system stopping the service): without
        // waiting, on the main thread. After those it is a no-op, the mappings are already removed.
        if (removesPortMappings(EngineExit.SERVICE_DESTROYED, AmuleDaemonRunner.isWanted)) {
            AmulePortMapper.submitMappingRemoval()
        }
        releaseLocks()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * Waiting for amuled to save takes seconds: off the main thread (ANR) and
     * with the service still in the foreground, which keeps the process alive for the whole wait.
     * If a new start arrived meanwhile, [stopSelfResult] respects it.
     */
    private fun stopDaemonThenSelf(startId: Int) {
        AmuleDaemonRunner.requestStop(applicationContext)
        Thread(
            {
                AmuleDaemonRunner.stopDaemon(applicationContext)
                if (removesPortMappings(EngineExit.USER_STOP, AmuleDaemonRunner.isWanted)) {
                    removePortMappingsBestEffort()
                }
                // Sharing is already off: it stays up only if a new start arrived
                // meanwhile, or the person turned it on again.
                mainHandler.post { stopUnlessNeeded(startId) }
            },
            "amule-daemon-stop",
        ).start()
    }

    private fun removePortMappingsBestEffort() {
        try {
            AmulePortMapper.submitMappingRemoval().get(MAPPING_REMOVAL_BUDGET_SECONDS, TimeUnit.SECONDS)
        } catch (e: Exception) {
            Log.i(TAG, "Mapping removal over budget: ${e.javaClass.simpleName}")
        }
    }

    /**
     * After giving up there is nothing left to keep alive: staying up would mean wake
     * lock and WifiLock held for nothing and a notification saying "active" when it is not.
     * If a new start request arrived meanwhile, the service is still needed.
     * The mappings are removed first, as at a stop: off the main thread and with the service
     * still in the foreground, which keeps the process alive for the wait.
     */
    private fun stopAfterGivingUp() {
        if (!removesPortMappings(EngineExit.GAVE_UP, AmuleDaemonRunner.isWanted)) return
        Thread(
            {
                removePortMappingsBestEffort()
                mainHandler.post {
                    if (!serviceNeeded(AmuleDaemonRunner.isWanted, AmuleLanSharing.isWanted(applicationContext))) {
                        stopForeground(STOP_FOREGROUND_REMOVE)
                        stopSelf()
                    } else {
                        syncWithSuspension()
                    }
                }
            },
            "amule-give-up-stop",
        ).start()
    }

    /**
     * While waiting for Wi-Fi there is nothing to keep awake, and the service stays up only to
     * listen to the network, unless a stream to another device is in progress. Not the export:
     * that works on the disk, and goes on anyway.
     */
    private fun syncWithSuspension() {
        if (foregroundDenied || destroyed) return
        if (locksWanted(AmuleDaemonRunner.isWanted, AmuleDaemonRunner.isSuspended, AmuleLanSharing.activeStreams)) {
            acquireLocks()
        } else {
            releaseLocks()
        }
        syncTransferPoll()
        postServiceNotificationIfChanged()
    }

    // Posted before the permission, Android discarded it: it does not come back by itself.
    private fun repostServiceNotification() {
        if (foregroundDenied || destroyed) return
        syncTransferPoll()
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, buildServiceNotification())
    }

    // Reached at every return of the app and at every speeds read: no
    // updates if the text does not change.
    private fun postServiceNotificationIfChanged() {
        if (shownNotification == shownNotificationOf(serviceNotification())) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(NOTIFICATION_ID, buildServiceNotification())
    }

    /** The speeds are read only when someone can see them: see [transferPollWanted]. */
    private fun syncTransferPoll() {
        val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val engineRunning = AmuleDaemonRunner.currentPhase() == EnginePhase.RUNNING
        val suspended = AmuleDaemonRunner.isSuspended
        transferSample = transferSampleKept(transferSample, engineRunning, suspended)
        val wanted = transferPollWanted(
            engineRunning = engineRunning,
            suspended = suspended,
            interactive = powerManager?.isInteractive == true,
            notificationsEnabled = notificationManager.areNotificationsEnabled(),
        )
        if (wanted == transferPolling) return
        transferPolling = wanted
        // The earlier speeds are not shown: on restart they come back with the first read,
        // which changes the notification anyway, and there is no extra update in between.
        transferSampleLive = false
        transferFailures = 0
        if (wanted) {
            AmuleTransferStats.start(applicationContext)
        } else {
            AmuleTransferStats.stop()
        }
    }

    private fun onTransferSample(sample: TransferSample?) {
        // A read started before the stop arrives anyway: it is no longer wanted.
        if (foregroundDenied || destroyed || !transferPolling) return
        val read = transferSampleAfterRead(transferSample, sample, transferFailures)
        transferSample = read.sample
        transferSampleLive = read.live
        transferFailures = read.failures
        postServiceNotificationIfChanged()
    }

    /** The screen turning on or off decides whether to read the speeds. */
    private fun registerScreenReceiver() {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                syncWithSuspension()
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
        }
        try {
            // Protected system broadcasts, which arrive anyway: Android 14 asks for the flag
            // on every dynamic registration.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
            screenReceiver = receiver
        } catch (e: Exception) {
            Log.w(TAG, "Cannot listen to the screen: ${e.message}")
        }
    }

    private fun unregisterScreenReceiver() {
        val receiver = screenReceiver ?: return
        try {
            unregisterReceiver(receiver)
        } catch (_: Exception) {
        }
        screenReceiver = null
    }

    private fun startAsForeground() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.amule_engine_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = getString(R.string.amule_engine_channel_description)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
        // A separate channel: the ongoing notification stays discreet, this one must be seen, and
        // whoever does not want it can turn off just this one.
        manager.createNotificationChannel(
            NotificationChannel(
                FILE_READY_CHANNEL_ID,
                getString(R.string.amule_engine_file_ready_channel_name),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = getString(R.string.amule_engine_file_ready_channel_description)
            },
        )

        val notification = buildServiceNotification()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun serviceNotification(): ServiceNotification {
        val sharing = AmuleLanSharing.view(applicationContext)
        return serviceNotificationOf(
            engineWanted = AmuleDaemonRunner.isWanted,
            engineAlive = AmuleDaemonRunner.currentPhase() == EnginePhase.RUNNING,
            suspended = AmuleDaemonRunner.isSuspended,
            onMeteredWifi = AmuleDaemonRunner.isOnMeteredWifi,
            sharing = sharingShownOf(sharing.available, sharing.enabled, sharing.listening),
            sample = transferSample,
            speedsLive = transferSampleLive,
            playbacks = AmuleLanSharing.playbacks(applicationContext),
        )
    }

    /**
     * The content as the person sees it: rounded speeds change less often than bytes.
     *
     * @param publicTitle the lock screen title: the state's, without the name of
     *   who is playing
     * @param publicText the lock screen line; null if the notification is not private
     */
    private data class ShownNotification(
        val title: String,
        val lines: List<String>,
        val action: NotificationAction,
        val publicTitle: String,
        val publicText: String?,
    )

    private fun shownNotificationOf(notification: ServiceNotification): ShownNotification {
        val sample = notification.sample
        val headlineTitle = when (notification.headline) {
            NotificationHeadline.ENGINE_STARTING -> getString(R.string.amule_engine_notification_starting)
            NotificationHeadline.ENGINE_RUNNING, NotificationHeadline.READY -> getString(R.string.amule_engine_notification_ready)
            NotificationHeadline.DOWNLOADING -> getString(R.string.amule_engine_notification_downloading, sample?.active ?: 0)
            NotificationHeadline.WAITING_WIFI -> getString(R.string.amule_engine_notification_waiting_wifi)
            NotificationHeadline.METERED_WIFI -> getString(R.string.amule_engine_notification_metered_wifi)
            NotificationHeadline.ENGINE_STOPPED -> getString(R.string.amule_engine_notification_engine_stopped)
            NotificationHeadline.SHARING_ONLY -> getString(R.string.amule_engine_notification_sharing_only)
            NotificationHeadline.SHARING_ONLY_PAUSED -> getString(R.string.amule_engine_notification_sharing_only_paused)
        }
        val body = if (!notification.bodyShown) null else when (notification.headline) {
            NotificationHeadline.ENGINE_STARTING -> getString(R.string.amule_engine_notification_starting_body)
            NotificationHeadline.READY -> getString(R.string.amule_engine_notification_ready_body)
            NotificationHeadline.DOWNLOADING -> sample?.takeIf { notification.speedsLive }?.let {
                getString(
                    R.string.amule_engine_notification_speeds,
                    Formatter.formatShortFileSize(this, it.downBps),
                    Formatter.formatShortFileSize(this, it.upBps),
                )
            }
            NotificationHeadline.WAITING_WIFI -> getString(R.string.amule_engine_notification_waiting_wifi_body)
            NotificationHeadline.METERED_WIFI -> getString(R.string.amule_engine_notification_metered_wifi_body)
            NotificationHeadline.SHARING_ONLY -> getString(R.string.amule_engine_notification_sharing_only_body)
            NotificationHeadline.SHARING_ONLY_PAUSED -> getString(R.string.amule_engine_notification_sharing_only_paused_body)
            NotificationHeadline.ENGINE_RUNNING, NotificationHeadline.ENGINE_STOPPED -> null
        }
        val sharingLine = when (notification.sharing) {
            SharingShown.NONE -> null
            SharingShown.ON -> getString(R.string.amule_engine_notification_sharing_on)
            SharingShown.PAUSED -> getString(R.string.amule_engine_notification_sharing_paused)
        }
        // With only one the title says where and the line what; with more than one each line says both.
        // First: collapsed, the notification shows only the first line.
        val playbacks = notification.playbacks
        val title = when (playbacks.size) {
            0 -> headlineTitle
            1 -> getString(R.string.amule_engine_notification_playing_on, playbacks.single().clientName)
            else -> getString(R.string.amule_engine_notification_playing_on_devices, playbacks.size)
        }
        val playbackLines = when (playbacks.size) {
            1 -> listOf(getString(R.string.amule_engine_notification_playing_file, playbacks.single().fileName))
            else -> playbacks.map {
                getString(R.string.amule_engine_notification_playing_line, it.clientName, it.fileName)
            }
        }
        val publicText = if (notification.privateContent) getString(R.string.amule_engine_notification_playing_public) else null
        return ShownNotification(title, playbackLines + listOfNotNull(body, sharingLine), notification.action, headlineTitle, publicText)
    }

    private fun buildServiceNotification(): Notification {
        val shown = shownNotificationOf(serviceNotification())
        shownNotification = shown
        val openAppPending = openAppIntent()?.let {
            PendingIntent.getActivity(
                this,
                1,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        // With the engine stopped the stop action has nothing to stop: the action closes sharing,
        // and the service with it.
        val (stopAction, stopLabel) = when (shown.action) {
            NotificationAction.STOP_ENGINE -> ACTION_STOP to R.string.amule_engine_notification_stop
            NotificationAction.STOP_SHARING -> ACTION_STOP_SHARING to R.string.amule_engine_notification_stop_sharing
        }
        val stopIntent = Intent(this, AmuleForegroundService::class.java).apply {
            action = stopAction
        }
        val stopPending = PendingIntent.getService(
            this,
            2,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val text = shown.lines.joinToString("\n").ifEmpty { null }
        // As for a finished file: on the lock screen the state's title and a sentence
        // with no names, neither the file's nor the device's.
        val publicVersion = shown.publicText?.let {
            Notification.Builder(this, CHANNEL_ID)
                .setContentTitle(shown.publicTitle)
                .setContentText(it)
                .setSmallIcon(R.drawable.amule_engine_notification_icon)
                .setShowWhen(false)
                .build()
        }
        return Notification.Builder(this, CHANNEL_ID)
            // PRIVATE is already the default: it is written because the public version is what matters.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setContentTitle(shown.title)
            // Collapsed one line shows, expanded all of them.
            .setContentText(shown.lines.firstOrNull())
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setSmallIcon(R.drawable.amule_engine_notification_icon)
            .setContentIntent(openAppPending)
            .setOngoing(true)
            // It updates every 5 s while downloading: never a sound, never a jumping time.
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .addAction(
                Notification.Action.Builder(
                    null,
                    getString(stopLabel),
                    stopPending,
                ).build(),
            )
            .build()
    }

    private fun acquireLocks() {
        // A new lock over a held one would stay on forever: the one holding it is
        // the only reference it could be released from.
        if (wakeLock != null) return
        try {
            val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = powerManager?.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "amule_engine:DaemonWakeLock",
            )?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Cannot acquire WakeLock: ${e.message}")
        }

        if (wifiLock != null) return
        try {
            val wifiManager =
                applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            // LOW_LATENCY applies only with the screen on and the app in the foreground: exactly when it is not
            // needed. HIGH_PERF applies with the screen off and in the background too, up to Android 13.
            // From Android 14 it is deprecated and the system replaces it with LOW_LATENCY and its
            // limits: there is no longer a lock that keeps the Wi-Fi out of power saving
            // with the screen off, and we do not pretend there is.
            @Suppress("DEPRECATION")
            val mode = WifiManager.WIFI_MODE_FULL_HIGH_PERF
            wifiLock = wifiManager?.createWifiLock(
                mode,
                "amule_engine:DaemonWifiLock",
            )?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Cannot acquire WifiLock: ${e.message}")
        }
    }

    private fun releaseLocks() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        }
        wakeLock = null

        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
            }
        } catch (_: Exception) {
        }
        wifiLock = null
    }

    private fun registerNetworkHandoverCallback() {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                // Before startIfWanted: on a metered network the start must not begin
                // even for the time until onCapabilitiesChanged.
                val capabilities = cm.getNetworkCapabilities(network)
                if (capabilities != null) {
                    AmuleDaemonRunner.applyNetwork(applicationContext, AmuleDaemonRunner.networkFactsOf(capabilities))
                }
                AmuleDaemonRunner.startIfWanted(applicationContext)
            }

            override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                // A network can become metered without changing: the user decided so in the
                // Wi-Fi settings, or the phone noticed it is a hotspot.
                AmuleDaemonRunner.applyNetwork(applicationContext, AmuleDaemonRunner.networkFactsOf(capabilities))
            }

            override fun onLost(network: Network) {
                // Coming back to the same network the mapping must be redone: the lease or the
                // router may no longer be the ones from before.
                AmulePortMapper.forgetNetwork()
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                val key = AmulePortMapper.endpointsOf(linkProperties)?.key
                if (key == null) {
                    AmulePortMapper.forgetNetwork()
                    return
                }
                // Nothing is opened while stopped: the start will do its own mapping before amuled.
                if (AmuleDaemonRunner.canRun && shouldRemap(AmulePortMapper.lastRequestedKey, key)) {
                    Log.i(TAG, "Network change detected (${redactUnlessDebug(key, debuggable)}): updating port mapping")
                    AmulePortMapper.submitMapping(applicationContext)
                }
            }
        }
        try {
            cm.registerDefaultNetworkCallback(callback)
            networkCallback = callback
        } catch (e: Exception) {
            Log.w(TAG, "Cannot register NetworkCallback: ${e.message}")
        }
    }

    private fun unregisterNetworkHandoverCallback() {
        val callback = networkCallback ?: return
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        try {
            cm?.unregisterNetworkCallback(callback)
        } catch (_: Exception) {
        }
        networkCallback = null
    }

    /**
     * An expired mapping brings back LowID with nothing to signal it: the router does not
     * warn. Its own thread: a GB copy by the exporter must not make the renewal
     * skip. There is a single pending renewal, rescheduled by the outcome of every mapping,
     * whoever requested it: start, network change or the renewal itself.
     */
    private fun startPortMappingRenewal() {
        val exec = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "amule-port-renewal").apply { isDaemon = true }
        }
        mappingScheduler = exec
        schedulePortMappingRenewal(renewalDelaySeconds(null))
    }

    private fun onMappingOutcome(outcome: PortMappingOutcome?) {
        schedulePortMappingRenewal(renewalDelaySeconds(outcome?.leaseSeconds))
    }

    @Synchronized
    private fun schedulePortMappingRenewal(delaySeconds: Long) {
        val exec = mappingScheduler ?: return
        pendingRenewal?.cancel(false)
        pendingRenewal = try {
            exec.schedule(::renewPortMapping, delaySeconds, TimeUnit.SECONDS)
        } catch (_: RejectedExecutionException) {
            // The service is closing as the outcome arrives: there is nothing left to renew.
            null
        }
    }

    private fun renewPortMapping() {
        if (AmuleDaemonRunner.canRun) {
            AmulePortMapper.submitMapping(applicationContext)
        } else {
            schedulePortMappingRenewal(renewalDelaySeconds(null))
        }
    }

    private fun startIncomingExporterLoop() {
        val exec = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "amule-incoming-exporter").apply { isDaemon = true }
        }
        scheduler = exec
        scheduleExportPass(exec, delaySeconds = exportDelaySeconds(0), previousFailures = 0)
    }

    private fun scheduleExportPass(
        exec: ScheduledExecutorService,
        delaySeconds: Long,
        previousFailures: Int,
    ) {
        exec.schedule(
            {
                val succeeded = try {
                    exportCompletedFilesToPublicDownloads()
                } catch (e: Exception) {
                    Log.w(TAG, "Error while exporting from Incoming: ${describeErrorForLog(e, debuggable)}")
                    false
                }
                val failures = if (succeeded) 0 else previousFailures + 1
                if (!exec.isShutdown) {
                    scheduleExportPass(exec, exportDelaySeconds(failures), failures)
                }
            },
            delaySeconds,
            TimeUnit.SECONDS,
        )
    }

    /**
     * Exports the files completed in `amule/Incoming` into the copies folder under
     * `Download` through `MediaStore.Downloads`, or into the chosen folder, keeping
     * the original in `Incoming` for P2P sharing and recording the files
     * already exported in `.exported_to_downloads`.
     *
     * @return false if at least one file was not exported
     */
    private fun exportCompletedFilesToPublicDownloads(): Boolean {
        val amuleDir = AmuleDaemonRunner.amuleDir(applicationContext) ?: return true
        val incomingDir = File(amuleDir, "Incoming")
        if (!incomingDir.exists()) return true

        val files = incomingDir.listFiles()?.filter {
            it.isFile && it.length() > 0L
        } ?: return true

        val registry = AmuleExportRegistry
        registry.load(amuleDir)
        forgetVanishedCopies(amuleDir, files)
        val waiting = files.filter { !registry.isExported(exportSignature(it.name, it.length(), it.lastModified())) }
        // Before copying, all together: a copy takes minutes, and whoever looks at the list must
        // see «preparing» for the files waiting their turn too.
        registry.beginPass(waiting.map { it.name to it.length() })
        exportRelativePath?.let { forgetStalePendingCopies(amuleDir, waiting, it) }
        releaseUnusedFolders()
        if (waiting.isEmpty()) return true

        // Once per pass, and only if there is something to copy: with no files waiting the provider is not
        // queried. A change reaches the app, which says where the files end up.
        val relativePath = exportRelativePath ?: return true
        val (destination, chosenTree) = AmuleSaveFolder.destination(applicationContext)
        AmuleSaveFolder.noteKind(destination)

        var allExported = true
        for (file in waiting) {
            if (exportCancelled) return false

            // One file at a time: a problematic one must not block the ones after it.
            val shownName = redactUnlessDebug(file.name, debuggable)
            val key = file.name to file.length()
            try {
                when (val result = copyFileToPublicDownloads(amuleDir, file, chosenTree, relativePath)) {
                    is CopyResult.Done -> {
                        val entry = LedgerEntry(file.name, file.length(), file.lastModified(), result.uri, result.mimeType)
                        // Line by line: a kill halfway through a pass must not re-export the earlier ones.
                        registry.recordExported(amuleDir, entry)
                        notifyFileReady(entry)
                        Log.i(
                            TAG,
                            "Completed file exported: $shownName (${file.length()} bytes)",
                        )
                    }
                    CopyResult.NoSpace -> {
                        registry.markProgress(key, ExportPhase.FAILED_NO_SPACE)
                        allExported = false
                    }
                    CopyResult.Failed -> {
                        registry.markProgress(key, ExportPhase.FAILED)
                        allExported = false
                    }
                    CopyResult.Cancelled -> return false
                }
            } catch (e: Exception) {
                Log.w(TAG, "Export of $shownName failed: ${describeErrorForLog(e, debuggable)}")
                registry.markProgress(
                    key,
                    if (isNoSpaceError(e)) ExportPhase.FAILED_NO_SPACE else ExportPhase.FAILED,
                )
                allExported = false
            }
        }
        return allExported
    }

    /**
     * A copy deleted by whoever uses the phone is made again from the original, as long as the original
     * is there: to free space there is the X, which says so. Once in a while, because it asks
     * MediaStore for each file, and each file at most once an hour (see [canReexport]).
     */
    private fun forgetVanishedCopies(amuleDir: File, files: List<File>) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastCopyCheckAt < COPY_CHECK_INTERVAL_MS) return
        lastCopyCheckAt = now
        for (file in files) {
            val entry = AmuleExportRegistry.entryForFile(file) ?: continue
            if (exportCancelled) return
            val state = AmuleMediaStore.liveCopy(applicationContext, entry)
            if (state != LiveCopyState.ABSENT || !canReexport(lastReexportAt[entry.signature], now)) continue
            lastReexportAt[entry.signature] = now
            AmuleExportRegistry.drop(amuleDir, entry)
        }
    }

    /**
     * The grants on abandoned folders are given back when no copy uses them any more
     * (see [AmuleSaveFolder.releaseUnused]): at the service's first pass and then once in a while, like
     * [forgetVanishedCopies], because a line rarely disappears and the question costs a call
     * to the system. After the pass's cleanups, which are what remove the lines.
     */
    private fun releaseUnusedFolders() {
        val now = SystemClock.elapsedRealtime()
        if (now - lastGrantCheckAt < COPY_CHECK_INTERVAL_MS) return
        lastGrantCheckAt = now
        AmuleSaveFolder.releaseUnused(applicationContext, AmuleExportRegistry.copyUris())
    }

    /**
     * A started copy that no file waits for any more: its entry, if still pending,
     * is half-written and invisible, and would stay there taking space. A published entry is not: it is whole.
     * The same for the pending entries nobody managed to record in time.
     */
    private fun forgetStalePendingCopies(amuleDir: File, waiting: List<File>, relativePath: String) {
        val waitingSignatures = waiting.map { exportSignature(it.name, it.length(), it.lastModified()) }.toSet()
        for (entry in stalePendingExports(AmuleExportRegistry.pendingEntries(), waitingSignatures)) {
            val uri = Uri.parse(entry.uri)
            val mediaStorePending = isMediaStoreUri(entry.uri) &&
                AmuleMediaStore.queryExport(applicationContext, uri)?.isPending == true
            if (staleCopyIsPartial(entry.uri, mediaStorePending, AmuleExportRegistry.exportedUri(entry.signature))) {
                deleteCopy(uri, entry)
            }
            AmuleExportRegistry.forgetPending(amuleDir, entry.signature)
        }
        // After the recorded entries and before any insert by our exporter. An exporter
        // of the previous service still blocked in IO may lose its entry to this: its
        // copy fails and a later pass redoes it. See [orphanPendingExports].
        val recordedUris = AmuleExportRegistry.pendingEntries().map { it.uri }
        for (id in orphanPendingExports(AmuleMediaStore.queryOwnPendingExportIds(applicationContext, relativePath), recordedUris)) {
            applicationContext.contentResolver.delete(AmuleMediaStore.uriOf(id), null, null)
        }
    }

    private sealed interface CopyResult {
        data class Done(val uri: String, val mimeType: String?) : CopyResult

        data object NoSpace : CopyResult

        data object Failed : CopyResult

        data object Cancelled : CopyResult
    }

    /** A started copy: a document only if it is still ours, see [pendingCopyPlan]. */
    private fun deleteCopy(uri: Uri, entry: LedgerEntry) {
        if (isMediaStoreUri(uri.toString())) {
            applicationContext.contentResolver.delete(uri, null, null)
        } else {
            AmuleSaveFolder.deleteIfOurs(applicationContext, entry)
        }
    }

    /** The pending line of [sourceFile], with the URI of the copy just created. */
    private fun pendingEntryFor(sourceFile: File, uri: Uri, mimeType: String?): LedgerEntry =
        LedgerEntry(sourceFile.name, sourceFile.length(), sourceFile.lastModified(), uri.toString(), mimeType)

    /** @param chosenTree the chosen, reachable folder; null for the copies folder under `Download`. */
    private fun copyFileToPublicDownloads(
        amuleDir: File,
        sourceFile: File,
        chosenTree: String?,
        relativePath: String,
    ): CopyResult {
        val resolver = applicationContext.contentResolver
        val shownName = redactUnlessDebug(sourceFile.name, debuggable)
        val mimeType = mimeTypeFor(sourceFile.name, MimeTypeMap.getSingleton()::getMimeTypeFromExtension)
        val displayName = mediaStoreDisplayName(sourceFile.name)
        val signature = exportSignature(sourceFile.name, sourceFile.length(), sourceFile.lastModified())
        val recordedEntry = AmuleExportRegistry.pendingFor(signature)
        val recordedUri = recordedEntry?.uri
        val plan = pendingCopyPlan(recordedUri, chosenTree)
        if (plan == PendingCopyPlan.DISCARD && recordedEntry != null) {
            AmuleSaveFolder.deleteIfOurs(applicationContext, recordedEntry)
            AmuleExportRegistry.forgetPending(amuleDir, signature)
        }
        if (chosenTree != null) {
            return copyFileToChosenFolder(amuleDir, sourceFile, chosenTree, mimeType)
        }
        val reusable = recordedUri?.takeIf { plan == PendingCopyPlan.REUSE }
        val recorded = reusable?.let { AmuleMediaStore.queryExport(applicationContext, Uri.parse(it)) }
        val action = chooseExportAction(
            exportCandidates(recorded, AmuleMediaStore.queryExports(applicationContext, displayName, relativePath)),
            sourceFile.length(),
        ) { id -> AmuleMediaStore.compareContent(applicationContext, AmuleMediaStore.uriOf(id), sourceFile) }
        if (action is ExportAction.AlreadyExported) {
            return CopyResult.Done(AmuleMediaStore.uriOf(action.id).toString(), mimeType)
        }
        if (action is ExportAction.CannotVerify) {
            Log.w(TAG, "Existing copy unreadable for $shownName: retrying")
            return CopyResult.Failed
        }

        @Suppress("DEPRECATION")
        val usableBytes = Environment.getExternalStorageDirectory().usableSpace
        if (!hasRoomForExport(sourceFile.length(), usableBytes)) {
            Log.w(TAG, "Not enough space to export $shownName: postponing")
            return CopyResult.NoSpace
        }

        val uri = when (action) {
            is ExportAction.OverwritePending -> AmuleMediaStore.uriOf(action.id)
            else -> {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, displayName)
                    put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                    // Only if known: an invented type would make MediaStore add a
                    // second extension to the name, and the search by name would no longer find it.
                    if (mimeType != null) put(MediaStore.Downloads.MIME_TYPE, mimeType)
                }
                resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return CopyResult.Failed
            }
        }
        // Before the first byte: from here on a kill leaves an entry only the URI finds again.
        // A kill just before leaves it orphaned: the next pass removes it (forgetStalePendingCopies).
        AmuleExportRegistry.recordPending(amuleDir, pendingEntryFor(sourceFile, uri, mimeType))
        return try {
            // "wt" truncates: a longer leftover must not leave a tail at the end of the file.
            val completed = resolver.openOutputStream(uri, "wt")?.use { output ->
                sourceFile.inputStream().use { input ->
                    copyUnlessCancelled(input, output) { exportCancelled }
                }
            } ?: return CopyResult.Failed
            if (!completed) {
                resolver.delete(uri, null, null)
                AmuleExportRegistry.forgetPending(amuleDir, signature)
                return CopyResult.Cancelled
            }
            val completeValues = ContentValues().apply {
                put(MediaStore.Downloads.IS_PENDING, 0)
            }
            // 0 rows: the entry stays pending and invisible. It is not exported: the next
            // pass picks it up as a leftover.
            if (resolver.update(uri, completeValues, null, null) > 0) {
                CopyResult.Done(uri.toString(), mimeType)
            } else {
                Log.w(TAG, "MediaStore did not publish $shownName: retrying")
                CopyResult.Failed
            }
        } catch (e: Exception) {
            Log.w(TAG, "MediaStore write failed for $shownName: ${describeErrorForLog(e, debuggable)}")
            resolver.delete(uri, null, null)
            AmuleExportRegistry.forgetPending(amuleDir, signature)
            if (isNoSpaceError(e)) CopyResult.NoSpace else CopyResult.Failed
        }
    }

    /**
     * Like the copy on MediaStore, in the chosen folder. No adoption by name: without
     * IS_PENDING a file with the same name may be the person's, and it is left alone
     * (see [uniqueChildName]). Always a new document, never the one of an earlier
     * attempt: see [pendingCopyPlan]. Space is not measured first: the volume of a picker
     * tree is not known, and a full disk fails on the write, which says so.
     */
    private fun copyFileToChosenFolder(
        amuleDir: File,
        sourceFile: File,
        treeUri: String,
        mimeType: String?,
    ): CopyResult {
        val shownName = redactUnlessDebug(sourceFile.name, debuggable)
        val signature = exportSignature(sourceFile.name, sourceFile.length(), sourceFile.lastModified())
        val uri = AmuleSaveFolder.createCopy(
            applicationContext,
            treeUri,
            exportDisplayName(sourceFile.name),
            mimeType,
        ) ?: return CopyResult.Failed
        // Before the first byte, as for MediaStore: from here on a kill leaves a copy
        // the next pass removes, if it is still ours, before redoing it in a new document.
        AmuleExportRegistry.recordPending(amuleDir, pendingEntryFor(sourceFile, uri, mimeType))
        return try {
            val completed = applicationContext.contentResolver.openOutputStream(uri, "wt")?.use { output ->
                sourceFile.inputStream().use { input ->
                    copyUnlessCancelled(input, output) { exportCancelled }
                }
            } ?: return CopyResult.Failed
            if (!completed) {
                AmuleSaveFolder.delete(applicationContext, uri)
                AmuleExportRegistry.forgetPending(amuleDir, signature)
                return CopyResult.Cancelled
            }
            CopyResult.Done(uri.toString(), mimeType)
        } catch (e: Exception) {
            Log.w(TAG, "Write to the chosen folder failed for $shownName: ${describeErrorForLog(e, debuggable)}")
            AmuleSaveFolder.delete(applicationContext, uri)
            AmuleExportRegistry.forgetPending(amuleDir, signature)
            if (isNoSpaceError(e)) CopyResult.NoSpace else CopyResult.Failed
        }
    }

    /**
     * The name only in the private version: an elderly person's phone often lies
     * on the table, and what it downloads is no business of whoever walks by. With the notification
     * permission denied `notify` does nothing, and the list in Download says the same.
     */
    private fun notifyFileReady(entry: LedgerEntry) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val notificationId = fileReadyNotificationId(entry.signature, NOTIFICATION_ID)
        val opens = canOpenFile(entry.name, entry.mimeType)
        val viewIntent = AmuleMediaStore.viewIntent(entry.uri, entry.mimeType).takeIf { opens }
            ?.takeIf { it.resolveActivity(packageManager) != null }
        val tap = (viewIntent ?: openAppIntent())?.let {
            PendingIntent.getActivity(
                this,
                notificationId,
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val title = getString(
            if (viewIntent != null) R.string.amule_engine_file_ready_title_open else R.string.amule_engine_file_ready_title,
        )
        val publicVersion = Notification.Builder(this, FILE_READY_CHANNEL_ID)
            .setContentTitle(title)
            .setSmallIcon(R.drawable.amule_engine_notification_icon)
            .build()
        val notification = Notification.Builder(this, FILE_READY_CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(entry.name)
            .setSmallIcon(R.drawable.amule_engine_notification_icon)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .build()
        manager.notify(notificationId, notification)
    }

    /**
     * The app hosting the plugin, opened as from the launcher: the plugin does not know its
     * Activity. null if the package declares none: the notification stays, with no tap.
     */
    private fun openAppIntent(): Intent? = packageManager.getLaunchIntentForPackage(packageName)?.apply {
        flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
    }

    companion object {
        private const val TAG = "AmuleForegroundService"
        private const val CHANNEL_ID = "amule_engine_daemon"

        // Fixed, and it is the one [fileReadyNotificationId] avoids. Not 1: the notifications of the app
        // hosting the plugin share the same id space, and 1 is the first anyone
        // picks, which would replace the service's notification. Not an engine port: the
        // guard on ports written as numbers would flag it.
        private const val NOTIFICATION_ID = 0x4A11E

        // Stable string: changing it loses the choice the user made on this channel.
        private const val FILE_READY_CHANNEL_ID = "amule_engine_file_ready"

        // The intent has an explicit component: the action name just has to be ours.
        private const val ACTION_STOP = "amule.engine.action.STOP_DAEMON"
        private const val ACTION_SERVE = "amule.engine.action.SERVE"
        private const val ACTION_STOP_SHARING = "amule.engine.action.STOP_SHARING"
        private const val MAPPING_REMOVAL_BUDGET_SECONDS = 5L

        private const val COPY_CHECK_INTERVAL_MS = 5L * 60L * 1000L

        /** Called when the permission arrives after the service has already posted. */
        @Volatile
        internal var onNotificationsGranted: (() -> Unit)? = null

        /**
         * Turns sharing on with the service down (after a user stop, or never started): never through the
         * engine's start path. From the app in the foreground, where the system allows it.
         */
        fun serve(context: Context) {
            val appContext = context.applicationContext
            val intent = Intent(appContext, AmuleForegroundService::class.java).apply { action = ACTION_SERVE }
            try {
                appContext.startForegroundService(intent)
            } catch (e: Exception) {
                Log.w(TAG, "Starting the service for sharing failed: ${e.javaClass.simpleName}")
            }
        }

        /** Turns sharing off with the service up: the same path as the notification's action. */
        fun stopSharing(context: Context) {
            val appContext = context.applicationContext
            val intent = Intent(appContext, AmuleForegroundService::class.java).apply { action = ACTION_STOP_SHARING }
            try {
                appContext.startService(intent)
            } catch (e: Exception) {
                Log.w(TAG, "Stopping sharing through the service failed: ${e.javaClass.simpleName}")
                AmuleLanSharing.stopSharing(appContext)
            }
        }

        /** Explicit start: revokes a user stop. To be used for the restart action. */
        fun start(context: Context) {
            AmuleDaemonRunner.clearUserStop(context.applicationContext)
            launch(context.applicationContext)
        }

        /** The app's return: retries after a failure, never after a user stop. */
        fun startOnResume(context: Context) {
            val appContext = context.applicationContext
            if (shouldStartOnResume(AmuleDaemonRunner.isStoppedByUser(appContext))) {
                launch(appContext)
            } else {
                AmuleDaemonRunner.publishState()
            }
        }

        /** From an Activity in the foreground: goes through the same path as the notification. */
        fun stop(context: Context) {
            val appContext = context.applicationContext
            val intent = Intent(appContext, AmuleForegroundService::class.java).apply { action = ACTION_STOP }
            try {
                appContext.startService(intent)
            } catch (e: Exception) {
                Log.w(TAG, "Stop through the service failed: ${e.javaClass.simpleName}")
                AmuleDaemonRunner.requestStop(appContext)
                AmuleLanSharing.stopSharing(appContext)
            }
        }

        private fun launch(appContext: Context) {
            val intent = Intent(appContext, AmuleForegroundService::class.java)
            // Now and not when the service arrives: Dart reads the state earlier, and on the first
            // frame it would say «you stopped it» to whoever just opened the app.
            AmuleDaemonRunner.noteStartRequested(appContext)
            try {
                appContext.startForegroundService(intent)
            } catch (e: Exception) {
                // No fallback without a service: amuled in the background without a foreground would be
                // killed by the system mid-write, worse than not starting.
                Log.e(TAG, "Starting ForegroundService failed: ${describeErrorForLog(e, appContext.isDebuggable())}")
                AmuleDaemonRunner.reportServiceRefused(appContext)
            }
        }
    }
}
