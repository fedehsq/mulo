package amule.engine

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/*
 * The home sharing decisions that are not protocol: which Wi-Fi, when to listen, the
 * connection limits, amuled's bandwidth, the notification, the stored files.
 * No Android types: the shell (AmuleLanSharing, AmuleLanServer) converts and applies.
 */

// --- Wi-Fi network (§4.1, §4.2) ------------------------------------------------------------

/** A route of `LinkProperties.getRoutes()`: the gateway as `hostAddress` writes it. */
internal data class RouteFact(val isDefaultRoute: Boolean, val gateway: String?)

/** The Wi-Fi network's `LinkProperties` facts, in plain types: the addresses as text. */
internal data class WifiLinkFacts(
    val apiLevel: Int,
    /** `"address/prefix"`, IPv4 and IPv6 mixed, in any order. */
    val linkAddresses: List<String>,
    val routes: List<RouteFact>,
    val dhcpServer: String?,
    val dnsServers: List<String>,
    val domains: String?,
)

/** The Wi-Fi network with an IPv4: where to listen and how to recognise it. */
internal data class WifiNetwork(
    val bindAddress: String,
    /** `"a.b.c.d/n"`, host bits zeroed: it reaches Dart too. */
    val wifiPrefix: String,
    val canonical: String,
    val networkId: String,
)

/**
 * §4.1 and §4.2. The numerically lowest of the IPv4 addresses (the order is not guaranteed),
 * and the network id from `LinkProperties` alone: no SSID, which would need location.
 *
 * @return null if the network has no IPv4 (`noIpv4`)
 */
internal fun wifiNetworkOf(facts: WifiLinkFacts): WifiNetwork? {
    val ipv4 = facts.linkAddresses.mapNotNull { text ->
        val address = parseIpv4(text.substringBefore('/')) ?: return@mapNotNull null
        val length = text.substringAfter('/', "").toIntOrNull()?.takeIf { it in 0..32 } ?: return@mapNotNull null
        address to length
    }
    val (address, length) = ipv4.minByOrNull { it.first } ?: return null
    val prefix = "${formatIpv4(address and ipv4Mask(length))}/$length"
    val gateway = facts.routes.firstOrNull { route ->
        route.isDefaultRoute && route.gateway?.let(::parseIpv4)?.let { it != 0L } == true
    }?.gateway.orEmpty()
    val dhcp = facts.dhcpServer?.takeIf { facts.apiLevel >= 30 }?.let(::parseIpv4)?.takeIf { it != 0L }
        ?.let(::formatIpv4).orEmpty()
    val dns = facts.dnsServers.mapNotNull(::parseIpv4).distinct().sorted().joinToString(",", transform = ::formatIpv4)
    val canonical = listOf(prefix, gateway, dhcp, dns, facts.domains.orEmpty()).joinToString("\n")
    val networkId = lanHex(sha256("amule-lan-net-v1\n$canonical".toByteArray(Charsets.UTF_8)))
    return WifiNetwork(formatIpv4(address), prefix, canonical, networkId)
}

// --- When to listen (§5.1) -----------------------------------------------------------------

internal enum class LanPauseReason { OFF, SERVICE_STOPPED, NO_WIFI, NO_IPV4, UNKNOWN_NETWORK, BIND_FAILED }

internal data class LanListenerFacts(
    /** `lanShare` in the config: without it, the feature does not exist for this app. */
    val configured: Boolean,
    val sharingWanted: Boolean,
    /** The service is in the foreground. */
    val foreground: Boolean,
    val wifiUp: Boolean,
    val network: WifiNetwork?,
    val known: Boolean,
    val pairingPending: Boolean,
    /** The last attempt on this address could not open the port. */
    val bindFailed: Boolean,
)

internal sealed interface LanListenerDecision {
    data class Listen(val address: String, val registerNsd: Boolean) : LanListenerDecision

    data class Off(val reason: LanPauseReason) : LanListenerDecision
}

/**
 * On an unknown network it listens only for a pending pairing, and without an mDNS
 * announcement: it is the pairing that makes the network known.
 */
