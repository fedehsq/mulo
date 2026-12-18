package amule.engine

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/*
 * The supervision, data and export decisions: no Android types, no logging.
 * The callers (AmuleDaemonRunner, AmuleForegroundService) apply the effects.
 */

// --- Log ------------------------------------------------------------------------------

/**
 * File names and network addresses tell what a person downloads and where they are, and in
 * release logcat is readable by anyone with a cable and `adb`. The rest of the message stays.
 */
internal fun redactUnlessDebug(value: String, debuggable: Boolean): String =
    if (debuggable) value else "<hidden>"

/** The message of a network or I/O exception contains addresses and paths. */
internal fun describeErrorForLog(error: Throwable, debuggable: Boolean): String =
    if (debuggable) error.toString() else error.javaClass.simpleName

// --- Start ----------------------------------------------------------------------------

internal enum class StartDecision { SKIP, PROCEED, RETRY_LATER, GIVE_UP }

/**
 * Missing binaries are a permanent failure: the APK does not change by itself, retrying is
 * useless. Storage, instead, can come back, so it goes through the backoff.
 */
internal fun decideStart(
    wanted: Boolean,
    alive: Boolean,
    binariesPresent: Boolean,
    storageAvailable: Boolean,
    suspended: Boolean = false,
): StartDecision = when {
    !wanted || alive || suspended -> StartDecision.SKIP
    !binariesPresent -> StartDecision.GIVE_UP
    !storageAvailable -> StartDecision.RETRY_LATER
    else -> StartDecision.PROCEED
}

// --- Respawn -------------------------------------------------------------------------

private const val STABLE_UPTIME_MS = 60_000L
private const val FIRST_RESPAWN_DELAY_MS = 2_000L
private const val MAX_RESPAWN_DELAY_MS = 300_000L
private const val MAX_RESPAWN_ATTEMPTS = 10

/** A minute alive closes the previous crash loop, as amuled does with amuleapi. */
internal fun failuresAfterExit(previousFailures: Int, uptimeMs: Long): Int =
    if (uptimeMs >= STABLE_UPTIME_MS) 1 else previousFailures + 1

/** @return the wait before the respawn, or null if it is time to stop trying. */
internal fun respawnDelayMs(consecutiveFailures: Int): Long? {
    if (consecutiveFailures > MAX_RESPAWN_ATTEMPTS) return null
    val exponent = (consecutiveFailures - 1).coerceIn(0, 20)
    return (FIRST_RESPAWN_DELAY_MS shl exponent).coerceAtMost(MAX_RESPAWN_DELAY_MS)
}

internal sealed interface RespawnPlan {
    data object None : RespawnPlan

    data class RetryAfter(val failures: Int, val delayMs: Long) : RespawnPlan

    data class GiveUp(val failures: Int) : RespawnPlan
}

/** Applies to a process that exited and to a failed start (uptime 0): same backoff. */
internal fun planRespawn(
    wanted: Boolean,
    previousFailures: Int,
    uptimeMs: Long,
    suspended: Boolean = false,
): RespawnPlan {
    // Suspended is an intended exit: it does not count as a crash and does not restart.
    if (!wanted || suspended) return RespawnPlan.None
    val failures = failuresAfterExit(previousFailures, uptimeMs)
    val delayMs = respawnDelayMs(failures) ?: return RespawnPlan.GiveUp(failures)
    return RespawnPlan.RetryAfter(failures, delayMs)
}

// --- Wi-Fi only ----------------------------------------------------------------------

internal enum class NetworkAction { NONE, SUSPEND_NOW, SUSPEND_LATER, CANCEL_PENDING, RESUME }

/** What is known about the default network. */
internal data class NetworkFacts(val unmetered: Boolean, val wifi: Boolean)

/**
 * How long a metered network may last before a running engine is stopped: a Wi-Fi that
 * drops for a few seconds must not cost a shutdown of amuled, which is long and loses its
 * place in the queues. The price is declared: for this time the engine may use mobile
 * data at whatever speed it finds.
 */
internal const val SUSPEND_GRACE_MS = 15_000L

/**
 * Does not depend on "wanted": the suspension is a fact of the network. If the user stopped
 * the engine or the engine gave up, the flag stays right for when it is requested again.
 *
 * An engine already off is suspended at once: there is nothing to save, and a start begun
 * meanwhile would use exactly the mobile data.
 *
 * When the wait expires it is called again with [engineAlive] false and [suspendPending] false.
 *
 * @param unmetered `NET_CAPABILITY_NOT_METERED` of the default network; null without a network,
 *   and then with Wi-Fi only on nothing changes: without a network nothing is spent, and
 *   what was there stays. With the switch off, instead, it resumes anyway: whoever turns it
 *   off must not stay «Waiting for Wi-Fi» waiting for just any network.
 * @param userToggled the call comes from the switch, not from a network event.
 */
internal fun decideNetworkAction(
    wifiOnly: Boolean,
    unmetered: Boolean?,
    suspended: Boolean,
    engineAlive: Boolean = false,
    suspendPending: Boolean = false,
    userToggled: Boolean = false,
): NetworkAction = when {
    wifiOnly && unmetered == null -> NetworkAction.NONE
    wifiOnly && unmetered == false -> when {
        suspended -> NetworkAction.NONE
        // The wait is for a Wi-Fi that drops for a moment, not for a choice: whoever turns on
        // Wi-Fi only on mobile data does not want the engine to use it for 15 more seconds.
        userToggled -> NetworkAction.SUSPEND_NOW
        suspendPending -> NetworkAction.NONE
        engineAlive -> NetworkAction.SUSPEND_LATER
        else -> NetworkAction.SUSPEND_NOW
    }
    suspended -> NetworkAction.RESUME
    suspendPending -> NetworkAction.CANCEL_PENDING
    else -> NetworkAction.NONE
}

// --- User stop -----------------------------------------------------------------------

/** What to do with a command that reached the service: see [decideStartCommand]. */
internal enum class StartCommandDecision {
    /** The foreground was denied in onCreate: the service is already stopping. */
    IGNORE,

    /**
     * The action of the sharing-only notification, or sharing turned off by the app: the
     * choice is written, listening closes, and the service stops if the engine is not wanted.
     */
    STOP_SHARING,

    /**
     * User stop: the choice is written, sharing is turned off, amuled is stopped, and then
     * the service, unless a new start arrived meanwhile (see [serviceNeeded]).
     */
    STOP_BY_USER,

    /** No configuration: for Dart, a refused start. */
    REFUSE_NO_CONFIG,

    /**
     * A sticky restart after a user stop, without sharing, or an `ACTION_SERVE` without a
     * configuration: the service stops without starting and without telling Dart of a refusal,
     * because nobody asked for the engine.
     */
    STAY_STOPPED,

    /** The service in the foreground only to serve the files: amuled is not started. */
    SERVE_ONLY,
    START,
}

