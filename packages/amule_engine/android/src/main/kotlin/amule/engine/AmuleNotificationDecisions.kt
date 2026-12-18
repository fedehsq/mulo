package amule.engine

import org.json.JSONException
import org.json.JSONObject

/*
 * The service's ongoing notification (§5.3 of docs/plans/home_streaming_protocol.md) and the speeds
 * it shows: what it says in each state, when to read amuleapi, how to read its replies.
 * No Android types: the service turns them into texts and applies them.
 */

// --- Speeds and active downloads -----------------------------------------------------------

internal const val TRANSFER_POLL_INTERVAL_MS = 5_000L

/** One amuleapi read: the speeds in bytes per second, and how many downloads are active. */
internal data class TransferSample(val downBps: Long, val upBps: Long, val active: Int)

/**
 * Read only if someone can see the result: with the engine actually running, the screen on
 * and notifications allowed. With the screen off every read would wake the CPU every 5 s
 * for a notification nobody looks at.
 */
internal fun transferPollWanted(
    engineRunning: Boolean,
    suspended: Boolean,
    interactive: Boolean,
    notificationsEnabled: Boolean,
): Boolean = engineRunning && !suspended && interactive && notificationsEnabled

/**
 * The last read stays when reads stop only because nobody is looking (screen off,
 * notifications denied): the downloads go on, and going back to «Ready to download» would be
 * false. It goes when the engine no longer runs or waits for Wi-Fi, where it downloads nothing.
 */
internal fun transferSampleKept(sample: TransferSample?, engineRunning: Boolean, suspended: Boolean): TransferSample? =
    sample.takeIf { engineRunning && !suspended }

/**
 * Failed reads in a row after which the last sample goes. A single failure (a timeout, a login
 * amuleapi refuses for a while) is not news: dropping the sample on it turned the title into
 * «Ready to download» and back every 5 s. Three in a row (15 s) say amuleapi is really not
 * answering, and a count of downloads it can no longer confirm would then be false.
 */
internal const val TRANSFER_FAILURES_KEPT = 3

/**
 * @param sample what the notification shows
 * @param live [sample] comes from the read just made, so its speeds are shown
 * @param failures failed reads in a row, to pass back at the next read
 */
internal data class TransferReadState(val sample: TransferSample?, val live: Boolean, val failures: Int)

/**
 * A read that fails keeps the previous sample, with its speeds no longer shown (they are
 * stale), for up to [TRANSFER_FAILURES_KEPT] failures in a row; the next success resets it.
 * The other bound is [transferSampleKept]: the sample goes when the engine stops running.
 *
 * @param previous the sample shown so far
 * @param read the read just made, null if it failed
 * @param failures failed reads in a row before this one
 */
internal fun transferSampleAfterRead(previous: TransferSample?, read: TransferSample?, failures: Int): TransferReadState {
    if (read != null) return TransferReadState(read, live = true, failures = 0)
    val failed = failures + 1
    return TransferReadState(previous.takeIf { failed < TRANSFER_FAILURES_KEPT }, live = false, failures = failed)
}

// They work on the disk: let them finish even without sources.
private val DISK_WORK_STATUSES = setOf("hashing", "allocating", "completing")

// Active only if they are receiving or have someone to receive from.
private val TRANSFER_STATUSES = setOf("downloading", "waiting")

/**
 * The rule of `amule_api`'s `downloadsInProgress` (the names are those of
 * `downloadStatusFromWire`): amuled says `downloading` even of a file nobody has, and
 * «Downloading» for a file that cannot be found would be false. Paused, stopped, finished,
 * broken, out of space or unknown is not active.
 */
private fun downloadIsActive(download: JSONObject): Boolean {
    val status = download.optString("status")
    if (status in DISK_WORK_STATUSES) return true
    if (status !in TRANSFER_STATUSES) return false
    val sources = download.optJSONObject("sources")
    val transferring = sources?.optInt("transferring") ?: 0
    val available = (sources?.optInt("total") ?: 0) - (sources?.optInt("unavailable") ?: 0)
    return download.optLong("speed_bytes_per_second") > 0 || transferring > 0 || available > 0
}

/**
 * @param statusJson the body of `GET /api/v1/status`
 * @param downloadsJson the body of `GET /api/v1/downloads` without `status`, which excludes the finished ones
 * @return null if either does not have the expected shape
 */
internal fun parseTransferSample(statusJson: String, downloadsJson: String): TransferSample? = try {
    val speeds = JSONObject(statusJson).getJSONObject("speeds")
    val downloads = JSONObject(downloadsJson).getJSONArray("downloads")
    val active = (0 until downloads.length()).count { index -> downloadIsActive(downloads.getJSONObject(index)) }
    TransferSample(
        downBps = speeds.getLong("download_speed_bytes_per_second"),
        upBps = speeds.getLong("upload_speed_bytes_per_second"),
        active = active,
    )
} catch (_: JSONException) {
    null
}

// --- The notification (§5.3) ---------------------------------------------------------------

internal enum class NotificationHeadline {
    ENGINE_STARTING,

    /** The engine runs, but what it downloads is not known (yet): no line below. */
    ENGINE_RUNNING,
    READY,
    DOWNLOADING,
    WAITING_WIFI,
    METERED_WIFI,