internal fun decideLanListener(facts: LanListenerFacts): LanListenerDecision = when {
    !facts.configured || !facts.sharingWanted -> LanListenerDecision.Off(LanPauseReason.OFF)
    !facts.foreground -> LanListenerDecision.Off(LanPauseReason.SERVICE_STOPPED)
    !facts.wifiUp -> LanListenerDecision.Off(LanPauseReason.NO_WIFI)
    facts.network == null -> LanListenerDecision.Off(LanPauseReason.NO_IPV4)
    !facts.known && !facts.pairingPending -> LanListenerDecision.Off(LanPauseReason.UNKNOWN_NETWORK)
    facts.bindFailed -> LanListenerDecision.Off(LanPauseReason.BIND_FAILED)
    else -> LanListenerDecision.Listen(facts.network.bindAddress, registerNsd = facts.known)
}

/**
 * The reason that reaches Dart: never null when not listening. A decision to listen without an
 * open server means opening it failed, whether the port or the TLS key.
 */
internal fun lanReasonOf(listening: Boolean, decision: LanListenerDecision): LanPauseReason? = when {
    listening -> null
    decision is LanListenerDecision.Off -> decision.reason
    else -> LanPauseReason.BIND_FAILED
}

/**
 * A response keeps the connection alive only for an authenticated client: a stranger would
 * hold one of the four unauthenticated slots forever, and the paired clients, who come in
 * through them, would find no room.
 */
internal fun lanKeepsConnection(requestWantsClose: Boolean, authenticated: Boolean): Boolean =
    !requestWantsClose && authenticated

// --- Pairing on the phone (§6.3) -----------------------------------------------------------

internal enum class PairingOutcome {
    PAIRED, UNAVAILABLE, SHARING_OFF, SERVICE_STOPPED, BIND_FAILED, NO_WIFI, NO_IPV4, NOT_SAME_NETWORK,
    ANNOUNCE_FAILED, EXPIRED, CANCELLED,
}

internal const val PAIRING_LIFETIME_MS = 120_000L
internal const val PAIRING_AFTER_ANNOUNCE_MS = 30_000L

/**
 * The conditions that fail `beginPairing` at once, with no announce: the same rows as
 * `decidePairingOffer`, checked again here because the network changes between the screen and
 * the tap. A port that does not open is found only by trying (`bindFailed`, later).
 *
 * @return null if it can proceed
 */
internal fun pairingPreconditionFailure(
    configured: Boolean,
    sharingWanted: Boolean,
    foreground: Boolean,
    wifiUp: Boolean,
    network: WifiNetwork?,
    host: String,
): PairingOutcome? = when {
    !configured -> PairingOutcome.UNAVAILABLE
    !sharingWanted -> PairingOutcome.SHARING_OFF
    !foreground -> PairingOutcome.SERVICE_STOPPED
    !wifiUp -> PairingOutcome.NO_WIFI
    network == null -> PairingOutcome.NO_IPV4
    !ipv4InPrefix(host, network.wifiPrefix) -> PairingOutcome.NOT_SAME_NETWORK
    else -> null
}

/**
 * After an accepted announce at most 30 s are left for the claim, counted from when the
 * announce was sent: that is when the client can claim.
 */
internal fun pairingExpiryAfterAnnounce(expiresAtMs: Long, announcedAtMs: Long): Long =
    minOf(expiresAtMs, announcedAtMs + PAIRING_AFTER_ANNOUNCE_MS)

// --- Limits (§10) --------------------------------------------------------------------------

internal const val LAN_MAX_UNAUTHENTICATED = 4
internal const val LAN_MAX_UNAUTHENTICATED_PER_IP = 2
internal const val LAN_MAX_AUTHENTICATED = 8
internal const val LAN_HANDSHAKE_AND_HEAD_MS = 10_000L
internal const val LAN_IDLE_KEEP_ALIVE_MS = 30_000
internal const val LAN_WRITE_STALL_MS = 60_000L

/** A connection just accepted: whoever is not yet authenticated has a small budget. */
internal fun admitUnauthenticated(total: Int, fromSameAddress: Int): Boolean =
    total < LAN_MAX_UNAUTHENTICATED && fromSameAddress < LAN_MAX_UNAUTHENTICATED_PER_IP

