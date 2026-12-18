package amule.engine

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.SecureRandom
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/** The state that reaches Dart (`LanSharing`, §13). */
internal data class LanSharingView(
    val available: Boolean,
    val enabled: Boolean,
    val listening: Boolean,
    val reason: LanPauseReason?,
    val wifiPrefix: String?,
    val onKnownNetwork: Boolean,
    val port: Int?,
    val uploadLowered: Boolean,
)

/** A device playing a file: the app's banner and the notification (§13). */
internal data class LanPlaybackView(val clientId: String, val clientName: String, val fileName: String)

/**
 * Home sharing on the phone (docs/plans/home_streaming_protocol.md): the person's choice, the
 * Wi-Fi, the known networks, the paired clients, the pending pairing, the server and its mDNS
 * announcement. The decisions are in AmuleLanDecisions and AmuleLanProtocol; here the effects,
 * all on one thread ([executor]) except what the server asks while serving, guarded by
 * [lock].
 *
 * It lives with the process, like [AmuleDaemonRunner]: the service turns it on and off, the
 * bridge reads it. It works without Dart too (a sticky restart).
 */
internal object AmuleLanSharing : LanBackend {
    private const val TAG = "AmuleLanSharing"
    private const val PREFS_NAME = "amule_engine_lan"
    private const val PREF_WANTED = "sharing_wanted"
    private const val CLIENTS_FILE = "amule_engine_lan_clients.json"
    private const val NETWORKS_FILE = "amule_engine_lan_networks.json"
    private const val ANNOUNCE_TIMEOUT_MS = 10_000

    private val executor = Executors.newSingleThreadScheduledExecutor { runnable ->
        Thread(runnable, "amule-lan").apply { isDaemon = true }
    }