    /** Neither the engine nor sharing is wanted: the service is about to go. */
    ENGINE_STOPPED,
    SHARING_ONLY,
    SHARING_ONLY_PAUSED,
}

internal enum class NotificationAction { STOP_ENGINE, STOP_SHARING }

/**
 * @param sharing the extra sharing line: only with the engine wanted, where the title
 *   talks about the engine, and dropped while someone is playing
 * @param sample the last read: only with [NotificationHeadline.DOWNLOADING], for the count
 * @param speedsLive the speeds line is shown: the read is current, not the one left
 *   over from before the reads stopped
 * @param playbacks who is playing, in every state: with at least one the title talks about them,
 *   no longer about [headline]. With file names the notification goes private: see [privateContent]
 * @param bodyShown the line under [headline] is shown: while someone is playing only the one
 *   the person must know about stays, see [PLAYBACK_KEEPS_BODY]
 */
internal data class ServiceNotification(
    val headline: NotificationHeadline,
    val sharing: SharingShown,
    val action: NotificationAction,
    val sample: TransferSample? = null,
    val playbacks: List<LanPlaybackView> = emptyList(),
    val speedsLive: Boolean = false,
    val bodyShown: Boolean = true,
) {
    /**
     * File names are not readable on the lock screen, as for a finished file: the
     * public version only says a device is playing.
     */
    val privateContent: Boolean get() = playbacks.isNotEmpty()
}

/**
 * The states whose line stays under who is playing. The speeds, because it is still downloading;
 * the missing or metered Wi-Fi and the paused sharing, because they stop something and
 * wait for the person. Dropped: «not downloading anything», «sharing the files» (whoever
 * is playing already says so), the engine starting or stopping (a moment). It was: title «Ready to
 * download», then the playback, then two lines saying something else (Galaxy A15, 2026-11-27).
 */
private val PLAYBACK_KEEPS_BODY = setOf(
    NotificationHeadline.DOWNLOADING,
    NotificationHeadline.WAITING_WIFI,
    NotificationHeadline.METERED_WIFI,
    NotificationHeadline.SHARING_ONLY_PAUSED,
)

/**
 * The title says what the phone is doing, the body what to expect. While a device
 * is playing, the notification talks about that: the sharing line goes, and the state
 * line stays only in [PLAYBACK_KEEPS_BODY]. With the engine stopped the
 * service stays up only to serve, and the action closes that: the stop action would have nothing to
 * stop.
 *
 * @param engineAlive amuled is alive: without it, an engine wanted and not suspended is starting
 * @param sample the last read of [AmuleTransferStats], null if there is none: see [transferSampleKept]
 * @param speedsLive [sample] comes from the reads in progress; without it, its speeds are stale
 * @param playbacks who is playing now, from [AmuleLanSharing.playbacks]: lines only, without
 *   an action (which is in the app's banner)
 */
internal fun serviceNotificationOf(
    engineWanted: Boolean,
    engineAlive: Boolean,
    suspended: Boolean,
    onMeteredWifi: Boolean,
    sharing: SharingShown,
    sample: TransferSample?,
    speedsLive: Boolean,
    playbacks: List<LanPlaybackView>,
): ServiceNotification {
    val state = stateNotificationOf(engineWanted, engineAlive, suspended, onMeteredWifi, sharing, sample, speedsLive, playbacks)
    if (playbacks.isEmpty()) return state
    return state.copy(sharing = SharingShown.NONE, bodyShown = state.headline in PLAYBACK_KEEPS_BODY)
}

private fun stateNotificationOf(
    engineWanted: Boolean,
    engineAlive: Boolean,
    suspended: Boolean,
    onMeteredWifi: Boolean,
    sharing: SharingShown,
    sample: TransferSample?,
    speedsLive: Boolean,
    playbacks: List<LanPlaybackView>,
): ServiceNotification {
    if (!engineWanted) {
        return when (sharing) {
            // A moment, between a user stop and the service's exit: sharing is already off.
            SharingShown.NONE -> ServiceNotification(NotificationHeadline.ENGINE_STOPPED, SharingShown.NONE, NotificationAction.STOP_ENGINE, playbacks = playbacks)
            SharingShown.ON -> ServiceNotification(NotificationHeadline.SHARING_ONLY, SharingShown.NONE, NotificationAction.STOP_SHARING, playbacks = playbacks)
            SharingShown.PAUSED -> ServiceNotification(NotificationHeadline.SHARING_ONLY_PAUSED, SharingShown.NONE, NotificationAction.STOP_SHARING, playbacks = playbacks)
        }
    }
    val headline = when {
        suspended && onMeteredWifi -> NotificationHeadline.METERED_WIFI
        suspended -> NotificationHeadline.WAITING_WIFI
        !engineAlive -> NotificationHeadline.ENGINE_STARTING
        sample == null -> NotificationHeadline.ENGINE_RUNNING
        sample.active > 0 -> NotificationHeadline.DOWNLOADING
        else -> NotificationHeadline.READY
    }
    val shownSample = sample.takeIf { headline == NotificationHeadline.DOWNLOADING }
    return ServiceNotification(headline, sharing, NotificationAction.STOP_ENGINE, shownSample, playbacks, speedsLive && shownSample != null)
}