/**
 * The order matters. The stop comes before the configuration: whoever taps the stop action with the
 * app's data cleared wants a stopped engine, and before this got SERVICE_REFUSED without the
 * choice being written, so the app coming back restarted it. The user stop already written
 * comes after the configuration: otherwise an engine that cannot be configured would read
 * as stopped by the person instead of refused, and nobody would retry `configure`. A user stop turns off
 * sharing too (§5.2 of docs/plans/home_streaming_protocol.md); if the person turns it back on
 * from the settings with the engine stopped, a sticky restart comes back only to serve, never
 * with amuled. The same for a sticky restart of a service that was only serving (engine gave
 * up, refused or never asked for): the sharing-only service is sticky, and without this line
 * its restart started amuled.
 *
 * @param isStickyRestart the system restarted the killed service (null intent)
 * @param engineWasWanted last time the engine was wanted: requested, and not stopped,
 *   given up or refused. Persisted, because the restart arrives in a new process.
 */
internal fun decideStartCommand(
    foregroundDenied: Boolean,
    hasConfig: Boolean,
    isStopAction: Boolean,
    isStopSharingAction: Boolean,
    isServeAction: Boolean,
    stoppedByUser: Boolean,
    sharingWanted: Boolean,
    isStickyRestart: Boolean,
    engineWasWanted: Boolean,
): StartCommandDecision = when {
    foregroundDenied -> StartCommandDecision.IGNORE
    isStopSharingAction -> StartCommandDecision.STOP_SHARING
    isStopAction -> StartCommandDecision.STOP_BY_USER
    isServeAction && !hasConfig -> StartCommandDecision.STAY_STOPPED
    !hasConfig -> StartCommandDecision.REFUSE_NO_CONFIG
    isServeAction -> StartCommandDecision.SERVE_ONLY
    stoppedByUser && sharingWanted -> StartCommandDecision.SERVE_ONLY
    stoppedByUser -> StartCommandDecision.STAY_STOPPED
    isStickyRestart && !engineWasWanted && sharingWanted -> StartCommandDecision.SERVE_ONLY
    isStickyRestart && !engineWasWanted -> StartCommandDecision.STAY_STOPPED
    else -> StartCommandDecision.START
}

/**
 * Whether the system should restart the killed service after this command (`START_STICKY`).
 * Never after a user stop, which turns off sharing too: a restart would have nothing to keep up.
 */
internal fun startCommandSticky(
    decision: StartCommandDecision,
    engineWanted: Boolean,
): Boolean = when (decision) {
    StartCommandDecision.IGNORE,
    StartCommandDecision.REFUSE_NO_CONFIG,
    StartCommandDecision.STAY_STOPPED,
    StartCommandDecision.STOP_BY_USER,
    -> false
    StartCommandDecision.STOP_SHARING -> engineWanted
    StartCommandDecision.SERVE_ONLY, StartCommandDecision.START -> true
}

/**
 * Turning sharing on goes through `ACTION_SERVE` even with the service up, if the engine is not
 * wanted: during a user stop the last command is that one, not sticky, and a plain
 * update left the service up and serving with no restart by the system once killed.
 * With the engine wanted the last command is already sticky, and reopening the listener is enough.
 *
 * @return true for `ACTION_SERVE`, false for updating the listener alone
 */
internal fun sharingEnableServes(serviceForeground: Boolean, engineWanted: Boolean): Boolean =
    !serviceForeground || !engineWanted

/** The exits after which the ports opened via UPnP are no longer needed: see [removesPortMappings]. */
internal enum class EngineExit { USER_STOP, GAVE_UP, NETWORK_SUSPENSION, SERVICE_DESTROYED }

/**
 * A UPnP mapping with lease 0 stays on the router forever: it must be removed at every exit,
 * not only at the user's stop as before. The suspension for the network removes it even if the
 * engine is wanted: amuled no longer listens, and on resume the mapping is made again. The other
 * exits only if no new start arrived meanwhile: its mapping is queued before the removal,
 * which would delete it.
 */
internal fun removesPortMappings(exit: EngineExit, engineWanted: Boolean): Boolean = when (exit) {
    EngineExit.NETWORK_SUSPENSION -> true
    EngineExit.USER_STOP, EngineExit.GAVE_UP, EngineExit.SERVICE_DESTROYED -> !engineWanted
}

/**
 * Stopping is a choice, and reopening the app does not undo it: it would go back to sending
 * files without the knowledge of whoever turned it off. A crash, giving up and the system's
 * refusal are nobody's choice, and every time the app comes back it retries.
 */
internal fun shouldStartOnResume(stoppedByUser: Boolean): Boolean = !stoppedByUser

// --- Notification permission ----------------------------------------------------------

internal enum class NotificationState { GRANTED, CAN_ASK, DENIED }

/** @param canPrompt Android 13+: before that the system has no dialog to show. */
internal fun notificationStateOf(enabled: Boolean, canPrompt: Boolean, alreadyAsked: Boolean): NotificationState =
    when {
        enabled -> NotificationState.GRANTED
        canPrompt && !alreadyAsked -> NotificationState.CAN_ASK
        else -> NotificationState.DENIED
    }

// --- State for Dart ------------------------------------------------------------------

internal enum class EnginePhase { STOPPED, STARTING, RUNNING, WAITING_FOR_WIFI, FAILED }

internal enum class EngineFailure { MISSING_BINARIES, GAVE_UP, STORAGE_UNAVAILABLE, SERVICE_REFUSED }

/**
 * RUNNING only says the process is alive: whether `amuleapi` answers is Dart's to measure.
 * The error counts only if the engine is no longer wanted: a new request clears it.
 */
internal fun enginePhaseOf(
    wanted: Boolean,
    alive: Boolean,
    suspended: Boolean,
    failure: EngineFailure?,
): EnginePhase = when {
    !wanted && failure != null -> EnginePhase.FAILED
    !wanted -> EnginePhase.STOPPED
    suspended -> EnginePhase.WAITING_FOR_WIFI
    alive -> EnginePhase.RUNNING
    else -> EnginePhase.STARTING
}

// --- Credentials ---------------------------------------------------------------------

/**
 * Generated here and not written into the APK: on the Android loopback any app can talk
 * to the EC and amuleapi ports, and a secret shared by every install protects nothing.
 *
 * @param apiApplied the password has already been written into `amuleapi-passwords`.
 * @param pcpNonceSeed the random half of the PCP mapping nonce, see [pcpNonce]: not a secret,
 *   but per install like the others, and kept with them so that it survives restarts.
 */
internal data class AmuleSecrets(
    val apiPassword: String,
    val ecPasswordDigest: String,
    val apiApplied: Boolean,
    val pcpNonceSeed: String,
)

private const val SECRET_BYTES = 32
private const val EC_DIGEST_BYTES = 16
internal const val PCP_NONCE_SEED_BYTES = 8