internal fun admitAuthenticated(total: Int): Boolean = total < LAN_MAX_AUTHENTICATED

/**
 * A request that hit an unexpected exception gets `internal_error` (§10) only if it was read
 * and no byte of its response went out: after that a `500` would be read as the rest of the
 * response. Before it the connection closed with nothing, and the client could not tell a bug
 * from a dropped network.
 */
internal fun lanInternalErrorWanted(requestRead: Boolean, responseStarted: Boolean): Boolean =
    requestRead && !responseStarted

internal enum class StreamAdmission { ADMIT, ADMIT_CLOSING_OLDEST, TOO_MANY }

/**
 * Two streams per client, four in all. A third from the same client closes its oldest instead
 * of being refused: mpv reloads at every seek, and its earlier connection may not have closed
 * yet.
 */
internal fun admitStream(ofClient: Int, total: Int): StreamAdmission = when {
    ofClient >= LAN_MAX_STREAMS_PER_CLIENT -> StreamAdmission.ADMIT_CLOSING_OLDEST
    total >= LAN_MAX_STREAMS_TOTAL -> StreamAdmission.TOO_MANY
    else -> StreamAdmission.ADMIT
}

/** No limit on the total time (phase 2 holds reads): only on a stalled write. */
internal fun writeStalled(writingSinceMs: Long?, nowMs: Long): Boolean =
    writingSinceMs != null && nowMs - writingSinceMs >= LAN_WRITE_STALL_MS

// --- Service (§5.2, §5.3, §5.4) ------------------------------------------------------------

/** The service is needed while the engine or sharing is wanted. */
internal fun serviceNeeded(engineWanted: Boolean, sharingWanted: Boolean): Boolean = engineWanted || sharingWanted

/** With the engine suspended the locks are still held for a stream in progress. */
internal fun locksWanted(engineRunning: Boolean, suspended: Boolean, activeStreams: Int): Boolean =
    (engineRunning && !suspended) || activeStreams > 0

internal enum class SharingShown { NONE, ON, PAUSED }

/** The sharing line in the service notification: see [serviceNotificationOf]. */
internal fun sharingShownOf(configured: Boolean, sharingWanted: Boolean, listening: Boolean): SharingShown = when {
    !configured || !sharingWanted -> SharingShown.NONE
    listening -> SharingShown.ON
    else -> SharingShown.PAUSED
}

// --- amuled's bandwidth during a stream (§5.5) ---------------------------------------------

internal enum class UploadTrigger { STREAM_STARTED, IDLE_60S, ENGINE_READY }

internal data class BandwidthLimits(val down: Int, val up: Int)

internal data class UploadRecord(val previousUp: Int, val applied: BandwidthLimits)

internal sealed interface UploadAction {
    data object None : UploadAction

    /** First [record] is written, then the upload is set to [patchUp]. */
    data class Lower(val record: UploadRecord, val patchUp: Int) : UploadAction

    /** The upload is put back to [patchUp], then the record is deleted. */
    data class Restore(val patchUp: Int) : UploadAction

    /** Someone changed the limits meanwhile: the record is deleted, nothing more. */
    data object Forget : UploadAction
}

internal const val UPLOAD_IDLE_RESTORE_MS = 60_000L

/**
 * @param prefs the limits read from amuleapi, null if the login is refused or does not answer
 */
internal fun decideUpload(
    trigger: UploadTrigger,
    activeStreams: Int,
    engineActive: Boolean,
    prefs: BandwidthLimits?,
    record: UploadRecord?,
    capKibps: Int,
): UploadAction = when (trigger) {
    UploadTrigger.STREAM_STARTED -> when {
        !engineActive || record != null || prefs == null -> UploadAction.None
        prefs.up != 0 && prefs.up <= capKibps -> UploadAction.None
        else -> UploadAction.Lower(UploadRecord(prefs.up, BandwidthLimits(prefs.down, capKibps)), capKibps)
    }
    UploadTrigger.IDLE_60S, UploadTrigger.ENGINE_READY -> when {
        record == null || activeStreams > 0 || !engineActive || prefs == null -> UploadAction.None
        prefs == record.applied -> UploadAction.Restore(record.previousUp)
        else -> UploadAction.Forget
    }
}

