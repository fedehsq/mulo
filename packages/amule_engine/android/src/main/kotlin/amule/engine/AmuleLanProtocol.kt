package amule.engine

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.security.MessageDigest
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/*
 * The home sharing protocol as the phone sees it, phase 1
 * (docs/plans/home_streaming_protocol.md): HTTP request, routing, authentication, byte
 * range, pairing, file ids and JSON. No Android types and no sockets: every function here is
 * tested against the shared fixtures (packages/amule_lan/test/fixtures/protocol), which the
 * Dart suite reads too.
 */

// --- Hex and hashes ---------------------------------------------------------------------

internal fun lanHex(bytes: ByteArray): String =
    bytes.joinToString("") { "%02x".format(it.toInt() and 0xFF) }

/** @return null if [hex] is not lowercase hex of even length. */
internal fun lanBytesOfHex(hex: String): ByteArray? {
    if (hex.length % 2 != 0 || !LOWER_HEX.matches(hex)) return null
    return ByteArray(hex.length / 2) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
}

private val LOWER_HEX = Regex("[0-9a-f]*")

internal fun sha256(bytes: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(bytes)

private fun hmacSha256(key: ByteArray, message: String): ByteArray =
    Mac.getInstance("HmacSHA256").run {
        init(SecretKeySpec(key, "HmacSHA256"))
        doFinal(message.toByteArray(Charsets.UTF_8))
    }

/** §2: the SHA-256 of the leaf certificate's DER, 64 hex. */
internal fun certificateFingerprint(der: ByteArray): String = lanHex(sha256(der))

/** §6.4: the port in decimal, the name already passed through [sanitizeDeviceName]. */
internal fun announceMac(secret: ByteArray, host: String, port: Int, fingerprint: String, name: String): String =
    lanHex(hmacSha256(secret, "amule-lan-announce-v1\n$host\n$port\n$fingerprint\n$name"))

/** §6.5. */
internal fun claimProof(secret: ByteArray, fingerprint: String): String =
    lanHex(hmacSha256(secret, "amule-lan-claim-v1\n$fingerprint"))

/** §7: the SHA-256 of the token's 64 ASCII bytes. The phone keeps only this. */
internal fun tokenSha256(token: String): String = lanHex(sha256(token.toByteArray(Charsets.US_ASCII)))

/** §9.1: stable and opaque, never a name or a path. */
internal fun lanFileId(signature: String): String =
    lanHex(sha256("amule-lan-file-v1\n$signature".toByteArray(Charsets.UTF_8))).substring(0, 32)

// --- Names -------------------------------------------------------------------------------

// A fixed set and not the platform's `trim`: Dart's and Kotlin's do not remove the same
// characters, and the same name would give two different MACs.
private fun isNameSpace(c: Char): Boolean =
    c == ' ' || c == '\u00A0' || c == '\u1680' || c in '\u2000'..'\u200A' || c == '\u2028' ||
        c == '\u2029' || c == '\u202F' || c == '\u205F' || c == '\u3000' || c == '\uFEFF'

private const val MAX_NAME_UNITS = 64

/** §6.2: the same function on both sides, for the announce's name too. */
internal fun sanitizeDeviceName(raw: String): String {
    var name = raw.filterNot { it in '\u0000'..'\u001F' || it in '\u007F'..'\u009F' }.trim(::isNameSpace)
    if (name.length > MAX_NAME_UNITS) name = name.substring(0, MAX_NAME_UNITS)
    if (name.isNotEmpty() && name.last().isHighSurrogate()) name = name.dropLast(1)
    return name.trimEnd(::isNameSpace)
}

/** §6.4: the phone's name in the client's list; empty becomes `Android`. */
internal fun phoneAnnounceName(deviceName: String?, model: String?): String =
    sanitizeDeviceName(deviceName?.takeIf { it.isNotBlank() } ?: model.orEmpty()).ifEmpty { "Android" }

// --- IPv4 --------------------------------------------------------------------------------

private val DOTTED_OCTET = Regex("0|[1-9][0-9]{0,2}")

/** Four decimal octets 0-255, no leading zeros: null for anything else. */
internal fun parseIpv4(text: String): Long? {
    val parts = text.split('.')
    if (parts.size != 4) return null
    var value = 0L
    for (part in parts) {
        if (!DOTTED_OCTET.matches(part)) return null
        val octet = part.toInt()
        if (octet > 255) return null
        value = (value shl 8) or octet.toLong()
    }
    return value
}

internal fun formatIpv4(value: Long): String =
    listOf(24, 16, 8, 0).joinToString(".") { ((value shr it) and 0xFF).toString() }

/** [prefix] is `"a.b.c.d/n"`, as [wifiNetworkOf] writes it. */
internal fun ipv4InPrefix(address: String, prefix: String): Boolean {
    val host = parseIpv4(address) ?: return false
    val base = parseIpv4(prefix.substringBefore('/')) ?: return false
    val length = prefix.substringAfter('/', "").toIntOrNull()?.takeIf { it in 0..32 } ?: return false
    return (host and ipv4Mask(length)) == (base and ipv4Mask(length))
}

internal fun ipv4Mask(length: Int): Long = if (length == 0) 0L else (0xFFFFFFFFL shl (32 - length)) and 0xFFFFFFFFL

// --- HTTP request --------------------------------------------------------------------------

internal data class LanRequestHead(
    val method: String,
    val target: String,
    val version: String,
    val headers: List<Pair<String, String>>,
) {
    /** Every line with that name, case-insensitive, in order. */
    fun values(name: String): List<String> =
        headers.filter { it.first.equals(name, ignoreCase = true) }.map { it.second }
}

internal sealed interface LanHeadRead {
    /** The connection closed before a byte: nothing to answer. */
    data object Closed : LanHeadRead

    data object Malformed : LanHeadRead

    data class Ok(val head: LanRequestHead) : LanHeadRead
}

internal const val MAX_REQUEST_LINE_BYTES = 2 * 1024
internal const val MAX_HEADER_BYTES = 8 * 1024
internal const val MAX_HEADER_LINES = 50
internal const val MAX_REQUEST_BODY_BYTES = 4 * 1024

private val METHOD_TOKEN = Regex("[A-Za-z]+")
private val HEADER_NAME = Regex("[!#$%&'*+.^_`|~0-9A-Za-z-]+")

/**
 * §10: request line at most 2 KiB, headers 8 KiB and 50 lines. Reads byte by byte up to the
 * empty line and no further: the body stays in the stream. Headers are read as ISO-8859-1 and
 * the value is kept as is (whoever uses it trims the spaces it wants).
 */
internal fun readLanRequestHead(input: InputStream): LanHeadRead {
    val first = input.read()
    if (first < 0) return LanHeadRead.Closed
    val requestLine = readLine(input, first, MAX_REQUEST_LINE_BYTES) ?: return LanHeadRead.Malformed
    val parts = requestLine.split(' ')
    if (parts.size != 3 || !METHOD_TOKEN.matches(parts[0]) || parts[1].isEmpty()) return LanHeadRead.Malformed
    if (parts[2] != "HTTP/1.1" && parts[2] != "HTTP/1.0") return LanHeadRead.Malformed
    val headers = ArrayList<Pair<String, String>>()
    var headerBytes = 0
    while (true) {
        val next = input.read()
        if (next < 0) return LanHeadRead.Malformed
        val line = readLine(input, next, MAX_HEADER_BYTES - headerBytes) ?: return LanHeadRead.Malformed
        if (line.isEmpty()) break
        headerBytes += line.length + 2
        if (headers.size >= MAX_HEADER_LINES) return LanHeadRead.Malformed
        val colon = line.indexOf(':')
        if (colon <= 0) return LanHeadRead.Malformed
        val name = line.substring(0, colon)
        if (!HEADER_NAME.matches(name)) return LanHeadRead.Malformed
        headers += name to line.substring(colon + 1)
    }
    return LanHeadRead.Ok(LanRequestHead(parts[0], parts[1], parts[2], headers))
}

/** The line up to CRLF (or LF), without the terminator; null past [limit] or at end of stream. */
private fun readLine(input: InputStream, first: Int, limit: Int): String? {
    val line = ByteArrayOutputStream()
    var current = first
    while (true) {
        if (current < 0) return null
        if (current == '\n'.code) break
        if (line.size() >= limit) return null
        line.write(current)
        current = input.read()
    }
    val bytes = line.toByteArray()
    val length = if (bytes.isNotEmpty() && bytes.last() == '\r'.code.toByte()) bytes.size - 1 else bytes.size
    return String(bytes, 0, length, Charsets.ISO_8859_1)
}

internal sealed interface LanBodyLength {
    data object None : LanBodyLength

    data object Invalid : LanBodyLength

    data class Exactly(val bytes: Int) : LanBodyLength
}

/** §9: `Content-Length` only, at most 4 KiB; a chunked body is refused. */
internal fun lanBodyLengthOf(head: LanRequestHead): LanBodyLength {
    if (head.values("Transfer-Encoding").isNotEmpty()) return LanBodyLength.Invalid
    val declared = head.values("Content-Length")
    if (declared.isEmpty()) return LanBodyLength.None
    if (declared.size > 1) return LanBodyLength.Invalid
    val value = declared.single().trim(' ', '\t')
    if (!Regex("[0-9]{1,5}").matches(value)) return LanBodyLength.Invalid
    val bytes = value.toInt()
    return if (bytes > MAX_REQUEST_BODY_BYTES) LanBodyLength.Invalid else LanBodyLength.Exactly(bytes)
}

/** JSON responses keep the connection alive, except with `Connection: close` or HTTP/1.0. */
internal fun lanRequestWantsClose(head: LanRequestHead): Boolean =
    head.version == "HTTP/1.0" ||
        head.values("Connection").any { value ->
            value.split(',').any { it.trim(' ', '\t').equals("close", ignoreCase = true) }
        }

// --- Authentication ----------------------------------------------------------------------

private val BEARER = Regex("[Bb][Ee][Aa][Rr][Ee][Rr] ([0-9a-f]{64})")

/** §7: a single `Authorization` line, scheme case-insensitive, token in lowercase. */
internal fun bearerTokenOf(authorization: List<String>): String? {
    val value = authorization.singleOrNull()?.trim(' ', '\t') ?: return null
    return BEARER.matchEntire(value)?.groupValues?.get(1)
}

/** A paired client as the phone stores it: not the token, only its hash. */
internal data class LanClientRecord(
    val id: String,
    val name: String,
    val tokenSha256: String,
    val pairedAtMs: Long,
)

/**
 * Compares the hash with **every** client, without stopping at the first: the timing must not
 * tell how many come before the right one.
 */
internal fun clientOfToken(token: String, clients: List<LanClientRecord>): LanClientRecord? {
    val hash = sha256(token.toByteArray(Charsets.US_ASCII))
    var found: LanClientRecord? = null
    for (client in clients) {
        val stored = lanBytesOfHex(client.tokenSha256) ?: continue
        if (MessageDigest.isEqual(hash, stored) && found == null) found = client
    }
    return found
}

// --- Routing -------------------------------------------------------------------------------

internal const val LAN_PROTOCOL_VERSION = 1
internal const val LAN_MAX_STREAMS_PER_CLIENT = 2
internal const val LAN_MAX_STREAMS_TOTAL = 4

internal sealed interface LanRoute {
    /** An error from the §10 table. [allow] only with a `405`. */
    data class Fail(val code: String, val allow: String? = null) : LanRoute

    data object Claim : LanRoute

    data class Info(val client: LanClientRecord) : LanRoute

    data class DeleteSelf(val client: LanClientRecord) : LanRoute

    data class ListFiles(val client: LanClientRecord) : LanRoute

    data class Content(val client: LanClientRecord, val fileId: String, val head: Boolean) : LanRoute
}

private val VERSION_SEGMENT = Regex("v(0|[1-9][0-9]*)")
private val FILE_ID = Regex("[0-9a-f]{32}")

/**
 * §8, in order: a path outside the API, the version, the one route without a token, the
 * token, then the routes. Nobody reads the query and nothing is decoded: the comparison is
 * byte by byte.
 */
internal fun routeLanRequest(
    method: String,
    target: String,
    authorization: List<String>,
    clients: List<LanClientRecord>,
): LanRoute {
    val path = target.substringBefore('?')
    if (!path.startsWith("/api/")) return LanRoute.Fail("not_found")
    val afterApi = path.substring("/api/".length)
    val segment = afterApi.substringBefore('/')
    if (!VERSION_SEGMENT.matches(segment)) return LanRoute.Fail("not_found")
    if (segment != "v$LAN_PROTOCOL_VERSION") return LanRoute.Fail("unsupported_version")
    val route = afterApi.substring(segment.length)

    if (route == "/pairing/claim") {
        return if (method == "POST") LanRoute.Claim else LanRoute.Fail("method_not_allowed", "POST")
    }

    val client = bearerTokenOf(authorization)?.let { clientOfToken(it, clients) }
        ?: return LanRoute.Fail("unauthorized")

    fun only(allowed: String, ok: () -> LanRoute): LanRoute =
        if (method == allowed) ok() else LanRoute.Fail("method_not_allowed", allowed)

    when (route) {
        "/info" -> return only("GET") { LanRoute.Info(client) }
        "/clients/self" -> return only("DELETE") { LanRoute.DeleteSelf(client) }
        "/files" -> return only("GET") { LanRoute.ListFiles(client) }
    }
    val parts = route.split('/')
    if (parts.size == 4 && parts[0].isEmpty() && parts[1] == "files" && parts[2].isNotEmpty() && parts[3] == "content") {
        if (method != "GET" && method != "HEAD") return LanRoute.Fail("method_not_allowed", "GET, HEAD")
        if (!FILE_ID.matches(parts[2])) return LanRoute.Fail("file_not_found")
        return LanRoute.Content(client, parts[2], head = method == "HEAD")
    }
    return LanRoute.Fail("not_found")
}

// --- Pairing -----------------------------------------------------------------------------

internal sealed interface ClaimDecision {
    data class Fail(val code: String) : ClaimDecision

    data object Accept : ClaimDecision
}

private val PROOF = Regex("[0-9a-f]{64}")

/**
 * §6.5: first the pending pairing, then the body, then the proof, in constant time. A wrong
 * proof does not close the wait: anyone on the network could cancel it.
 *
 * @param expectedProof null if no pairing is pending
 * @param body null if the request has no body
 */
internal fun decideClaim(expectedProof: String?, body: String?): ClaimDecision {
    if (expectedProof == null) return ClaimDecision.Fail("pairing_closed")
    val proof = body?.let(::jsonObjectOrNull)?.opt("proof") as? String
    if (proof == null || !PROOF.matches(proof)) return ClaimDecision.Fail("bad_request")
    val matches = MessageDigest.isEqual(proof.toByteArray(Charsets.US_ASCII), expectedProof.toByteArray(Charsets.US_ASCII))
    return if (matches) ClaimDecision.Accept else ClaimDecision.Fail("pairing_proof_invalid")
}

private fun jsonObjectOrNull(text: String): JSONObject? = try {
    JSONObject(text)
} catch (_: JSONException) {
    null
}

// --- Byte range ----------------------------------------------------------------------------

internal sealed interface LanRangeDecision {
    /** The bytes `[start, end]`, both ends included; [partial] with a `206`. */
    data class Serve(val start: Long, val end: Long, val partial: Boolean) : LanRangeDecision

    data object Reject : LanRangeDecision
}

// Dart's `\s` is ECMAScript's, Java's is ASCII only: on a header read as ISO-8859-1 the
// class is written by hand, and digits are ASCII only.
private const val RANGE_SPACE = "[\\t\\n\\u000B\\f\\r \\u00A0]*"
private val RANGE = Regex("${RANGE_SPACE}bytes$RANGE_SPACE=$RANGE_SPACE([0-9]*)$RANGE_SPACE-$RANGE_SPACE([0-9]*)$RANGE_SPACE")

/**
 * §9: the same decision as the preview's `decideRange`, with every byte available. A number
 * that does not fit a 64-bit Long is a `416`, as are several `Range` lines.
 */
internal fun decideLanRange(rangeHeaders: List<String>, sizeBytes: Long): LanRangeDecision {
    if (sizeBytes <= 0) return LanRangeDecision.Reject
    if (rangeHeaders.isEmpty()) return LanRangeDecision.Serve(0, sizeBytes - 1, partial = false)
    val header = rangeHeaders.singleOrNull() ?: return LanRangeDecision.Reject
    val match = RANGE.matchEntire(header) ?: return LanRangeDecision.Reject
    val first = match.groupValues[1]
    val last = match.groupValues[2]
    val start: Long
    val end: Long
    if (first.isEmpty()) {
        val suffix = last.toLongOrNull()
        if (suffix == null || suffix == 0L) return LanRangeDecision.Reject
        start = maxOf(0L, sizeBytes - suffix)
        end = sizeBytes - 1
    } else {
        val from = first.toLongOrNull()
        val to = if (last.isEmpty()) sizeBytes - 1 else last.toLongOrNull()
        if (from == null || to == null || to < from) return LanRangeDecision.Reject
        start = from
        end = minOf(to, sizeBytes - 1)
    }
    if (start >= sizeBytes) return LanRangeDecision.Reject
    return LanRangeDecision.Serve(start, end, partial = true)
}

// --- File ----------------------------------------------------------------------------------

internal data class LanMedia(val kind: String, val mimeType: String)

private val LAN_MEDIA = mapOf(
    "mkv" to LanMedia("video", "video/x-matroska"),
    "webm" to LanMedia("video", "video/webm"),
    "mp4" to LanMedia("video", "video/mp4"),
    "m4v" to LanMedia("video", "video/mp4"),
    "mov" to LanMedia("video", "video/quicktime"),
    "avi" to LanMedia("video", "video/x-msvideo"),
    "mpg" to LanMedia("video", "video/mpeg"),
    "mpeg" to LanMedia("video", "video/mpeg"),
    "ts" to LanMedia("video", "video/mp2t"),
    "m2ts" to LanMedia("video", "video/mp2t"),
    "wmv" to LanMedia("video", "video/x-ms-wmv"),
    "ogv" to LanMedia("video", "video/ogg"),
    "mka" to LanMedia("audio", "audio/x-matroska"),
    "mp3" to LanMedia("audio", "audio/mpeg"),
    "m4a" to LanMedia("audio", "audio/mp4"),
    "aac" to LanMedia("audio", "audio/aac"),
    "flac" to LanMedia("audio", "audio/flac"),
    "ogg" to LanMedia("audio", "audio/ogg"),
    "oga" to LanMedia("audio", "audio/ogg"),
    "opus" to LanMedia("audio", "audio/ogg"),
    "wav" to LanMedia("audio", "audio/wav"),
    "wma" to LanMedia("audio", "audio/x-ms-wma"),
)

/**
 * §9.1: audio and video only, and never what [canOpenFile] refuses. A wider list than the
 * preview's: mpv reads a finished file in any container.
 */
internal fun lanMediaOf(name: String): LanMedia? =
    LAN_MEDIA[fileExtensionOf(name)]?.takeIf { canOpenFile(name, it.mimeType) }

/** A finished original in `Incoming`, as the shell reads it from disk. */
internal data class IncomingFile(val name: String, val sizeBytes: Long, val lastModified: Long)

internal data class LanFileEntry(
    val id: String,
    val source: IncomingFile,
    val displayName: String,
    val media: LanMedia,
)

/** §9: the whole list, newest first; whatever is not audio or video is left out. */
internal fun lanFileEntries(files: List<IncomingFile>): List<LanFileEntry> =
    files.mapNotNull { file ->
        val media = lanMediaOf(file.name) ?: return@mapNotNull null
        LanFileEntry(
            id = lanFileId(exportSignature(file.name, file.sizeBytes, file.lastModified)),
            source = file,
            displayName = exportDisplayName(file.name),
            media = media,
        )
    }.sortedByDescending { it.source.lastModified }

// --- JSON ----------------------------------------------------------------------------------

private val ERROR_STATUS = mapOf(
    "bad_request" to 400,
    "unauthorized" to 401,
    "unsupported_version" to 404,
    "not_found" to 404,
    "method_not_allowed" to 405,
    "pairing_closed" to 403,
    "pairing_proof_invalid" to 403,
    "file_not_found" to 404,
    "file_unavailable" to 503,
    "range_not_satisfiable" to 416,
    "too_many_streams" to 503,
    "playback_stopped" to 409,
    "internal_error" to 500,
)

// In English, for the client's logs; never a path.
private val ERROR_MESSAGE = mapOf(
    "bad_request" to "Malformed request.",
    "unauthorized" to "Missing or invalid token.",
    "unsupported_version" to "Unsupported protocol version.",
    "not_found" to "No such route.",
    "method_not_allowed" to "Method not allowed on this route.",
    "pairing_closed" to "No pairing is pending.",
    "pairing_proof_invalid" to "The pairing proof does not match.",
    "file_not_found" to "No such file.",
    "file_unavailable" to "The file cannot be read.",
    "range_not_satisfiable" to "Range not satisfiable.",
    "too_many_streams" to "Too many streams.",
    "playback_stopped" to "Playback stopped on the phone.",
    "internal_error" to "Internal error.",
)

/** §10: the closed list of codes. A code not in it is a bug of whoever writes here. */
internal fun lanErrorStatus(code: String): Int = checkNotNull(ERROR_STATUS[code]) { "Unknown code: $code" }

internal fun lanErrorJson(code: String): String =
    JSONObject().put(
        "error",
        JSONObject().put("code", code).put("message", ERROR_MESSAGE.getValue(code)),
    ).toString()

internal fun lanInfoJson(client: LanClientRecord): String =
    JSONObject()
        .put("protocolVersions", JSONArray().put(LAN_PROTOCOL_VERSION))
        .put("clientId", client.id)
        .put("clientName", client.name)
        .put("maxStreamsPerClient", LAN_MAX_STREAMS_PER_CLIENT)
        .toString()

internal fun lanFilesJson(entries: List<LanFileEntry>): String {
    val files = JSONArray()
    for (entry in entries) {
        files.put(
            JSONObject()
                .put("id", entry.id)
                .put("name", entry.displayName)
                .put("sizeBytes", entry.source.sizeBytes)
                .put("mimeType", entry.media.mimeType)
                .put("kind", entry.media.kind)
                .put("state", "complete")
                .put("completedAtMs", entry.source.lastModified),
        )
    }
    return JSONObject().put("files", files).toString()
}

internal fun lanClaimResponseJson(token: String, clientId: String): String =
    JSONObject().put("token", token).put("clientId", clientId).toString()

internal fun announceJson(host: String, port: Int, fingerprint: String, name: String, mac: String): String =
    JSONObject()
        .put("host", host)
        .put("port", port)
        .put("fingerprint", fingerprint)
        .put("name", name)
        .put("mac", mac)
        .toString()