internal fun newSecrets(randomBytes: (Int) -> ByteArray): AmuleSecrets = AmuleSecrets(
    apiPassword = toHex(randomBytes(SECRET_BYTES)),
    // amuled wants the hex MD5 of a password nobody will use: amuleapi logs in with the
    // one-time token. 16 random bytes have the same shape, without a password.
    ecPasswordDigest = toHex(randomBytes(EC_DIGEST_BYTES)),
    apiApplied = false,
    pcpNonceSeed = toHex(randomBytes(PCP_NONCE_SEED_BYTES)),
)

private fun toHex(bytes: ByteArray): String =
    bytes.joinToString("") { "%02x".format(it.toInt() and 0xFF) }

internal fun serializeSecrets(secrets: AmuleSecrets): String =
    "api=${secrets.apiPassword}\nec=${secrets.ecPasswordDigest}\napplied=${secrets.apiApplied}\n" +
        "pcp=${secrets.pcpNonceSeed}\n"

/**
 * @return null if the file is truncated: it is regenerated, and the migration realigns everything.
 *   A missing or malformed `pcp` alone is not truncation — files written before it existed have
 *   none — so it is generated with [randomBytes] and the rest is kept; the caller saves it
 *   (`serializeSecrets(parsed) != text`), so that the seed stays the same from then on.
 */
internal fun parseSecrets(text: String, randomBytes: (Int) -> ByteArray): AmuleSecrets? {
    val fields = text.lineSequence()
        .filter { '=' in it }
        .associate { it.substringBefore('=') to it.substringAfter('=') }
    val api = fields["api"]?.takeIf { it.isNotEmpty() } ?: return null
    val ec = fields["ec"]?.takeIf { EC_DIGEST.matches(it) } ?: return null
    val pcp = fields["pcp"]?.takeIf { PCP_NONCE_SEED.matches(it) }
        ?: toHex(randomBytes(PCP_NONCE_SEED_BYTES))
    return AmuleSecrets(api, ec, apiApplied = fields["applied"] == "true", pcpNonceSeed = pcp)
}

/**
 * Saves [stored] when it differs from the file's [text] (an older file, just given a PCP seed by
 * [parseSecrets]). A failed save is returned, not thrown: the secrets just read are still the
 * install's, and a full disk must not stop the engine from starting. Until a later save succeeds
 * each read generates a different PCP seed — only the nonce of the port mappings, not a password.
 *
 * @return the save's failure, for the caller to log; null when nothing failed.
 */
internal fun saveUpgradedSecrets(text: String, stored: AmuleSecrets, save: (AmuleSecrets) -> Unit): IOException? {
    if (serializeSecrets(stored) == text) return null
    return try {
        save(stored)
        null
    } catch (e: IOException) {
        e
    }
}

private val EC_DIGEST = Regex("[0-9a-f]{32}")
private val PCP_NONCE_SEED = Regex("[0-9a-f]{${PCP_NONCE_SEED_BYTES * 2}}")

/**
 * A non-empty file is not enough: if the secrets were regenerated (file lost or truncated, see
 * [parseSecrets]) it holds the previous password, and without rewriting it Dart's login would be
 * refused forever.
 */
internal fun adminPasswordNeedsApplying(passwordsFileHasContent: Boolean, apiApplied: Boolean): Boolean =
    !passwordsFileHasContent || !apiApplied

/**
 * `AcceptExternalConnections` has to stay at 1: amuled without EC exits at once
 * (src/amuled.cpp, `OnRun`), and amuleapi talks to it through there. What can be reduced is
 * already at its minimum: the address is the loopback, and it is put back here if changed.
 */
internal fun withEcCredentials(confText: String, ecPasswordDigest: String): String {
    var updated = confText
    updated = if (updated.contains(Regex("""(?m)^ECPassword=""")))
        updated.replace(Regex("""(?m)^ECPassword=.*$"""), "ECPassword=$ecPasswordDigest")
    else
        updated.replace("[ExternalConnect]\n", "[ExternalConnect]\nECPassword=$ecPasswordDigest\n")
    return updated.replace(Regex("""(?m)^ECAddress=.*$"""), "ECAddress=127.0.0.1")
}

// --- Leftovers -----------------------------------------------------------------------

/** `/proc/<pid>/cmdline` is argv separated by NUL; empty for a zombie process. */
internal fun parseCmdlineArgv0(cmdline: ByteArray): String? {
    val end = cmdline.indexOf(0).let { if (it < 0) cmdline.size else it }
    return if (end == 0) null else String(cmdline, 0, end, Charsets.UTF_8)
}

/**
 * Only the binaries of our nativeLibraryDir: comparing the name alone
 * ("libamuled.so") would be enough to flag a process of another install.
 */
internal fun isOurDaemonProcess(
    exePath: String?,
    argv0: String?,
    ourBinaries: Set<String>,
): Boolean = (exePath != null && exePath in ourBinaries) || (argv0 != null && argv0 in ourBinaries)

// --- server.met and nodes.dat --------------------------------------------------------

internal const val SERVER_MET_MIN_BYTES = 32L
internal const val NODES_DAT_MIN_BYTES = 64L
internal const val BOOTSTRAP_MAX_BYTES = 16L * 1024L * 1024L

/**
 * Downloaded only if the file is missing or too small to be valid. amuled rewrites them
 * on exit with the routing table and the servers it learned: overwriting them on expiry
 * (every 6 hours, before) threw away exactly what makes it start again quickly.
 */
internal fun needsBootstrapDownload(exists: Boolean, length: Long, minBytes: Long): Boolean =
    !exists || length <= minBytes

internal fun isValidServerMet(bytes: ByteArray): Boolean {
    if (bytes.size < SERVER_MET_MIN_BYTES) return false
    val header = bytes[0].toInt() and 0xFF
    if (header != 0x0E && header != 0xE0) return false
    val count = ByteBuffer.wrap(bytes, 1, 4).order(ByteOrder.LITTLE_ENDIAN).int
    return count in 1..1000
}

internal fun isValidNodesDat(bytes: ByteArray): Boolean {
    if (bytes.size < NODES_DAT_MIN_BYTES) return false
    val buf = ByteBuffer.wrap(bytes, 0, 12).order(ByteOrder.LITTLE_ENDIAN)
    val legacyCount = buf.int
    val version = buf.int
    val contactCount = buf.int
    return (legacyCount == 0 && version in 1..3 && contactCount in 1..10000) ||
        legacyCount in 1..10000
}

/**
 * The readTimeout fires only on silence: a server that sends a byte every now and then
 * would hold forever the thread the daemon's stop also goes through.
 *
 * The cap keeps a huge response from ending up whole in memory.
 *
 * @return the bytes read, or null if the deadline or the cap comes before the end.
 */