/**
 * Whether reading the limits is worth it: a login costs a slot in amuleapi's limiter, which
 * Dart shares, so when the decision would be «nothing» anyway it does not ask. After a refused
 * login it does not ask again until amuled's next start: mpv reopens the stream at every seek,
 * and each opening would be one more refused login (5 in 60 s block the address for 5
 * minutes, the app's too).
 *
 * @param loginRefused amuleapi has refused our login since amuled started
 */
internal fun uploadNeedsPrefs(
    trigger: UploadTrigger,
    activeStreams: Int,
    engineActive: Boolean,
    record: UploadRecord?,
    loginRefused: Boolean,
): Boolean = !loginRefused && when (trigger) {
    UploadTrigger.STREAM_STARTED -> engineActive && record == null
    UploadTrigger.IDLE_60S, UploadTrigger.ENGINE_READY -> engineActive && record != null && activeStreams == 0
}

/**
 * When to try a failed restore once more, or null for never. A restore fails when the limits
 * cannot be read or the `PATCH` is not accepted (amuleapi busy, or the login limiter's `429`
 * block), and the record stays: without a second attempt the upload would stay lowered until
 * amuled's next start. One retry only (the limiter counts every login, and Dart shares it), at
 * the end of the login block if one is known, never sooner than [UPLOAD_IDLE_RESTORE_MS].
 * Not with a stream open (its end schedules the restore), with the engine gone (its next start
 * restores) or after a refused login (no login until that start).
 *
 * @param recordLeft the record is still there after the attempt
 * @param blockedUntilMs the end of the login block, on the same clock as [nowMs]
 */
internal fun uploadRestoreRetryDelayMs(
    trigger: UploadTrigger,
    alreadyRetried: Boolean,
    recordLeft: Boolean,
    activeStreams: Int,
    engineActive: Boolean,
    loginRefused: Boolean,
    blockedUntilMs: Long?,
    nowMs: Long,
): Long? = when {
    trigger == UploadTrigger.STREAM_STARTED || alreadyRetried -> null
    !recordLeft || activeStreams > 0 || !engineActive || loginRefused -> null
    else -> maxOf(UPLOAD_IDLE_RESTORE_MS, (blockedUntilMs ?: nowMs) - nowMs)
}

/** The body of `GET /api/v1/preferences`: null if it does not have the expected shape. */
internal fun parseBandwidthLimits(body: String): BandwidthLimits? = try {
    val connection = JSONObject(body).getJSONObject("connection")
    BandwidthLimits(
        down = connection.getInt("max_download_kibibytes_per_second"),
        up = connection.getInt("max_upload_kibibytes_per_second"),
    )
} catch (_: JSONException) {
    null
}

/** The upload only: the download stays as it is. */
internal fun uploadPatchJson(up: Int): String =
    JSONObject().put("connection", JSONObject().put("max_upload_kibibytes_per_second", up)).toString()

internal fun loginJson(password: String): String = JSONObject().put("password", password).toString()

/** What to do after a response to `POST /api/v1/auth/login`. */
internal enum class LoginOutcome {
    /** The token is in the body. */
    ACCEPTED,

    /** The password is wrong: no more attempts until amuled's next start. */
    REFUSED,

    /** A 429, a 5xx, an unexpected status: like a dropped connection, retried at the next occasion. */
    RETRY_LATER,
}

/**
 * Only 401 and 403 say the password is wrong: a 429 or a 503 is transient, and stopping for
 * good on one of them would turn off the notification's speeds and the restore of the lowered
 * bandwidth until amuled's next start.
 */
internal fun loginOutcomeOf(status: Int): LoginOutcome = when (status) {
    200 -> LoginOutcome.ACCEPTED
    401, 403 -> LoginOutcome.REFUSED
    else -> LoginOutcome.RETRY_LATER
}

/**
 * amuleapi's login block when the limiter answers `429` and its `Retry-After` is missing or not
 * a number of seconds: the block upstream declares (docs/vendor/amule.md).
 */