    // Separate: an announce waits up to 10 s for a computer that may not answer.
    private val announcer = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "amule-lan-announce").apply { isDaemon = true }
    }
    private val random = SecureRandom()
    private val lock = Any()

    /** The bridge: sharing state, client list and who is playing. */
    internal val listeners = ListenerSet()

    /** The service: notification and locks depend on sharing and on the streams. */
    @Volatile
    var onServiceStateChanged: (() -> Unit)? = null

    @Volatile
    private var appContext: Context? = null

    @Volatile
    private var foreground = false

    @Volatile
    private var wifiUp = false

    @Volatile
    private var wifiNetwork: WifiNetwork? = null
    private var androidNetwork: Network? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    @Volatile
    private var identity: LanIdentity? = null

    @Volatile
    private var server: AmuleLanServer? = null
    private var serverAddress: String? = null
    private var serverPort: Int? = null
    private var bindFailedAddress: String? = null
    private var nsdListener: NsdManager.RegistrationListener? = null

    @Volatile
    private var streams = 0

    @Volatile
    private var fileIndex: Map<String, Pair<LanFileEntry, File>> = emptyMap()

    // Under [lock]: a connection's thread reads and writes them too.
    private var clients: List<LanClientRecord>? = null
    private var networks: List<KnownNetwork>? = null
    private var pending: PendingPairing? = null

    // Under [lock] too: who is playing what (see [lanPlaybacksOf]) and whose playback the
    // phone stopped (see [lanBlockedAfter]).
    private var streamFacts: List<LanStreamFact> = emptyList()
    private var lingering: Map<LanStreamFact, Long> = emptyMap()
    private var shownPlaybacks: List<LanStreamFact> = emptyList()
    private var blocked: Set<String> = emptySet()
    private var lingerExpiry: ScheduledFuture<*>? = null

    private class PendingPairing(
        val secret: ByteArray,
        val name: String,
        val host: String,
        val port: Int,
        var expiresAtMs: Long,
        val callback: (PairingOutcome) -> Unit,
    ) {
        var expiry: ScheduledFuture<*>? = null
    }

    val activeStreams: Int get() = streams

    private fun context(context: Context): Context = context.applicationContext.also { appContext = it }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private fun configOf(context: Context): LanShareConfig? = AmuleEngineConfigStore.load(context)?.lanShare

    /** The person's choice, stored like the user's stop: it holds without Dart too. */
    fun isWanted(context: Context): Boolean =
        configOf(context) != null && prefs(context).getBoolean(PREF_WANTED, false)

    // --- From the service ----------------------------------------------------------------

    /** The service is in the foreground: follow the Wi-Fi and decide. */
    fun attachService(context: Context) {
        val appContext = context(context)
        foreground = true
        // A service that restarts clears every stopped playback: the block has no clock of its own.
        synchronized(lock) { blocked = emptySet() }
        AmuleLanUpload.onLoweredChanged = ::publish
        AmuleLanUpload.load(appContext)
        registerWifiCallback(appContext)
        submit { applyNow() }
    }

    /** The service goes away: listening, announcement and pairing end with it. */
    fun detachService() {
        foreground = false
        val context = appContext
        if (context != null) unregisterWifiCallback(context)
        submit {
            wifiUp = false
            wifiNetwork = null
            androidNetwork = null
            finishPending(PairingOutcome.CANCELLED)
            applyNow()
        }
    }

    /** A command to the service (sticky too): a port that would not open is tried again. */
    fun refresh() {
        submit {
            bindFailedAddress = null
            applyNow()
        }
    }

    /** The stop sharing action, or the switch turned off with the service up. */
    fun stopSharing(context: Context) {
        val appContext = context(context)
        prefs(appContext).edit().putBoolean(PREF_WANTED, false).commit()
        submit {
            finishPending(PairingOutcome.CANCELLED)
            applyNow()
        }
    }

    // --- From the bridge -----------------------------------------------------------------

    /**
     * Turning on with the service down, or with the engine not wanted, goes through
     * `ACTION_SERVE` (see [sharingEnableServes]), never through the engine's start; turning off
     * with the service up goes through `ACTION_STOP_SHARING`, which stops it if the engine is not
     * needed.
     */
    fun setWanted(context: Context, enabled: Boolean) {
        val appContext = context(context)
        if (!enabled) {
            if (foreground) {
                AmuleForegroundService.stopSharing(appContext)
            } else {
                stopSharing(appContext)
            }
            return
        }
        prefs(appContext).edit().putBoolean(PREF_WANTED, true).commit()
        if (sharingEnableServes(foreground, AmuleDaemonRunner.isWanted)) AmuleForegroundService.serve(appContext) else refresh()
        publish()
    }

    fun view(context: Context): LanSharingView {
        val appContext = context(context)
        val config = configOf(appContext)
        val network = wifiNetwork
        val known = network != null && isKnown(appContext, network.networkId)
        val listening = server != null
        val decision = decideLanListener(facts(appContext, config, network, known))
        return LanSharingView(
            available = config != null,
            enabled = config != null && prefs(appContext).getBoolean(PREF_WANTED, false),
            listening = listening,
            reason = lanReasonOf(listening, decision),
            wifiPrefix = network?.wifiPrefix,
            onKnownNetwork = known,
            port = config?.port,
            uploadLowered = AmuleLanUpload.lowered,
        )
    }

    fun clientList(context: Context): List<LanClientRecord> {
        context(context)
        return clients()
    }

    /**
     * Who is playing what, with the current names. A client revoked meanwhile, or a file gone
     * from the index, is not shown: there is no name to give.
     */
    fun playbacks(context: Context): List<LanPlaybackView> {
        context(context)
        val shown = synchronized(lock) { shownPlaybacks }
        if (shown.isEmpty()) return emptyList()
        val names = clients().associate { it.id to it.name }
        val files = fileIndex
        return shown.mapNotNull { fact ->
            val name = names[fact.clientId] ?: return@mapNotNull null
            val file = files[fact.fileId]?.first ?: return@mapNotNull null
            LanPlaybackView(fact.clientId, name, file.displayName)
        }
    }

    /**
     * Stopping a device's playback: the client stays paired, but its streams close and its content requests get
     * `playback_stopped` until it asks for the list again. The block first, then the close: the
     * player that reconnects at once must already find it.
     */
    fun stopPlayback(clientId: String) {
        val changed = synchronized(lock) {
            blocked = lanBlockedAfter(blocked, clientId, LanBlockEvent.STOPPED)
            trackPlaybacks(streamFacts)
        }
        server?.closeClient(clientId)
        if (changed) publish()
    }

    override fun revoke(clientId: String) {
        val context = appContext ?: return
        synchronized(lock) {
            val remaining = clients().filter { it.id != clientId }
            writeClients(context, remaining)
            // With no clients there is nobody to be found by: the networks go too.
            if (remaining.isEmpty()) {
                File(context.noBackupFilesDir, NETWORKS_FILE).delete()
                networks = emptyList()
            }
        }
        submit {
            server?.closeClient(clientId)
            applyNow()
        }
        publish()
    }

    /**
     * @param secretHex `S`, 32 lowercase hex
     * @param callback called once, from any thread
     */
    fun beginPairing(context: Context, host: String, port: Int, secretHex: String, name: String, callback: (PairingOutcome) -> Unit) {
        val appContext = context(context)
        val secret = lanBytesOfHex(secretHex)?.takeIf { it.size == 16 }
        require(secret != null) { "The pairing secret is not 32 hex" }
        require(port in 1..65535) { "Invalid pairing port" }
        // §6.2: a name empty after sanitizing makes the code invalid, and the client never has
        // an empty name in the list.
        val clientName = sanitizeDeviceName(name)
        require(clientName.isNotEmpty()) { "Empty device name" }
        submit {
            // Only one pending: the new one replaces the old one.
            finishPending(PairingOutcome.CANCELLED)
            val config = configOf(appContext)
            val failure = pairingPreconditionFailure(
                configured = config != null,
                sharingWanted = isWanted(appContext),
                foreground = foreground,
                wifiUp = wifiUp,
                network = wifiNetwork,
                host = host,
            )
            if (failure != null) {
                callback(failure)
                return@submit
            }
            val started = PendingPairing(
                secret = secret,
                name = clientName,
                host = host,
                port = port,
                expiresAtMs = SystemClock.elapsedRealtime() + PAIRING_LIFETIME_MS,
                callback = callback,
            )
            synchronized(lock) { pending = started }
            scheduleExpiry(started)
            bindFailedAddress = null
            val decision = applyNow()
            if (decision !is LanListenerDecision.Listen || server == null) {
                finishPending(PairingOutcome.BIND_FAILED)
                applyNow()
                return@submit
            }
            announce(appContext, started, decision.address, checkNotNull(config).port)
        }
    }

    fun cancelPairing() {
        submit {
            finishPending(PairingOutcome.CANCELLED)
            applyNow()
        }
    }

    // --- From the server -----------------------------------------------------------------

    override fun clients(): List<LanClientRecord> = synchronized(lock) {
        clients ?: appContext?.let { context -> readClients(context).also { clients = it } }.orEmpty()
    }

    /**
     * The proof is decided and the token issued under the same lock, on the same pending
     * pairing: read at two different times, one pairing's proof could close the new one.
     */
    override fun claim(body: String?): ClaimReply {
        val context = appContext
        val fingerprint = identity?.fingerprint
        val claimed = synchronized(lock) {
            val current = pending?.takeIf { context != null && fingerprint != null }
            val expected = current?.let { claimProof(it.secret, checkNotNull(fingerprint)) }
            val decision = decideClaim(expected, body)
            if (decision is ClaimDecision.Fail) return ClaimReply.Fail(decision.code)
            checkNotNull(current)
            checkNotNull(context)
            val token = lanHex(randomBytes(32))
            val clientId = lanHex(randomBytes(16))
            writeClients(
                context,
                clients() + LanClientRecord(clientId, current.name, tokenSha256(token), System.currentTimeMillis()),
            )
            // This is the only way a network becomes known: no «share here too».
            wifiNetwork?.let { network ->
                val updated = withKnownNetwork(knownNetworks(context), network.networkId, System.currentTimeMillis())
                AmuleDaemonRunner.writeAtomically(
                    File(context.noBackupFilesDir, NETWORKS_FILE),
                    serializeKnownNetworks(updated).toByteArray(Charsets.UTF_8),
                )
                networks = updated
            }
            pending = null
            current.expiry?.cancel(false)
            Triple(current, token, clientId)
        }
        claimed.first.callback(PairingOutcome.PAIRED)
        // Now the network is known: the mDNS announcement starts.
        submit { applyNow() }
        publish()
        return ClaimReply.Issued(claimed.second, claimed.third)
    }

    override fun listFiles(): List<LanFileEntry> = rebuildIndex().map { it.first }

    override fun fileOf(id: String): Pair<LanFileEntry, File>? {
        val cached = fileIndex[id]?.takeIf { (entry, file) ->
            file.isFile && file.length() == entry.source.sizeBytes && file.lastModified() == entry.source.lastModified
        }
        return cached ?: rebuildIndex().firstOrNull { it.first.id == id }
    }

    /**
     * The server calls it under its lock, so in order. A server already closed (or not yet
     * started) does not count: its threads finish after another one was born.
     */
    override fun onStreamsChanged(source: AmuleLanServer, streams: List<LanStreamFact>) {
        val (previous, changed) = synchronized(lock) {
            if (source !== server) return
            val previous = this.streams.also { this.streams = streams.size }
            previous to trackPlaybacks(streams)
        }
        notifyStreams(previous, streams.size)
        if (changed) publish()
    }

    override fun contentAllowed(clientId: String): Boolean = synchronized(lock) { clientId !in blocked }

    override fun onFilesListed(clientId: String) {
        synchronized(lock) { blocked = lanBlockedAfter(blocked, clientId, LanBlockEvent.FILES_LISTED) }
    }

    /**
     * Under [lock]: decides again who is shown and schedules the next tail expiry.
     *
     * @return true if what is shown changed: the caller publishes it, outside the lock
     */
    private fun trackPlaybacks(current: List<LanStreamFact>): Boolean {
        val result = lanPlaybacksOf(streamFacts, current, lingering, blocked, SystemClock.elapsedRealtime())
        streamFacts = current
        lingering = result.lingering
        lingerExpiry?.cancel(false)
        lingerExpiry = result.nextExpiryMs?.let { expiresAtMs ->
            try {
                executor.schedule(::expireLingering, maxOf(0L, expiresAtMs - SystemClock.elapsedRealtime()), TimeUnit.MILLISECONDS)
            } catch (_: RejectedExecutionException) {
                null
            }
        }
        val changed = result.shown != shownPlaybacks
        shownPlaybacks = result.shown
        return changed
    }

    private fun expireLingering() {
        val changed = synchronized(lock) { trackPlaybacks(streamFacts) }
        if (changed) publish()
    }

    private fun notifyStreams(previous: Int, count: Int) {
        if (previous == count) return
        appContext?.let { AmuleLanUpload.onStreamsChanged(it, previous, count) }
        onServiceStateChanged?.invoke()
    }

    // Only the finished originals in `Incoming`, the non-empty regular files the export sees:
    // never a copy, never a path from the request.
    private fun rebuildIndex(): List<Pair<LanFileEntry, File>> {
        val context = appContext ?: return emptyList()
        val incoming = AmuleDaemonRunner.amuleDir(context)?.let { File(it, "Incoming") } ?: return emptyList()
        val files = incoming.listFiles()?.filter { it.isFile && it.length() > 0L }.orEmpty()
        val byName = files.associateBy { it.name }
        val entries = lanFileEntries(files.map { IncomingFile(it.name, it.length(), it.lastModified()) })
            .mapNotNull { entry -> byName[entry.source.name]?.let { entry to it } }
        fileIndex = entries.associateBy { it.first.id }
        return entries
    }

    // --- Listening -------------------------------------------------------------------------

    private fun facts(context: Context, config: LanShareConfig?, network: WifiNetwork?, known: Boolean) =
        LanListenerFacts(
            configured = config != null,
            sharingWanted = isWanted(context),
            foreground = foreground,
            wifiUp = wifiUp,
            network = network,
            known = known,
            pairingPending = synchronized(lock) { pending != null },
            bindFailed = network != null && bindFailedAddress == network.bindAddress,
        )

    /** On the [executor]: decides, and opens or closes the server and the announcement. */
    private fun applyNow(): LanListenerDecision {
        val context = appContext ?: return LanListenerDecision.Off(LanPauseReason.OFF)
        val config = configOf(context)
        val network = wifiNetwork
        val decision = decideLanListener(facts(context, config, network, network != null && isKnown(context, network.networkId)))
        when (decision) {
            is LanListenerDecision.Off -> closeServer(context)
            is LanListenerDecision.Listen -> {
                // Before really deciding: a new key deletes clients and networks, and the current
                // network may no longer be known.
                if (identity == null) {
                    if (!loadIdentity(context)) bindFailedAddress = decision.address
                    return applyNow()
                }
                val port = checkNotNull(config).port
                if (server == null || serverAddress != decision.address || serverPort != port) {
                    closeServer(context)
                    if (!openServer(context, decision.address, port)) {
                        bindFailedAddress = decision.address
                        publish()
                        return applyNow()
                    }
                }
                if (decision.registerNsd && nsdListener == null) registerNsd(context, config)
                if (!decision.registerNsd) unregisterNsd(context)
            }
        }
        publish()
        return decision
    }

    /** A key that does not load counts as a port that does not open: retried at the next command. */
    private fun loadIdentity(context: Context): Boolean = try {
        identity = LanIdentity.loadOrCreate(onCreated = { forgetPairings(context) })
        true
    } catch (e: GeneralSecurityException) {
        Log.w(TAG, "TLS identity not available: ${e.javaClass.simpleName}")
        false
    } catch (e: IOException) {
        Log.w(TAG, "TLS identity not available: ${e.javaClass.simpleName}")
        false
    } catch (e: RuntimeException) {
        // The keystore also throws ProviderException, and a corrupted alias gives a failed cast or
        // a null: none of them may leave sharing stopped without a reason.
        Log.w(TAG, "TLS identity not available: ${e.javaClass.simpleName}")
        false
    }

    private fun openServer(context: Context, address: String, port: Int): Boolean {
        val identity = identity ?: return false
        val opened = try {
            AmuleLanServer.open(identity, address, port, this, context.isDebuggable())
        } catch (e: IOException) {
            Log.w(TAG, "Sharing port not available: ${describeErrorForLog(e, context.isDebuggable())}")
            return false
        } catch (e: RuntimeException) {
            Log.w(TAG, "Sharing port not available: ${e.javaClass.simpleName}")
            return false
        }
        synchronized(lock) { server = opened }
        serverAddress = address
        serverPort = port
        // Only now: the streams it counts must already find it as the current server.
        opened.start()
        return true
    }

    // The announcement goes before the port: whoever found it afterwards would look for a closed server.
    private fun closeServer(context: Context) {
        unregisterNsd(context)
        val (closing, previous) = synchronized(lock) {
            val closing = server ?: return
            server = null
            // No tail: without a server nobody reconnects, and the banner goes at once (applyNow,
            // the only caller that closes, publishes it).
            streamFacts = emptyList()
            lingering = emptyMap()
            shownPlaybacks = emptyList()
            lingerExpiry?.cancel(false)
            lingerExpiry = null
            closing to streams.also { streams = 0 }
        }
        serverAddress = null
        serverPort = null
        closing.close()
        notifyStreams(previous, 0)
    }

    /**
     * The TLS key is new (app data cleared, keystore reset): the clients and networks paired
     * with the earlier one are useless now, and are deleted before listening.
     */
    private fun forgetPairings(context: Context) {
        synchronized(lock) {
            File(context.noBackupFilesDir, CLIENTS_FILE).delete()
            File(context.noBackupFilesDir, NETWORKS_FILE).delete()
            clients = emptyList()
            networks = emptyList()
        }
        publish()
    }

    // --- mDNS announcement (§11) ---------------------------------------------------------------

    private fun registerNsd(context: Context, config: LanShareConfig) {
        val manager = context.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        val info = NsdServiceInfo().apply {
            // A random name at every registration, and only the versions in the TXT: nothing
            // that says whose phone it is.
            serviceName = lanHex(randomBytes(4))
            serviceType = config.serviceType
            port = config.port
            setAttribute("v", LAN_PROTOCOL_VERSION.toString())
            // From API 33 (api-versions.xml of SDK 37): before that the announcement goes on every interface.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) androidNetwork?.let { network = it }
        }
        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(serviceInfo: NsdServiceInfo) = Unit

            // Forgotten, and the next decision round tries again.
            override fun onRegistrationFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                Log.w(TAG, "mDNS registration failed ($errorCode)")
                val failed = this
                submit { if (nsdListener === failed) nsdListener = null }
            }

            override fun onServiceUnregistered(serviceInfo: NsdServiceInfo) = Unit

            override fun onUnregistrationFailed(serviceInfo: NsdServiceInfo, errorCode: Int) = Unit
        }
        try {
            manager.registerService(info, NsdManager.PROTOCOL_DNS_SD, listener)
            nsdListener = listener
        } catch (e: RuntimeException) {
            Log.w(TAG, "mDNS registration refused: ${e.javaClass.simpleName}")
        }
    }

    private fun unregisterNsd(context: Context) {
        val listener = nsdListener ?: return
        nsdListener = null
        val manager = context.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
        try {
            manager.unregisterService(listener)
        } catch (_: IllegalArgumentException) {
            // Never actually registered (the registration had failed).
        }
    }

    // --- Wi-Fi (§4.1) --------------------------------------------------------------------------

    /**
     * A request of its own, Wi-Fi and not VPN: the default network can be the mobile one or a
     * VPN while the Wi-Fi is still there. The default one is left to the port mapping.
     */
    private fun registerWifiCallback(context: Context) {
        if (networkCallback != null) return
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                val properties = cm.getLinkProperties(network)
                submit { onWifi(network, properties) }
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                submit { onWifi(network, linkProperties) }
            }

            override fun onLost(network: Network) {
                submit {
                    if (network != androidNetwork) return@submit
                    androidNetwork = null
                    wifiUp = false
                    wifiNetwork = null
                    applyNow()
                }
            }
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        try {
            cm.registerNetworkCallback(request, callback)
            networkCallback = callback
        } catch (e: RuntimeException) {
            Log.w(TAG, "Cannot follow the Wi-Fi: ${e.javaClass.simpleName}")
        }
    }

    private fun unregisterWifiCallback(context: Context) {
        val callback = networkCallback ?: return
        networkCallback = null
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        try {
            cm.unregisterNetworkCallback(callback)
        } catch (_: IllegalArgumentException) {
        }
    }

    private fun onWifi(network: Network, properties: LinkProperties?) {
        androidNetwork = network
        wifiUp = true
        wifiNetwork = properties?.let { wifiNetworkOf(linkFactsOf(it)) }
        applyNow()
    }

    private fun linkFactsOf(properties: LinkProperties) = WifiLinkFacts(
        apiLevel = Build.VERSION.SDK_INT,
        linkAddresses = properties.linkAddresses.map { "${it.address.hostAddress}/${it.prefixLength}" },
        routes = properties.routes.map { RouteFact(it.isDefaultRoute, it.gateway?.hostAddress) },
        dhcpServer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) properties.dhcpServerAddress?.hostAddress else null,
        dnsServers = properties.dnsServers.mapNotNull { it.hostAddress },
        domains = properties.domains,
    )

    // --- Pairing ---------------------------------------------------------------------------------

    private fun announce(context: Context, started: PendingPairing, address: String, port: Int) {
        val fingerprint = identity?.fingerprint ?: return finishPending(PairingOutcome.ANNOUNCE_FAILED)
        val name = phoneAnnounceName(
            Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME),
            Build.MODEL,
        )
        val body = announceJson(address, port, fingerprint, name, announceMac(started.secret, address, port, fingerprint, name))
        try {
            announcer.execute {
                val sentAtMs = SystemClock.elapsedRealtime()
                val accepted = try {
                    rawHttpExchange(
                        url = "http://${started.host}:${started.port}/api/v1/pairing/announce",
                        method = "POST",
                        extraHeaders = mapOf("Content-Type" to "application/json"),
                        body = body,
                        connectTimeoutMs = ANNOUNCE_TIMEOUT_MS,
                        readTimeoutMs = ANNOUNCE_TIMEOUT_MS,
                        totalDeadlineMs = ANNOUNCE_TIMEOUT_MS.toLong(),
                    ).status == 204
                } catch (e: Exception) {
                    // A refusal, a network that does not answer, an address that does not open: for
                    // the phone it is the same outcome, and the thread must not die (the app with it).
                    Log.i(TAG, "Announce not delivered: ${e.javaClass.simpleName}")
                    false
                }
                submit { onAnnounced(started, accepted, sentAtMs) }
            }
        } catch (_: RejectedExecutionException) {
            finishPending(PairingOutcome.ANNOUNCE_FAILED)
        }
    }

    private fun onAnnounced(started: PendingPairing, accepted: Boolean, sentAtMs: Long) {
        val current = synchronized(lock) { pending }
        if (current !== started) return
        if (!accepted) {
            finishPending(PairingOutcome.ANNOUNCE_FAILED)
            applyNow()
            return
        }
        started.expiresAtMs = pairingExpiryAfterAnnounce(started.expiresAtMs, sentAtMs)
        scheduleExpiry(started)
    }

    private fun scheduleExpiry(started: PendingPairing) {
        started.expiry?.cancel(false)
        val delay = maxOf(0L, started.expiresAtMs - SystemClock.elapsedRealtime())
        started.expiry = try {
            executor.schedule({
                if (synchronized(lock) { pending } === started) {
                    finishPending(PairingOutcome.EXPIRED)
                    applyNow()
                }
            }, delay, TimeUnit.MILLISECONDS)
        } catch (_: RejectedExecutionException) {
            null
        }
    }

    /** Closes the pending pairing, if any, with [outcome]. Does not reapply listening: the caller does. */
    private fun finishPending(outcome: PairingOutcome) {
        val finished = synchronized(lock) { pending.also { pending = null } } ?: return
        finished.expiry?.cancel(false)
        finished.callback(outcome)
    }

    // --- Stored files --------------------------------------------------------------------------

    private fun readClients(context: Context): List<LanClientRecord> {
        val file = File(context.noBackupFilesDir, CLIENTS_FILE)
        return if (file.exists()) parseLanClients(file.readText()) else emptyList()
    }

    private fun writeClients(context: Context, updated: List<LanClientRecord>) {
        AmuleDaemonRunner.writeAtomically(
            File(context.noBackupFilesDir, CLIENTS_FILE),
            serializeLanClients(updated).toByteArray(Charsets.UTF_8),
        )
        clients = updated
    }

    private fun knownNetworks(context: Context): List<KnownNetwork> = synchronized(lock) {
        networks ?: File(context.noBackupFilesDir, NETWORKS_FILE)
            .let { if (it.exists()) parseKnownNetworks(it.readText()) else emptyList() }
            .also { networks = it }
    }

    private fun isKnown(context: Context, networkId: String): Boolean = knownNetworks(context).any { it.id == networkId }

    private fun randomBytes(size: Int): ByteArray = ByteArray(size).also(random::nextBytes)

    // --- Notifications -----------------------------------------------------------------------

    private fun publish() {
        listeners.notifyListeners()
        onServiceStateChanged?.invoke()
    }

    private fun submit(task: () -> Unit) {
        try {
            executor.execute {
                try {
                    task()
                } catch (e: Exception) {
                    Log.w(TAG, "Sharing: ${e.javaClass.simpleName}")
                }
            }
        } catch (_: RejectedExecutionException) {
        }
    }
}