internal fun readAllWithDeadline(
    input: InputStream,
    deadlineNanos: Long,
    maxBytes: Long = BOOTSTRAP_MAX_BYTES,
    nanoTime: () -> Long = System::nanoTime,
): ByteArray? {
    val out = ByteArrayOutputStream()
    val chunk = ByteArray(16 * 1024)
    while (true) {
        if (nanoTime() - deadlineNanos >= 0) return null
        val read = input.read(chunk)
        if (read < 0) return out.toByteArray()
        out.write(chunk, 0, read)
        if (out.size() > maxBytes) return null
    }
}

// --- Base folder ---------------------------------------------------------------------

/**
 * The data folder (Temp, Incoming, the export ledger) is pinned at the first start:
 * `getExternalFilesDir(null) ?: filesDir` evaluated each time can change its answer, and the
 * downloads look gone. If the chosen storage is not available null is returned and the
 * daemon does not start, instead of starting over from an empty folder.
 *
 * It decides only where the data live: the configuration is always in internal storage, so
 * amule.conf is there for every install and says nothing. The sign is Temp, which every
 * start creates in the data folder: a first start without external storage (internal is not
 * pinned, see [shouldPersistBaseDir]) has its data in internal storage, and there they stay
 * when the external storage reappears.
 */
internal fun resolveBaseDirPath(
    persistedPath: String?,
    persistedAvailable: Boolean,
    externalPath: String?,
    internalPath: String,
    internalHasData: Boolean,
    externalHasData: Boolean,
): String? {
    if (persistedPath != null) return persistedPath.takeIf { persistedAvailable }
    if (internalHasData && !externalHasData) return internalPath
    return externalPath ?: internalPath
}

/**
 * Without external storage internal is a fallback, not a choice: pinning it would tie the
 * app to an absence that may be momentary. If amuled then writes its data there, it stays
 * there anyway, by the rule on data already present in [resolveBaseDirPath].
 */
internal fun shouldPersistBaseDir(persistedPath: String?, externalPath: String?): Boolean =
    persistedPath == null && externalPath != null

// --- Data folder files ----------------------------------------------------------------

/** The export ledger: it sits next to the files it describes, not with the configuration. */
internal const val EXPORT_LEDGER_NAME = ".exported_to_downloads"

/** The copies in progress, with the URI taken at insert: see [exportCandidates]. */
internal const val EXPORT_PENDING_NAME = ".exporting_to_downloads"

// --- amule.conf ----------------------------------------------------------------------

/**
 * In MiB: `GetMinFreeDiskSpace()` multiplies by 1048576 (aMule's src/Preferences.h).
 * Aligned with the interface's 5 GB default.
 */
internal const val MIN_FREE_DISK_SPACE_MIB = 5120

/**
 * The first `amule.conf`. `PreviewPrio=1` (`/eMule/PreviewPrio` in `Preferences.cpp`,
 * amuleapi's `files.prioritize_first_last_chunks`): the first and the last part of every file
 * arrive early, and that is where the preview begins (head and index). In the template and not
 * with a `PATCH /preferences` at every start, like the other starting choices: a `PATCH`
 * would put the value back even for whoever had changed it. The desktop copy is in
 * `desktop_daemon_service.dart`, `initialDesktopAmuleConf`.
 */
internal fun initialAmuleConf(
    tempDirPath: String,
    incomingDirPath: String,
    amuleapiPath: String,
    apiHost: String,
    apiPort: Int,
    ecPort: Int,
    tcpPort: Int,
    udpPort: Int,
    ecPasswordDigest: String,
): String =
    """
    [eMule]
    AppVersion=${BuildConfig.AMULE_VERSION}
    Nick=http://www.amule.org
    Port=$tcpPort
    UDPPort=$udpPort
    UDPEnable=1
    Autoconnect=1
    ConnectToED2K=1
    ConnectToKad=1
    TempDir=$tempDirPath
    IncomingDir=$incomingDirPath
    ICH=1
    AICHTrust=0
    PreviewPrio=1
    CheckDiskspace=1
    MinFreeDiskSpace=$MIN_FREE_DISK_SPACE_MIB
    UPnPEnabled=0
    GeoIPEnabled=0
    GeoIPAutoUpdate=0

    [Obfuscation]
    IsClientCryptLayerSupported=1
    IsCryptLayerRequested=1
    IsClientCryptLayerRequired=0

    [ExternalConnect]
    AcceptExternalConnections=1
    ECAddress=127.0.0.1
    ECPort=$ecPort
    ECPassword=$ecPasswordDigest

    [AmuleApi]
    Enabled=1
    BindAddress=$apiHost
    HttpPort=$apiPort
    Path=$amuleapiPath
    """.trimIndent() + "\n"

/**
 * Applied to an already existing amule.conf at every start.
 *
 * - The path of libamuleapi.so has to be updated because Android changes nativeLibraryDir
 *   at every install of the APK; the built-in libupnp and GeoIP stay off (handled here).
 */
internal fun migrateAmuleConf(text: String, amuleapiPath: String): String =
    text
        .replace(
            Regex("""(?m)^Path=.*libamuleapi\.so$"""),
            Regex.escapeReplacement("Path=$amuleapiPath"),
        )
        .replace(Regex("""(?m)^UPnPEnabled=1$"""), "UPnPEnabled=0")
        .replace(Regex("""(?m)^GeoIPEnabled=1$"""), "GeoIPEnabled=0")
        .replace(Regex("""(?m)^GeoIPAutoUpdate=1$"""), "GeoIPAutoUpdate=0")

/**
 * The configuration's ports, rewritten at every start like the amuleapi path: otherwise an
 * already written `amule.conf` kept those of its first start, and a change of ports in the
 * app's configuration never reached amuled (nor the port mapping, which opened ports amuled
 * did not listen on). Section by section, with the keys of [initialAmuleConf]: `Port=` also
 * appears in other sections (`[WebServer]`), which stay as they are.
 *
 * A missing key is added at the top of its section, as the desktop does
 * (`withPorts` in `desktop_daemon_service.dart`): otherwise a file missing one stayed on
 * amuled's default port, different from the configuration's.
 */
internal fun withPorts(text: String, apiPort: Int, ecPort: Int, tcpPort: Int, udpPort: Int): String {
    var updated = withKeyInSection(text, "[eMule]", "Port", "$tcpPort")
    updated = withKeyInSection(updated, "[eMule]", "UDPPort", "$udpPort")
    updated = withKeyInSection(updated, "[ExternalConnect]", "ECPort", "$ecPort")
    return withKeyInSection(updated, "[AmuleApi]", "HttpPort", "$apiPort")
}

/**
 * The amuleapi address, put back at every start like `ECAddress` in [withEcCredentials]: it was
 * written only into the first `amule.conf`, and a file changed later could expose the API beyond
 * the loopback, where the password is the only defence.
 */
internal fun withApiBindAddress(text: String, apiHost: String): String =
    withKeyInSection(text, "[AmuleApi]", "BindAddress", apiHost)

