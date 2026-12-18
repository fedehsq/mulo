package amule.engine

/*
 * Who is playing what, from the phone (§9 and §13 of docs/plans/home_streaming_protocol.md):
 * the app's banner and the notification's line. No Android types: AmuleLanSharing keeps the
 * state under its lock and applies it.
 */

/**
 * After a file's last stream, how long it is still shown. mpv reopens the connection at every
 * seek, and between the close and the reopen there is no stream: without this tail the banner
 * would disappear and come back at every seek.
 */
internal const val LAN_PLAYBACK_LINGER_MS = 10_000L

/** A stream opened by the server: which client reads which file (the index id, §9). */
internal data class LanStreamFact(val clientId: String, val fileId: String)

/**
 * @param shown what is shown, once per client and file, in an order that does not change
 *   between a stream and its tail
 * @param lingering for each playback with no streams, when it lost the last one; a client
 *   streaming another file has none
 * @param nextExpiryMs when the first tail expires; null with no tails
 */
internal data class LanPlaybacks(
    val shown: List<LanStreamFact>,
    val lingering: Map<LanStreamFact, Long>,
    val nextExpiryMs: Long?,
)

/**
 * @param previous the streams of last time
 * @param streams the streams now
 * @param lingering the earlier tails, as the last call returned them
 * @param blocked the clients whose playback the phone stopped: not shown, and their tails go at once,
 *   otherwise the banner would stay 10 s after the tap
 * @param nowMs a monotonic clock
 */
internal fun lanPlaybacksOf(
    previous: List<LanStreamFact>,
    streams: List<LanStreamFact>,
    lingering: Map<LanStreamFact, Long>,
    blocked: Set<String>,
    nowMs: Long,
): LanPlaybacks {
    val live = streams.filter { it.clientId !in blocked }.toSet()
    // A client streaming another file has moved on: its old file's tail would show one device as
    // two («Playing on 2 devices», and two lines in the banner) for ten seconds.
    val liveClients = live.map { it.clientId }.toSet()
    val ended = previous.toSet() - live
    val updated = (lingering + ended.filter { it !in lingering }.associateWith { nowMs })
        .filter { (fact, sinceMs) ->
            fact !in live && fact.clientId !in blocked && fact.clientId !in liveClients &&
                nowMs - sinceMs < LAN_PLAYBACK_LINGER_MS
        }
    val shown = (live + updated.keys).sortedWith(compareBy({ it.clientId }, { it.fileId }))
    return LanPlaybacks(
        shown = shown,
        lingering = updated,
        nextExpiryMs = updated.values.minOrNull()?.plus(LAN_PLAYBACK_LINGER_MS),
    )
}

internal enum class LanBlockEvent {
    /** The phone stopped this client's playback. */
    STOPPED,

    /** The client asked for the file list: every reopen does (§9). */
    FILES_LISTED,
}

/**
 * A stopped client gets `playback_stopped` for every content request (§10) until it asks for
 * the list again: a player that reconnects by itself does not restart, whoever reopens the file
 * does. The block lives in memory, and a restart of the service clears it.
 */
internal fun lanBlockedAfter(blocked: Set<String>, clientId: String, event: LanBlockEvent): Set<String> = when (event) {
    LanBlockEvent.STOPPED -> blocked + clientId
    LanBlockEvent.FILES_LISTED -> blocked - clientId
}
