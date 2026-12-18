package amule.engine

import android.content.Context
import android.util.Log
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket

/**
 * amuleapi's third client, after Dart's and the MCP server: a token of its own, obtained with
 * [AmuleSecretStore]'s password only once amuleapi has applied it. Used by the bandwidth policy
 * during a stream ([AmuleLanUpload]) and by the notification's speeds ([AmuleTransferStats]):
 * one token and one block after a refused login, because the login limiter is per address,
 * and Dart shares it (5 refusals in 60 s block the address for 5 minutes, for the app too).
 *
 * The two users run on different executors. The monitor guards only [token], [refused] and
 * [blockedUntilMs], never an HTTP exchange: a slow speeds read must not hold up the bandwidth
 * policy. Two concurrent logins are possible and harmless (the last token wins); a login
 * started before a [reset] writes nothing, thanks to [generation].
 */
internal object AmuleApiSession {
    private const val TAG = "AmuleApiSession"
    private const val API_HOST = "127.0.0.1"

    private var token: String? = null

    // A refused login stops the attempts until amuled's next start: see [uploadNeedsPrefs].
    private var refused = false

    // A 429 from the limiter: no login before this, on [nowMs]'s clock. See [loginBlockedUntilMs].
    private var blockedUntilMs: Long? = null

    // Grows at every [reset]: the outcome of a login started with an earlier amuled is discarded.
    private var generation = 0

    /** amuleapi has refused our login since amuled started. */
    val loginRefused: Boolean
        @Synchronized get() = refused

    /** The end of the current login block, on [nowMs]'s clock; null if there is none. */
    val loginBlockedUntilMs: Long?
        @Synchronized get() = blockedUntilMs

    /** A new amuled has a new amuleapi: the previous token is no longer valid. */
    @Synchronized
    fun reset() {
        token = null
        refused = false
        blockedUntilMs = null
        generation++
    }

    /**
     * A 401 on a protected call: one new login only, then give up. After a refused login it
     * does not even try: every attempt would count in the limiter.
     */
    fun authorized(context: Context, apiPort: Int, method: String, path: String, body: String?): HttpReply? {
        repeat(2) {
            val (current, started) = synchronized(this) {
                if (refused) return null
                token to generation
            }
            val used = current ?: login(context, apiPort, started) ?: return null
            val reply = exchange(apiPort, method, path, body, "Bearer $used") ?: return null
            if (reply.status != 401) return reply
            synchronized(this) { if (token == used) token = null }
        }
        return null
    }

    private fun login(context: Context, apiPort: Int, started: Int): String? {
        synchronized(this) {
            val until = blockedUntilMs
            if (until != null && nowMs() < until) return null
        }
        val secrets = AmuleSecretStore.loadOrCreate(context)
        // Before amuleapi has applied it the password is refused, and every refusal counts.
        if (!secrets.apiApplied) return null
        val reply = exchange(apiPort, "POST", "/api/v1/auth/login?include_token=true", loginJson(secrets.apiPassword), null)
            ?: return null
        when (loginOutcomeOf(reply.status)) {
            LoginOutcome.ACCEPTED -> Unit
            LoginOutcome.REFUSED -> {
                Log.i(TAG, "amuleapi login refused (${reply.status}): nothing until the next start")
                synchronized(this) { if (generation == started) refused = true }
                return null
            }
            LoginOutcome.RETRY_LATER -> {
                val until = loginBlockedUntilMs(reply.status, reply.retryAfter, nowMs())
                Log.i(TAG, "amuleapi login failed (${reply.status}): retrying ${if (until == null) "at the next occasion" else "once the block passes"}")
                synchronized(this) { if (generation == started) blockedUntilMs = until }
                return null
            }
        }
        val fresh = parseLoginToken(reply.body) ?: return null
        synchronized(this) { if (generation == started) token = fresh }
        return fresh
    }

    // Monotonic: a clock the person sets must not shorten or stretch the block.
    fun nowMs(): Long = System.nanoTime() / 1_000_000L

    private fun exchange(apiPort: Int, method: String, path: String, body: String?, authorization: String?): HttpReply? =
        try {
            rawHttpExchange(
                url = "http://$API_HOST:$apiPort$path",
                method = method,
                extraHeaders = buildMap {
                    put("Accept", "application/json")
                    if (body != null) put("Content-Type", "application/json")
                    if (authorization != null) put("Authorization", authorization)
                },
                body = body.orEmpty(),
                connectTimeoutMs = 3_000,
                readTimeoutMs = 5_000,
                totalDeadlineMs = 8_000L,
            )
        } catch (e: IOException) {
            Log.i(TAG, "amuleapi does not answer: ${e.javaClass.simpleName}")
            null
        }

    /** amuleapi's port accepts connections: no login, no limiter. */
    fun apiAnswers(context: Context): Boolean {
        val port = AmuleEngineConfigStore.load(context)?.apiPort ?: return false
        return try {
            Socket().use { it.connect(InetSocketAddress(API_HOST, port), 1_000) }
            true
        } catch (_: IOException) {
            false
        }
    }
}