/** [key] in the first [section]: rewritten if present, otherwise added under the header. */
private fun withKeyInSection(text: String, section: String, key: String, value: String): String {
    val lines = text.split("\n").toMutableList()
    var inSection = false
    var header = -1
    for ((index, line) in lines.withIndex()) {
        val trimmed = line.trim()
        if (trimmed.startsWith("[") && trimmed.endsWith("]")) {
            if (inSection) break
            inSection = trimmed == section
            if (inSection) header = index
            continue
        }
        if (inSection && line.startsWith("$key=")) {
            lines[index] = "$key=$value"
            return lines.joinToString("\n")
        }
    }
    if (header < 0) return text
    lines.add(header + 1, "$key=$value")
    return lines.joinToString("\n")
}

// --- Export of finished files --------------------------------------------------------

internal data class ExistingExport(val id: Long, val isPending: Boolean, val sizeBytes: Long)

/** A read error does not say the files differ: it says nobody knows. */
internal enum class ContentComparison { IDENTICAL, DIFFERENT, UNVERIFIABLE }

internal sealed interface ExportAction {
    /**
     * The copy is already there and the ledger did not know: a crash between copy and write.
     * Only after comparing the bytes: two files can have the same name and size.
     */
    data class AlreadyExported(val id: Long) : ExportAction

    /** Leftover of an interrupted copy: it is reused, otherwise a `name (1).ext` is born. */
    data class OverwritePending(val id: Long) : ExportAction

    data object InsertNew : ExportAction

    /**
     * A copy of the same size could not be read: it may be ours. No adoption and no
     * insert, or every attempt would create a `name (1)`.
     */
    data object CannotVerify : ExportAction
}

/**
 * A complete entry that does not have the same bytes is another file with the same name, not
 * a leftover: it is left alone and MediaStore gives the new one a distinct name. Adopting it
 * would declare copied a content that never was, and removing the file from the list would
 * delete its only copy.
 *
 * @param compare called only for the entries of the same size.
 */
internal fun chooseExportAction(
    existing: List<ExistingExport>,
    sourceLength: Long,
    compare: (id: Long) -> ContentComparison,
): ExportAction {
    var unreadable = false
    for (candidate in existing) {
        if (candidate.isPending || candidate.sizeBytes != sourceLength) continue
        when (compare(candidate.id)) {
            ContentComparison.IDENTICAL -> return ExportAction.AlreadyExported(candidate.id)
            ContentComparison.UNVERIFIABLE -> unreadable = true
            ContentComparison.DIFFERENT -> Unit
        }
    }
    if (unreadable) return ExportAction.CannotVerify
    val pending = existing.firstOrNull { it.isPending } ?: return ExportAction.InsertNew
    return ExportAction.OverwritePending(pending.id)
}

/**
 * The entries [chooseExportAction] chooses among. If a copy was started, its entry goes
 * first: MediaStore may have named it `name (1).ext`, and if the process died between the
 * publication and the ledger line the search by name would not find it, and the next round
 * would insert another one. First also wins among the pending entries: it is ours.
 *
 * @param recorded the entry of the URI taken at insert; null if there is none, or none any more.
 */
internal fun exportCandidates(recorded: ExistingExport?, byName: List<ExistingExport>): List<ExistingExport> =
    listOfNotNull(recorded) + byName.filter { it.id != recorded?.id }

/**
 * The started copies whose file no longer waits for the export: already recorded, or removed
 * from Incoming. The caller deletes their entry only if it is still pending, i.e. half done: a
 * published entry is a whole copy, and it is left to whoever has it.
 */
internal fun stalePendingExports(pending: Collection<LedgerEntry>, waitingSignatures: Set<String>): List<LedgerEntry> =
    pending.filter { it.signature !in waitingSignatures }

/**
 * Our pending entries that no line of [EXPORT_PENDING_NAME] remembers: a kill between the
 * insert and `recordPending` leaves them half done and invisible, and if MediaStore named them
 * `name (1).ext` the search by name never finds them again. Valid only before any insert of
 * the round: every service has a single-thread exporter, so outside that window every pending
 * entry of ours is also recorded. It is not guaranteed there is only one in the process:
 * `onDestroy` uses `shutdownNow()`, which does not stop a thread blocked in IO, and a service
 * recreated quickly can run next to the old exporter. Then this cleanup can delete the entry
 * the other one has just inserted, before it records it: that copy fails, and the file stays
 * in Incoming for a later round of the new exporter. No file lost, only work redone.
 *
 * @param ownPendingIds the ids of our package's pending entries in the copies folder in `Download`.
 * @param recordedUris the recorded URIs of the started copies.
 */
internal fun orphanPendingExports(ownPendingIds: List<Long>, recordedUris: Collection<String>): List<Long> {
    // Only MediaStore URIs: a document of the chosen folder can end with a number (the
    // Downloads provider has numeric ids), and would spare a random orphan.
    val recordedIds = recordedUris
        .filter { isMediaStoreUri(it) }
        .mapNotNull { it.substringAfterLast('/').toLongOrNull() }
        .toSet()
    return ownPendingIds.filter { it !in recordedIds }
}

/** Whoever opened the two streams closes them. Different lengths are not equal. */
internal fun sameBytes(first: InputStream, second: InputStream): Boolean {
    val firstChunk = ByteArray(64 * 1024)
    val secondChunk = ByteArray(64 * 1024)
    while (true) {
        val read = first.readNBytesCompat(firstChunk)
        val otherRead = second.readNBytesCompat(secondChunk)
        if (read != otherRead) return false
        if (read == 0) return true
        for (index in 0 until read) {
            if (firstChunk[index] != secondChunk[index]) return false
        }
    }
}

// `read` can return less than asked, and two streams do not split at the same points.
private fun InputStream.readNBytesCompat(buffer: ByteArray): Int {
    var total = 0
    while (total < buffer.size) {
        val read = read(buffer, total, buffer.size - total)
        if (read < 0) break
        total += read
    }
    return total
}

/**
 * MediaStore refuses to show a hidden name, and `.nomedia` in Download would make the
 * photos vanish from the gallery. The name in the ledger stays the real one: the comparison needs it.
 */
internal fun exportDisplayName(name: String): String = name.trimStart('.').ifEmpty { "file" }

/**
 * The `DISPLAY_NAME` MediaStore will store for [name]: the copy is looked up by it, and an
 * insert stores what MediaProvider makes of it, not what was asked. MediaProvider's insert
 * runs `FileUtils.sanitizeValues` on the values (`MediaProvider.insertFile`), which calls
 * `buildValidFatFilename`: every char `isValidFatFilenameChar` refuses — `0x00`-`0x1F`, `"`,
 * `*`, `/`, `:`, `<`, `>`, `?`, `\`, `|`, `0x7F` — becomes `_`, and a name over 255 UTF-8
 * bytes loses chars from its middle for a `...` (`trimFilename`). Read on 2026-11-28 from AOSP
 * `packages/providers/MediaProvider`, `src/com/android/providers/media/util/FileUtils.java`.
 * Without it a release named `a: b.mkv`, stored as `a_ b.mkv`, is missed by the lookup by
 * name, and the same file downloaded again gets a second copy instead of being adopted.
 * Applied on every version, so the lookup and the insert agree whether or not the provider
 * sanitizes; the leading dots are already gone ([exportDisplayName]), so the hidden-name rule
 * does not apply.
 */
