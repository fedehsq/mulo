package amule.engine

import android.content.Context
import android.util.Log
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * The speeds and active downloads of the ongoing notification: every 5 s `GET /api/v1/status`
 * and `GET /api/v1/downloads`, through [AmuleApiSession]. When to read is the service's call
 * ([transferPollWanted]); what to read, [parseTransferSample]. Only the effect lives here.
 *
 * Its own thread: a slow read must not hold up the bandwidth policy during a stream, nor the
 * other way round.
 */
internal object AmuleTransferStats {
    private const val TAG = "AmuleTransferStats"

    // Without `status` amuleapi excludes finished ones; without `limit` it would give only the first page.
    private const val DOWNLOADS_PATH = "/api/v1/downloads?limit=1000000000"

    private val executor = Executors.newSingleThreadScheduledExecutor { runnable ->
        Thread(runnable, "amule-transfer-stats").apply { isDaemon = true }
    }
    private var polling: ScheduledFuture<*>? = null

    /** Every read, null if it failed: called from the reads' thread. */
    @Volatile
    var onSample: ((TransferSample?) -> Unit)? = null

    @Synchronized
    fun start(context: Context) {
        if (polling != null) return
        val appContext = context.applicationContext
        polling = try {
            executor.scheduleWithFixedDelay({ poll(appContext) }, 0L, TRANSFER_POLL_INTERVAL_MS, TimeUnit.MILLISECONDS)
        } catch (_: RejectedExecutionException) {
            null
        }
    }

    /** A read already started still finishes: whoever receives it checks whether it still wants it. */
    @Synchronized
    fun stop() {
        polling?.cancel(false)
        polling = null
    }

    private fun poll(context: Context) {
        // An exception here would stop `scheduleWithFixedDelay`'s repetition for good.
        val sample = try {
            read(context)
        } catch (e: Exception) {
            Log.w(TAG, "Speeds not read: ${e.javaClass.simpleName}")
            null
        }
        onSample?.invoke(sample)
    }

    private fun read(context: Context): TransferSample? {
        val port = AmuleEngineConfigStore.load(context)?.apiPort ?: return null
        val status = AmuleApiSession.authorized(context, port, "GET", "/api/v1/status", null)
            ?.takeIf { it.status == 200 } ?: return null
        val downloads = AmuleApiSession.authorized(context, port, "GET", DOWNLOADS_PATH, null)
            ?.takeIf { it.status == 200 } ?: return null
        return parseTransferSample(status.body, downloads.body)
    }
}
