package amule.engine

import android.content.Context
import android.util.Log
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Lowers amuled's upload while a stream goes to another device, and puts it back afterwards
 * (§5.5 of docs/plans/home_streaming_protocol.md). Kotlin does it because while the phone
 * serves there may be no Dart. The decision is [decideUpload]; only the effects are here.
 *
 * It talks to amuleapi through [AmuleApiSession], the token it shares with the notification's
 * speeds. One attempt per occasion, plus one retry of a failed restore
 * ([uploadRestoreRetryDelayMs]): the login limiter is per address, and Dart shares it.
 */
internal object AmuleLanUpload {
    private const val TAG = "AmuleLanUpload"
    private const val RECORD_FILE = "amule_engine_lan_upload.json"
    private const val READY_PROBE_INTERVAL_MS = 2_000L
    private const val READY_PROBE_ATTEMPTS = 30

    private val executor = Executors.newSingleThreadScheduledExecutor { runnable ->
        Thread(runnable, "amule-lan-upload").apply { isDaemon = true }
    }
    private var idleRestore: ScheduledFuture<*>? = null
    private var lastPhase: EnginePhase? = null

    /** The record exists: the upload is (or was, if the engine stopped) lowered. */
    @Volatile
    var lowered: Boolean = false
        private set

    /** Who shows the state: sharing, which passes it to Dart. */
    @Volatile
    var onLoweredChanged: (() -> Unit)? = null

    private fun recordFile(context: Context) = File(context.applicationContext.noBackupFilesDir, RECORD_FILE)

    fun load(context: Context) {
        submit { readRecord(context) }
    }

    /** From the server, at every change: only the step 0 → 1 and the return to 0 count. */
    fun onStreamsChanged(context: Context, previous: Int, current: Int) {
        submit {
            if (previous == 0 && current > 0) {
                idleRestore?.cancel(false)
                idleRestore = null
                run(context, UploadTrigger.STREAM_STARTED)
            } else if (previous > 0 && current == 0) {
                idleRestore?.cancel(false)
                idleRestore = try {
                    executor.schedule({ run(context, UploadTrigger.IDLE_60S) }, UPLOAD_IDLE_RESTORE_MS, TimeUnit.MILLISECONDS)
                } catch (_: RejectedExecutionException) {
                    null
                }
            }
        }
    }

    /**
     * At every change of the engine's state: when amuled comes alive, wait for amuleapi to
     * answer, then try to restore an upload left lowered (a kill or a user stop halfway).
     */
    fun onEngineStateChanged(context: Context) {
        submit {
            val phase = AmuleDaemonRunner.currentPhase()
            val becameRunning = phase == EnginePhase.RUNNING && lastPhase != EnginePhase.RUNNING
            lastPhase = phase
            // A new amuled has a new amuleapi: the earlier token is no longer valid.
            if (becameRunning) AmuleApiSession.reset()
            if (becameRunning && readRecord(context) != null) waitForApiThenRestore(context, READY_PROBE_ATTEMPTS)
        }
    }

    private fun waitForApiThenRestore(context: Context, attemptsLeft: Int) {
        if (AmuleDaemonRunner.currentPhase() != EnginePhase.RUNNING) return
        if (AmuleApiSession.apiAnswers(context)) {
            run(context, UploadTrigger.ENGINE_READY)
            return
        }
        if (attemptsLeft <= 1) return
        try {
            executor.schedule({ waitForApiThenRestore(context, attemptsLeft - 1) }, READY_PROBE_INTERVAL_MS, TimeUnit.MILLISECONDS)
        } catch (_: RejectedExecutionException) {
        }
    }

    /** @param retried this is already the one retry of a failed restore: see [uploadRestoreRetryDelayMs]. */
    private fun run(context: Context, trigger: UploadTrigger, retried: Boolean = false) {
        val config = AmuleEngineConfigStore.load(context) ?: return
        val cap = config.lanShare?.streamUploadCapKibps ?: return
        val record = readRecord(context)
        val activeStreams = AmuleLanSharing.activeStreams
        val engineActive = AmuleDaemonRunner.currentPhase() == EnginePhase.RUNNING
        val prefs = if (uploadNeedsPrefs(trigger, activeStreams, engineActive, record, AmuleApiSession.loginRefused)) readLimits(context, config.apiPort) else null
        when (val action = decideUpload(trigger, activeStreams, engineActive, prefs, record, cap)) {
            UploadAction.None -> Unit
            is UploadAction.Lower -> {
                // The record first: a kill after the PATCH must find what to put back.
                writeRecord(context, action.record)
                if (!patchUpload(context, config.apiPort, action.patchUp)) {
                    Log.i(TAG, "Upload not lowered: the record stays, restored at the next start or in 60 s")
                }
            }
            is UploadAction.Restore -> {
                if (patchUpload(context, config.apiPort, action.patchUp)) deleteRecord(context)
            }
            UploadAction.Forget -> deleteRecord(context)
        }
        val retryDelayMs = uploadRestoreRetryDelayMs(
            trigger = trigger,
            alreadyRetried = retried,
            recordLeft = readRecord(context) != null,
            activeStreams = AmuleLanSharing.activeStreams,
            engineActive = AmuleDaemonRunner.currentPhase() == EnginePhase.RUNNING,
            loginRefused = AmuleApiSession.loginRefused,
            blockedUntilMs = AmuleApiSession.loginBlockedUntilMs,
            nowMs = AmuleApiSession.nowMs(),
        ) ?: return
        Log.i(TAG, "Upload not restored: one more attempt in ${retryDelayMs / 1_000} s")
        // In idleRestore, so that a stream starting meanwhile cancels it like the idle restore.
        idleRestore?.cancel(false)
        idleRestore = try {
            executor.schedule({ run(context, UploadTrigger.IDLE_60S, retried = true) }, retryDelayMs, TimeUnit.MILLISECONDS)
        } catch (_: RejectedExecutionException) {
            null
        }
    }

    private fun readLimits(context: Context, apiPort: Int): BandwidthLimits? {
        val reply = AmuleApiSession.authorized(context, apiPort, "GET", "/api/v1/preferences", null) ?: return null
        return if (reply.status == 200) parseBandwidthLimits(reply.body) else null
    }

    private fun patchUpload(context: Context, apiPort: Int, up: Int): Boolean {
        val reply = AmuleApiSession.authorized(context, apiPort, "PATCH", "/api/v1/preferences", uploadPatchJson(up)) ?: return false
        return reply.status in 200..299
    }

    private fun readRecord(context: Context): UploadRecord? {
        val file = recordFile(context)
        val record = if (file.exists()) parseUploadRecord(file.readText()) else null
        setLowered(record != null)
        return record
    }

    private fun writeRecord(context: Context, record: UploadRecord) {
        AmuleDaemonRunner.writeAtomically(recordFile(context), serializeUploadRecord(record).toByteArray(Charsets.UTF_8))
        setLowered(true)
    }

    private fun deleteRecord(context: Context) {
        recordFile(context).delete()
        setLowered(false)
    }

    private fun setLowered(value: Boolean) {
        if (lowered == value) return
        lowered = value
        onLoweredChanged?.invoke()
    }

    private fun submit(task: () -> Unit) {
        try {
            executor.execute {
                try {
                    task()
                } catch (e: Exception) {
                    Log.w(TAG, "Upload policy not applied: ${e.javaClass.simpleName}")
                }
            }
        } catch (_: RejectedExecutionException) {
        }
    }
}