internal fun mediaStoreDisplayName(name: String): String {
    val res = StringBuilder()
    for (c in exportDisplayName(name)) res.append(if (isValidFatFilenameChar(c)) c else '_')
    if (res.toString().toByteArray(Charsets.UTF_8).size > MEDIA_STORE_MAX_NAME_BYTES) {
        val maxBytes = MEDIA_STORE_MAX_NAME_BYTES - 3
        while (res.toString().toByteArray(Charsets.UTF_8).size > maxBytes) res.deleteCharAt(res.length / 2)
        res.insert(res.length / 2, "...")
    }
    return res.toString()
}

private const val MEDIA_STORE_MAX_NAME_BYTES = 255

private fun isValidFatFilenameChar(c: Char): Boolean =
    c.code > 0x1F && c.code != 0x7F && c !in "\"*/:<>?\\|"

/**
 * `copyTo` cannot be interrupted: a file of several GB would keep writing after the service
 * ended, in a process the system can kill halfway.
 *
 * @return false if the copy was cancelled
 */
internal fun copyUnlessCancelled(
    input: InputStream,
    output: OutputStream,
    isCancelled: () -> Boolean,
): Boolean {
    val chunk = ByteArray(64 * 1024)
    while (true) {
        if (isCancelled()) return false
        val read = input.read(chunk)
        if (read < 0) return true
        output.write(chunk, 0, read)
    }
}

internal fun exportSignature(name: String, length: Long, lastModified: Long): String =
    "$name:$length:$lastModified"

private const val EXPORT_SPACE_MARGIN_BYTES = 64L * 1024L * 1024L

/**
 * `File.getUsableSpace()` returns 0 also when it cannot read the value: in that case the
 * copy is tried, and a disk that is really full fails at once on the write.
 */
internal fun hasRoomForExport(sourceLength: Long, usableBytes: Long): Boolean =
    usableBytes == 0L || usableBytes >= sourceLength + EXPORT_SPACE_MARGIN_BYTES

private const val EXPORT_BASE_DELAY_SECONDS = 5L
private const val EXPORT_MAX_DELAY_SECONDS = 900L

/** The idle round stays at 5 s; it is a failure that must not repeat a copy of several GB. */
internal fun exportDelaySeconds(consecutiveFailures: Int): Long {
    val exponent = consecutiveFailures.coerceIn(0, 20)
    return (EXPORT_BASE_DELAY_SECONDS shl exponent).coerceAtMost(EXPORT_MAX_DELAY_SECONDS)
}

// --- The folder chosen for the copies ------------------------------------------------

/**
 * Where the next copy goes. amuled stays in its own folders anyway: a native binary wants
 * real paths, and a folder chosen with the system picker is not one.
 */
internal enum class ExportDestinationKind {
    /** No choice: the copies folder in `Download`, through MediaStore. */
    DOWNLOADS,

    /** The chosen folder, reachable. */
    CHOSEN,

    /** Chosen but unreachable: the copies go to the copies folder in `Download`, and the app says so. */
    CHOSEN_UNAVAILABLE,
}

/**
 * A lost permission (revoked, app reinstalled) or a vanished folder (deleted, memory card
 * removed) does not erase the choice: a file is not left without a copy, it goes to the
 * copies folder in `Download`, and if the folder comes back it is used again. Only the reset action removes it.
 *
 * @param createFailures the failed creations in a row in this folder: see
 *   [CHOSEN_FOLDER_MAX_CREATE_FAILURES].
 * @param folderPresent called only with the permission in hand: without it, the provider refuses.
 */
internal fun exportDestinationOf(
    chosenTreeUri: String?,
    permissionHeld: Boolean,
    createFailures: Int,
    folderPresent: () -> Boolean,
): ExportDestinationKind = when {
    chosenTreeUri == null -> ExportDestinationKind.DOWNLOADS
    createFailures >= CHOSEN_FOLDER_MAX_CREATE_FAILURES -> ExportDestinationKind.CHOSEN_UNAVAILABLE
    permissionHeld && folderPresent() -> ExportDestinationKind.CHOSEN
    else -> ExportDestinationKind.CHOSEN_UNAVAILABLE
}

/**
 * The failed document creations in a row in the chosen folder beyond which it is treated as
 * unreachable. Some providers (certain clouds) grant the permission and then refuse every
 * `createDocument`: without a cap the folder would stay in use and every copy would fail with
 * the backoff, forever. Three and not one: an isolated hiccup (a cloud provider's network) must
 * not move the copies; with the backoff of [exportDelaySeconds] three failed rounds take less
 * than a minute. The count lives in memory: a restart of the process, or the same folder chosen
 * again, tries it again.
 */
internal const val CHOSEN_FOLDER_MAX_CREATE_FAILURES = 3

/**
 * The persistent permissions on folders that can be given back. A folder left behind (another
 * one chosen, or the reset action) still holds the copies made there: without the permission they
 * cannot be opened, checked or deleted, nor can the half-done ones be removed. It is given back
 * only when no ledger line and no started copy points inside it any more. Android's cap
 * (128 permissions before Android 11, 512 after) is far away: only a few are held.
 *
 * @param heldTrees the trees the app holds a persistent permission on.
 * @param copyUris the URIs of the recorded copies and of the started ones.
 */
internal fun releasableTrees(
    heldTrees: Collection<String>,
    chosenTreeUri: String?,
    copyUris: Collection<String>,
): List<String> = heldTrees.filter { held ->
    held != chosenTreeUri && copyUris.none { belongsToTree(it, held) }
}

/** MediaStore is the `media` authority; every other URI is a document of a chosen folder. */
internal fun isMediaStoreUri(uri: String): Boolean = uri.startsWith("content://media/")

/**
 * A document taken from the tree [treeUri] has the form `<tree>/document/<id>`: that is how
 * `DocumentsContract.buildDocumentUriUsingTree` builds it.
 */
internal fun belongsToTree(documentUri: String, treeUri: String): Boolean =
    documentUri.startsWith("$treeUri/document/")

/**
 * The free name in the chosen folder: `film (1).mp4`, then `film (2).mp4`. Not every provider
 * renames by itself, and one that does not would write over a file of the person's.
 * Case does not count: it does not on memory cards (FAT, exFAT) nor on internal storage, and
 * `Film.mp4` next to `film.mp4` would be the same file.
 */