internal const val LOGIN_BLOCK_FALLBACK_MS = 300_000L

/**
 * Until when not to log in after a login reply, on a monotonic clock; null when nothing
 * blocks. Only a `429` blocks: the limiter is armed, every attempt before `Retry-After` passes
 * is refused again, and the speeds read every 5 s made some sixty of them in one block.
 *
 * @param retryAfter the header as sent: delta-seconds only (what a limiter sends); an
 *   HTTP-date or garbage takes [LOGIN_BLOCK_FALLBACK_MS]
 */
internal fun loginBlockedUntilMs(status: Int, retryAfter: String?, nowMs: Long): Long? {
    if (status != 429) return null
    val seconds = retryAfter?.trim()?.toLongOrNull()?.takeIf { it >= 0 }
    return nowMs + (seconds?.times(1_000L) ?: LOGIN_BLOCK_FALLBACK_MS)
}

internal fun parseLoginToken(body: String): String? = try {
    JSONObject(body).optString("token").takeIf { it.isNotEmpty() }
} catch (_: JSONException) {
    null
}

internal fun serializeUploadRecord(record: UploadRecord): String =
    JSONObject()
        .put("previousUp", record.previousUp)
        .put("applied", JSONObject().put("down", record.applied.down).put("up", record.applied.up))
        .toString()

/** An unreadable record counts as no record: what to put back is no longer known. */
internal fun parseUploadRecord(text: String): UploadRecord? = try {
    val json = JSONObject(text)
    val applied = json.getJSONObject("applied")
    UploadRecord(json.getInt("previousUp"), BandwidthLimits(applied.getInt("down"), applied.getInt("up")))
} catch (_: JSONException) {
    null
}

// --- Stored files (§4.2, §7) ---------------------------------------------------------------

internal data class KnownNetwork(val id: String, val addedAtMs: Long)

internal fun serializeLanClients(clients: List<LanClientRecord>): String {
    val array = JSONArray()
    for (client in clients) {
        array.put(
            JSONObject()
                .put("id", client.id)
                .put("name", client.name)
                .put("tokenSha256", client.tokenSha256)
                .put("pairedAtMs", client.pairedAtMs),
        )
    }
    return JSONObject().put("clients", array).toString()
}

/**
 * An unreadable file counts as no clients: each will have to pair again, which is better than
 * a token accepted by mistake. A truncated entry is skipped.
 */
internal fun parseLanClients(text: String): List<LanClientRecord> = try {
    val array = JSONObject(text).getJSONArray("clients")
    (0 until array.length()).mapNotNull { index ->
        try {
            val item = array.getJSONObject(index)
            LanClientRecord(
                id = item.getString("id"),
                name = item.getString("name"),
                tokenSha256 = item.getString("tokenSha256").takeIf { lanBytesOfHex(it)?.size == 32 } ?: return@mapNotNull null,
                pairedAtMs = item.getLong("pairedAtMs"),
            )
        } catch (_: JSONException) {
            null
        }
    }
} catch (_: JSONException) {
    emptyList()
}

internal fun serializeKnownNetworks(networks: List<KnownNetwork>): String {
    val array = JSONArray()
    for (network in networks) array.put(JSONObject().put("id", network.id).put("addedAtMs", network.addedAtMs))
    return JSONObject().put("networks", array).toString()
}

internal fun parseKnownNetworks(text: String): List<KnownNetwork> = try {
    val array = JSONObject(text).getJSONArray("networks")
    (0 until array.length()).mapNotNull { index ->
        try {
            val item = array.getJSONObject(index)
            KnownNetwork(item.getString("id"), item.getLong("addedAtMs"))
        } catch (_: JSONException) {
            null
        }
    }
} catch (_: JSONException) {
    emptyList()
}

/** A network already known is not added twice: the date of the first time stays. */
internal fun withKnownNetwork(networks: List<KnownNetwork>, id: String, nowMs: Long): List<KnownNetwork> =
    if (networks.any { it.id == id }) networks else networks + KnownNetwork(id, nowMs)