internal fun uniqueChildName(name: String, taken: Collection<String>): String {
    val lowerTaken = taken.mapTo(HashSet()) { it.lowercase() }
    if (name.lowercase() !in lowerTaken) return name
    val dot = name.lastIndexOf('.')
    val base = if (dot > 0) name.substring(0, dot) else name
    val extension = if (dot > 0) name.substring(dot) else ""
    var counter = 1
    while (true) {
        val candidate = "$base ($counter)$extension"
        if (candidate.lowercase() !in lowerTaken) return candidate
        counter++
    }
}

/** What to do with the started copy recorded in [EXPORT_PENDING_NAME] for the file to copy. */
internal enum class PendingCopyPlan {
    /** A MediaStore entry, and copies still go to the copies folder in `Download`: it is rewritten. */
    REUSE,

    /** A document of a chosen folder: never rewritten, see [pendingCopyPlan]. */
    DISCARD,

    /** Nothing, or a MediaStore entry: if it is left orphaned, [orphanPendingExports] removes it. */
    LEAVE,
}

/**
 * A document of a chosen folder is never rewritten: on the storage provider
 * (ExternalStorage) the document id is the path, and the same URI can name a file of a
 * person who deleted our half copy and put a `film.mp4` of their own there. It is always
 * written into a new document, with a free name (see [uniqueChildName]), and the old one is
 * removed only if it is plausibly ours (see [documentPlausiblyOurs]). A MediaStore entry,
 * instead, is rewritten: its numeric ids never come back to another entry.
 *
 * @param chosenTreeUri the chosen folder in use now; null if copying into the copies folder in `Download`.
 */
internal fun pendingCopyPlan(recordedUri: String?, chosenTreeUri: String?): PendingCopyPlan = when {
    recordedUri == null -> PendingCopyPlan.LEAVE
    isMediaStoreUri(recordedUri) -> if (chosenTreeUri == null) PendingCopyPlan.REUSE else PendingCopyPlan.LEAVE
    else -> PendingCopyPlan.DISCARD
}

/**
 * The margin on the date: FAT records the modification in 2-second steps, and a copy made
 * right after completion can come out slightly older than the original.
 */
private const val DOCUMENT_MODIFIED_SLACK_MS = 2_000L

/**
 * Before deleting a document recorded as a started copy: the same URI may by now be a file
 * of the person's (see [pendingCopyPlan]). A half copy is not bigger than the original, and
 * not older than it: it was written after the download had finished. A file of the person's
 * copied there usually keeps its own date, which is older. It is not a proof: a new and
 * smaller file would pass, and that is the limit of what DocumentsContract tells. What the
 * provider does not tell is a doubt, and on a doubt nothing is deleted: the line is forgotten
 * and the document stays.
 *
 * @param documentSize `COLUMN_SIZE`; null if the provider does not tell.
 * @param documentModified `COLUMN_LAST_MODIFIED`, in ms; null if the provider does not tell.
 * @param sourceModified the date of the original in Incoming, the one of the pending line.
 */
internal fun documentPlausiblyOurs(
    documentSize: Long?,
    documentModified: Long?,
    expectedSize: Long,
    sourceModified: Long,
): Boolean = documentSize != null && documentModified != null &&
    documentSize <= expectedSize &&
    documentModified >= sourceModified - DOCUMENT_MODIFIED_SLACK_MS

/**
 * A started copy that no file waits for any more is deleted only if it is surely half done.
 * On MediaStore IS_PENDING says so. A document of the chosen folder has no such flag: it is
 * whole if the ledger records it with the same URI (a kill between the ledger line and the
 * cleanup leaves a finished copy pending), otherwise it never got to the end.
 *
 * @param exportedUri the URI of the ledger line of the same file; null if there is none.
 */
internal fun staleCopyIsPartial(
    copyUri: String,
    mediaStorePending: Boolean,
    exportedUri: String?,
): Boolean = if (isMediaStoreUri(copyUri)) mediaStorePending else copyUri != exportedUri

// --- Export ledger -------------------------------------------------------------------

/** @param uri the copy: a MediaStore entry or a document of the chosen folder. */
internal data class LedgerEntry(
    val name: String,
    val sizeBytes: Long,
    val lastModified: Long,
    val uri: String,
    val mimeType: String?,
) {
    val signature: String get() = exportSignature(name, sizeBytes, lastModified)
}

private const val LEDGER_FIELD_SEPARATOR = '\t'

internal fun formatLedgerLine(entry: LedgerEntry): String =
    "${entry.signature}$LEDGER_FIELD_SEPARATOR${entry.uri}$LEDGER_FIELD_SEPARATOR${entry.mimeType.orEmpty()}"

/**
 * A name can contain `:` and even a tab: that is why it is read from the right, and the line
 * counts only if the second-to-last field is a URI.
 *
 * @return null for an unreadable line, like one left half written by a kill.
 */
internal fun parseLedgerLine(line: String): LedgerEntry? {
    val last = line.lastIndexOf(LEDGER_FIELD_SEPARATOR)
    val previous = if (last > 0) line.lastIndexOf(LEDGER_FIELD_SEPARATOR, last - 1) else -1
    if (previous < 0) return null
    val uriField = line.substring(previous + 1, last)
    if (!uriField.startsWith("content://")) return null
    val signature = line.substring(0, previous)

    val modifiedSeparator = signature.lastIndexOf(':')
    if (modifiedSeparator <= 0) return null
    val sizeSeparator = signature.lastIndexOf(':', modifiedSeparator - 1)
    if (sizeSeparator <= 0) return null
    val size = signature.substring(sizeSeparator + 1, modifiedSeparator).toLongOrNull() ?: return null
    val modified = signature.substring(modifiedSeparator + 1).toLongOrNull() ?: return null
    return LedgerEntry(
        name = signature.substring(0, sizeSeparator),
        sizeBytes = size,
        lastModified = modified,
        uri = uriField,
        mimeType = line.substring(last + 1).takeIf { it.isNotEmpty() },
    )
}

// --- Is the public copy still there? ---------------------------------------------------

internal enum class LiveCopyState { LIVE, ABSENT, UNCERTAIN }

/**
 * ABSENT is a certainty: the entry is not there, it is in the trash, or the real file is not
 * that one. Only ABSENT has the copy redone, and neither case ever deletes an original. An
 * entry still pending or a file that cannot be measured is UNCERTAIN: on a doubt nothing is
 * done, otherwise a memory card removed for a moment would have everything copied again.
 *
 * @param realSize the size of the real file, null if it could not be measured.
 */
internal fun liveCopyStateOf(
    rowFound: Boolean,
    isPending: Boolean,
    isTrashed: Boolean,
    realSize: Long?,
    expectedSize: Long,
): LiveCopyState = when {
    !rowFound || isTrashed -> LiveCopyState.ABSENT
    isPending || realSize == null -> LiveCopyState.UNCERTAIN
    realSize != expectedSize -> LiveCopyState.ABSENT
    else -> LiveCopyState.LIVE
}

internal enum class ExportVerdict(val dropsLedgerRow: Boolean) {
    CONFIRMED(false),
    COPY_MISSING(true),
    CONTENT_DIFFERS(true),
    UNVERIFIABLE(false),
}

/**
 * The last decision before deleting the only original. The comparison can take tens of
 * seconds, and meanwhile the copy can vanish: that is why it is looked at afterwards too, and
 * what is seen then is what counts.
 *
 * @param comparison null if the copy was not even read.
 * @param after the state measured once the comparison finished; null if it did not get that far.
 */
internal fun exportVerdict(
    before: LiveCopyState,
    comparison: ContentComparison?,
    after: LiveCopyState?,
): ExportVerdict = when {
    before == LiveCopyState.ABSENT -> ExportVerdict.COPY_MISSING
    before == LiveCopyState.UNCERTAIN -> ExportVerdict.UNVERIFIABLE
    comparison == ContentComparison.DIFFERENT -> ExportVerdict.CONTENT_DIFFERS
    comparison != ContentComparison.IDENTICAL -> ExportVerdict.UNVERIFIABLE
    after == LiveCopyState.LIVE -> ExportVerdict.CONFIRMED
    after == LiveCopyState.ABSENT -> ExportVerdict.COPY_MISSING
    else -> ExportVerdict.UNVERIFIABLE
}

internal sealed interface ExportCheckStart {
    data class Compare(val entry: LedgerEntry) : ExportCheckStart

    data object ContentDiffers : ExportCheckStart

    data object Unverifiable : ExportCheckStart
}

/**
 * Before the comparison, with what is on the disk and in the ledger.
 *
 * - An original that is absent or of another size is not the one that was copied: it changed.
 * - Without this file's line, but with one of the same name and size, the recorded copy is
 *   of an earlier file: this one was never copied.
 * - Without any line nothing is known.
 */
internal fun exportCheckStart(
    originalMatches: Boolean,
    ownEntry: LedgerEntry?,
    hasEntryWithSameName: Boolean,
): ExportCheckStart = when {
    !originalMatches -> ExportCheckStart.ContentDiffers
    ownEntry != null -> ExportCheckStart.Compare(ownEntry)
    hasEntryWithSameName -> ExportCheckStart.ContentDiffers
    else -> ExportCheckStart.Unverifiable
}

internal sealed interface OpenExportAction {
    data class Open(val uri: String) : OpenExportAction

    data object Recopy : OpenExportAction

    data object Missing : OpenExportAction
}

/**
 * A vanished copy with the original still in Incoming is redone: the line is forgotten and the
 * next round copies it again. Without the original there is nothing to redo it from.
 */
internal fun openExportAction(state: LiveCopyState, uri: String, originalPresent: Boolean): OpenExportAction =
    when {
        state == LiveCopyState.ABSENT && originalPresent -> OpenExportAction.Recopy
        state == LiveCopyState.LIVE -> OpenExportAction.Open(uri)
        else -> OpenExportAction.Missing
    }

private const val REEXPORT_MIN_INTERVAL_MS = 60L * 60L * 1000L

/**
 * A check round must not be able to redo the same copy over and over if the copy seems to
 * vanish every time. Whoever looks for it with a tap does not go through here: they looked just now.
 */
internal fun canReexport(lastReexportAtMs: Long?, nowMs: Long): Boolean =
    lastReexportAtMs == null || nowMs - lastReexportAtMs >= REEXPORT_MIN_INTERVAL_MS

// --- Export state for Dart -----------------------------------------------------------

internal enum class ExportPhase { PENDING, EXPORTED, FAILED_NO_SPACE, FAILED }

internal data class ExportView(
    val name: String,
    val sizeBytes: Long,
    val phase: ExportPhase,
    val canOpen: Boolean,
)

/**
 * A file downloaded again, identical, can have an old ledger line and a round in progress:
 * the round's state wins, being the current one.
 */
internal fun exportViews(
    ledger: Collection<LedgerEntry>,
    inProgress: Map<Pair<String, Long>, ExportPhase>,
): List<ExportView> {
    val views = LinkedHashMap<Pair<String, Long>, ExportView>()
    for (entry in ledger) {
        views[entry.name to entry.sizeBytes] = ExportView(
            entry.name,
            entry.sizeBytes,
            ExportPhase.EXPORTED,
            canOpenFile(entry.name, entry.mimeType),
        )
    }
    for ((key, phase) in inProgress) {
        views[key] = ExportView(key.first, key.second, phase, canOpen = false)
    }
    return views.values.toList()
}

// --- Opening a file ------------------------------------------------------------------

/**
 * What Android or another app would install or run. A P2P network also delivers fake films
 * with a program inside: a tap on the open action must not become an installation. It can always be
 * reached from the folder, but not with a button of ours.
 */
private val NEVER_OPENED_EXTENSIONS = setOf(
    "apk", "apks", "apkm", "xapk", "aab", "dex", "jar",
    "exe", "msi", "bat", "cmd", "com", "scr", "pif", "lnk", "sh", "ps1", "vbs",
    // Pages the browser would run, with scripts inside: they stay in the folder.
    "html", "htm", "xhtml", "xht", "shtml", "svg", "svgz", "mht", "mhtml",
)

/**
 * The same refusals, by type: a name without an extension, or with another one, that the
 * system still recognises as a package or a page would be opened by what runs it.
 */
private val NEVER_OPENED_MIME_TYPES = setOf(
    "application/vnd.android.package-archive",
    "text/html", "application/xhtml+xml", "image/svg+xml",
)

/** Trailing dots and spaces do not count: `film.apk ` is still an `.apk`. */
internal fun fileExtensionOf(name: String): String =
    name.trimEnd(' ', '.').substringAfterLast('.', "").lowercase()

internal fun canOpenFile(name: String, mimeType: String?): Boolean =
    fileExtensionOf(name) !in NEVER_OPENED_EXTENSIONS &&
        mimeType?.substringBefore(';')?.trim()?.lowercase() !in NEVER_OPENED_MIME_TYPES

/** @param lookup `MimeTypeMap`: passed in from outside because there are no Android types here. */
internal fun mimeTypeFor(name: String, lookup: (String) -> String?): String? =
    fileExtensionOf(name).takeIf { it.isNotEmpty() }?.let(lookup)

internal const val FALLBACK_MIME_TYPE = "application/octet-stream"

// --- Outcome of a copy ---------------------------------------------------------------

/** The message of an IOException from a full disk is the only trace: it has no type of its own. */
internal fun isNoSpaceError(error: Throwable): Boolean {
    var current: Throwable? = error
    while (current != null) {
        val message = current.message.orEmpty()
        if ("ENOSPC" in message || "No space left" in message) return true
        current = current.cause
    }
    return false
}

/** Stable for the same file, and never the service notification's. */
internal fun fileReadyNotificationId(signature: String, reservedId: Int): Int {
    val id = signature.hashCode() and Int.MAX_VALUE
    return if (id == reservedId) id + 1 else id
}
