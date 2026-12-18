package amule.engine

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Log
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FilterOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.math.BigInteger
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketException
import java.security.GeneralSecurityException
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Principal
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import java.util.Date
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import javax.net.ssl.KeyManager
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLEngine
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket
import javax.net.ssl.X509ExtendedKeyManager
import javax.net.ssl.X509KeyManager
import javax.security.auth.x500.X500Principal

/**
 * The phone's TLS identity: an EC P-256 key in `AndroidKeyStore`, which never leaves the
 * phone, with the self-signed certificate the keystore generates with it (§2 of
 * docs/plans/home_streaming_protocol.md). The client recognises it by fingerprint, never by name.
 */
internal class LanIdentity(val sslContext: SSLContext, val fingerprint: String) {
    companion object {
        private const val TAG = "AmuleLanIdentity"
        private const val KEYSTORE = "AndroidKeyStore"
        private const val ALIAS = "amule_engine_lan_tls"

        // The client ignores the dates; a TLS stack that refused an expired self-signed
        // certificate before calling the check would end every pairing on that day.
        private const val NOT_BEFORE_MS = 946_684_800_000L // 2000-01-01
        private const val NOT_AFTER_MS = 4_102_444_800_000L // 2100-01-01

        /**
         * @param onCreated called if the key was missing and was created now: the caller
         *   deletes the clients and networks paired with the earlier one, before listening.
         */
        fun loadOrCreate(onCreated: () -> Unit): LanIdentity {
            val keyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            if (!keyStore.containsAlias(ALIAS)) {
                generate()
                onCreated()
            }
            val certificate = keyStore.getCertificate(ALIAS) as X509Certificate
            val key = keyStore.getKey(ALIAS, null) as PrivateKey
            val context = SSLContext.getInstance("TLS")
            context.init(keyManagers(keyStore, key, certificate), null, null)
            return LanIdentity(context, certificateFingerprint(certificate.encoded))
        }

        private fun generate() {
            val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                // Conscrypt signs the handshake with NONEwithECDSA.
                .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256)
                // Neutral: no app identity in a certificate anyone can see.
                .setCertificateSubject(X500Principal("CN=amule-lan"))
                .setCertificateSerialNumber(BigInteger.ONE)
                .setCertificateNotBefore(Date(NOT_BEFORE_MS))
                .setCertificateNotAfter(Date(NOT_AFTER_MS))
                .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYSTORE).apply {
                initialize(spec)
                generateKeyPair()
            }
        }

        /**
         * The system factory over the keystore, if it offers the key: the simplest way, to be
         * verified on the phone (§15). If it does not, a manager that returns the one alias,
         * its key and a chain made of the leaf alone.
         */
        private fun keyManagers(keyStore: KeyStore, key: PrivateKey, certificate: X509Certificate): Array<KeyManager> {
            try {
                val factory = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
                factory.init(keyStore, null)
                val manager = factory.keyManagers.filterIsInstance<X509KeyManager>().firstOrNull()
                val alias = manager?.chooseServerAlias("EC", null, null)
                if (alias != null && manager.getPrivateKey(alias) != null) return factory.keyManagers
                Log.i(TAG, "The KeyManagerFactory does not offer the keystore key: using the single-alias manager")
            } catch (e: GeneralSecurityException) {
                Log.i(TAG, "KeyManagerFactory unusable (${e.javaClass.simpleName}): using the single-alias manager")
            }
            return arrayOf(SingleKeyManager(key, arrayOf(certificate)))
        }
    }

    private class SingleKeyManager(
        private val key: PrivateKey,
        private val chain: Array<X509Certificate>,
    ) : X509ExtendedKeyManager() {
        private fun serves(keyType: String?) = keyType == null || keyType.startsWith("EC")

        override fun getClientAliases(keyType: String?, issuers: Array<out Principal>?): Array<String>? = null

        override fun chooseClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?): String? =
            null

        override fun getServerAliases(keyType: String?, issuers: Array<out Principal>?): Array<String>? =
            if (serves(keyType)) arrayOf(ALIAS) else null

        override fun chooseServerAlias(keyType: String?, issuers: Array<out Principal>?, socket: Socket?): String? =
            if (serves(keyType)) ALIAS else null

        override fun chooseEngineServerAlias(keyType: String?, issuers: Array<out Principal>?, engine: SSLEngine?): String? =
            if (serves(keyType)) ALIAS else null

        override fun getCertificateChain(alias: String?): Array<X509Certificate>? = if (alias == ALIAS) chain else null

        override fun getPrivateKey(alias: String?): PrivateKey? = if (alias == ALIAS) key else null
    }
}

/** What the server asks of whoever holds the state: clients, pending pairing, files. */
internal interface LanBackend {
    fun clients(): List<LanClientRecord>

    /** Decides the claim ([decideClaim]) and, if accepted, issues the token: in a single step. */
    fun claim(body: String?): ClaimReply

    fun revoke(clientId: String)

    /** The whole list, rebuilt: it is also the index of the ids. */
    fun listFiles(): List<LanFileEntry>

    /** An id from the index, rebuilt if missing. Never a name or a path from the request. */
    fun fileOf(id: String): Pair<LanFileEntry, File>?

    /** Called under [source]'s lock: the streams arrive in the order they change. */
    fun onStreamsChanged(source: AmuleLanServer, streams: List<LanStreamFact>)

    /** False for a client whose playback the phone stopped: its content requests get `playback_stopped`. */
    fun contentAllowed(clientId: String): Boolean

    /** The client asked for the list: its block goes away (see [lanBlockedAfter]). */
    fun onFilesListed(clientId: String)
}

internal sealed interface ClaimReply {
    data class Fail(val code: String) : ClaimReply

    data class Issued(val token: String, val clientId: String) : ClaimReply
}

/**
 * The connection's output, which knows whether the current response has begun: once a byte of
 * it is out (or buffered), a `500` after it would be read as part of that response. The server
 * clears [started] before each request.
 */
internal class LanResponseOutput(out: OutputStream) : FilterOutputStream(out) {
    @Volatile
    var started = false

    override fun write(b: Int) {
        started = true
        out.write(b)
    }

    override fun write(b: ByteArray, off: Int, len: Int) {
        started = true
        out.write(b, off, len)
    }
}

/**
 * The HTTPS server on the Wi-Fi: TLS 1.3, bound to the Wi-Fi address and never to every
 * interface, HTTP/1.1 written by hand (§2, §8-§10). The only place where the plugin opens a
 * port outside the loopback. The decisions live in AmuleLanProtocol and AmuleLanDecisions.
 */
internal class AmuleLanServer private constructor(
    private val serverSocket: SSLServerSocket,
    private val backend: LanBackend,
    private val debuggable: Boolean,
) {
    private val lock = Any()
    private val connections = ArrayList<Connection>()
    private val streams = ArrayList<Stream>()
    private val watchdog: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { runnable ->
        Thread(runnable, "amule-lan-watchdog").apply { isDaemon = true }
    }

    @Volatile
    private var closed = false

    private class Connection(val socket: SSLSocket, val address: String) {
        @Volatile
        var clientId: String? = null
    }

    private class Stream(val connection: Connection, val clientId: String, val fileId: String) {
        @Volatile
        var writingSinceMs: Long? = null
    }

    /** After whoever opened it knows it as the current server: see [LanBackend.onStreamsChanged]. */
    fun start() {
        watchdog.scheduleWithFixedDelay(::closeStalledStreams, 5, 5, TimeUnit.SECONDS)
        Thread(::acceptLoop, "amule-lan-accept").apply {
            isDaemon = true
            start()
        }
    }

    fun close() {
        closed = true
        closeQuietly(serverSocket)
        val open = synchronized(lock) { connections.toList() }
        for (connection in open) closeAside(connection.socket)
        watchdog.shutdownNow()
    }

    /** A revoked client: its connections and streams close at once. */
    fun closeClient(clientId: String) {
        val open = synchronized(lock) { connections.filter { it.clientId == clientId } }
        for (connection in open) closeAside(connection.socket)
    }

    /**
     * On a throwaway thread: `close()` of a Conscrypt SSLSocket can hang on the close_notify
     * while another thread writes, and whoever closes (the watchdog, the sharing executor)
     * would hold up every other deadline with it.
     */
    private fun closeAside(socket: SSLSocket) {
        Thread({ closeQuietly(socket) }, "amule-lan-close").apply {
            isDaemon = true
            start()
        }
    }

    private fun acceptLoop() {
        while (!closed) {
            val socket = try {
                serverSocket.accept() as SSLSocket
            } catch (e: IOException) {
                if (!closed) Log.w(TAG, "accept failed: ${describeErrorForLog(e, debuggable)}")
                return
            }
            val connection = Connection(socket, socket.inetAddress?.hostAddress.orEmpty())
            val admitted = synchronized(lock) {
                val unauthenticated = connections.filter { it.clientId == null }
                admitUnauthenticated(unauthenticated.size, unauthenticated.count { it.address == connection.address })
                    .also { if (it) connections += connection }
            }
            if (!admitted) {
                closeQuietly(socket)
                continue
            }
            Thread({ serve(connection) }, "amule-lan-connection").apply {
                isDaemon = true
                start()
            }
        }
    }

    private fun serve(connection: Connection) {
        val socket = connection.socket
        // The request being answered, for the `500` a RuntimeException still owes it.
        var pending: LanRequestHead? = null
        var output: LanResponseOutput? = null
        try {
            socket.keepAlive = true
            socket.tcpNoDelay = true
            socket.soTimeout = LAN_HANDSHAKE_AND_HEAD_MS.toInt()
            // The handshake and the headers have a total cap: soTimeout applies to a single
            // read, and whoever sends a byte every 9 s would hold the slot forever.
            var deadline = watchdog.schedule({ closeAside(socket) }, LAN_HANDSHAKE_AND_HEAD_MS, TimeUnit.MILLISECONDS)
            socket.startHandshake()
            val input = BufferedInputStream(socket.inputStream)
            val response = LanResponseOutput(BufferedOutputStream(socket.outputStream))
            output = response
            var first = true
            while (!closed) {
                if (!first) {
                    socket.soTimeout = LAN_IDLE_KEEP_ALIVE_MS
                    input.mark(1)
                    if (input.read() < 0) return
                    input.reset()
                    socket.soTimeout = LAN_HANDSHAKE_AND_HEAD_MS.toInt()
                    deadline = watchdog.schedule({ closeAside(socket) }, LAN_HANDSHAKE_AND_HEAD_MS, TimeUnit.MILLISECONDS)
                }
                first = false
                pending = null
                response.started = false
                val head = when (val read = readLanRequestHead(input)) {
                    LanHeadRead.Closed -> return
                    LanHeadRead.Malformed -> {
                        sendError(response, "bad_request", headOnly = false, close = true)
                        return
                    }
                    is LanHeadRead.Ok -> read.head
                }
                pending = head
                // The 10 s cap covers the body too: whoever sends it one byte at a time must not
                // hold the slot any longer.
                val body = when (val length = lanBodyLengthOf(head)) {
                    LanBodyLength.Invalid -> {
                        sendError(response, "bad_request", head.method == "HEAD", close = true)
                        return
                    }
                    LanBodyLength.None -> null
                    is LanBodyLength.Exactly -> readBody(input, length.bytes) ?: return
                }
                deadline.cancel(false)
                if (!handle(connection, head, body, response)) return
            }
        } catch (_: IOException) {
            // A client gone, a failed handshake, a timeout: nothing to say.
        } catch (e: RuntimeException) {
            // On a thread of ours an uncaught exception kills the whole app, engine included.
            Log.w(TAG, "Request not served: ${e.javaClass.simpleName}")
            val request = pending
            if (output != null && lanInternalErrorWanted(requestRead = request != null, responseStarted = output.started)) {
                try {
                    sendError(output, "internal_error", request?.method == "HEAD", close = true)
                } catch (_: IOException) {
                    // The client is gone as well: the close below is all that is left.
                } catch (_: RuntimeException) {
                    // Same: the error is already logged, and the thread must not die.
                }
            }
        } finally {
            synchronized(lock) { connections.remove(connection) }
            closeQuietly(socket)
        }
    }

    /**
     * @return false if the connection must close after this response. A connection that cannot
     *   authenticate (the authenticated budget full, or another client's token) closes without
     *   one: §10 of the protocol.
     */
    private fun handle(connection: Connection, head: LanRequestHead, body: String?, output: OutputStream): Boolean {
        val headOnly = head.method == "HEAD"
        val route = routeLanRequest(head.method, head.target, head.values("Authorization"), backend.clients())
        val client = when (route) {
            is LanRoute.Info -> route.client
            is LanRoute.DeleteSelf -> route.client
            is LanRoute.ListFiles -> route.client
            is LanRoute.Content -> route.client
            else -> null
        }
        if (client != null && !authenticate(connection, client.id)) return false
        // After authentication: a connection that has not authenticated closes after every response.
        val keepAlive = lanKeepsConnection(lanRequestWantsClose(head), authenticated = connection.clientId != null)
        when (route) {
            is LanRoute.Fail -> sendError(output, route.code, headOnly, close = !keepAlive, allow = route.allow)
            LanRoute.Claim -> when (val reply = backend.claim(body)) {
                is ClaimReply.Fail -> sendError(output, reply.code, headOnly, close = !keepAlive)
                is ClaimReply.Issued ->
                    sendJson(output, 200, lanClaimResponseJson(reply.token, reply.clientId), headOnly, close = !keepAlive)
            }
            is LanRoute.Info -> sendJson(output, 200, lanInfoJson(route.client), headOnly, close = !keepAlive)
            is LanRoute.DeleteSelf -> {
                // The response first: the revocation closes the client's connections, this one included.
                writeHead(output, 204, listOf("Content-Length" to "0", "Connection" to "close"))
                output.flush()
                backend.revoke(route.client.id)
                return false
            }
            is LanRoute.ListFiles -> {
                // Before the response: whoever reopens asks for the content at once, and must find it unblocked.
                backend.onFilesListed(route.client.id)
                sendJson(output, 200, lanFilesJson(backend.listFiles()), headOnly, close = !keepAlive)
            }
            is LanRoute.Content -> return serveContent(connection, route, head, output, keepAlive)
        }
        return keepAlive
    }

    /** The first authenticated request moves the connection from the small budget to the clients' one. */
    private fun authenticate(connection: Connection, clientId: String): Boolean = synchronized(lock) {
        if (connection.clientId == clientId) return@synchronized true
        if (connection.clientId != null) return@synchronized false
        val authenticated = connections.count { it.clientId != null }
        admitAuthenticated(authenticated).also { if (it) connection.clientId = clientId }
    }

    private fun serveContent(
        connection: Connection,
        route: LanRoute.Content,
        head: LanRequestHead,
        output: OutputStream,
        keepAlive: Boolean,
    ): Boolean {
        // GET and HEAD: the client's probe after a truncated stream must also learn why.
        if (!backend.contentAllowed(route.client.id)) {
            sendError(output, "playback_stopped", route.head, close = !keepAlive)
            return keepAlive
        }
        val found = backend.fileOf(route.fileId)
        if (found == null) {
            sendError(output, "file_not_found", route.head, close = !keepAlive)
            return keepAlive
        }
        val (entry, file) = found
        val size = entry.source.sizeBytes
        val range = when (val decision = decideLanRange(head.values("Range"), size)) {
            LanRangeDecision.Reject -> {
                sendError(output, "range_not_satisfiable", route.head, close = !keepAlive, extra = listOf("Content-Range" to "bytes */$size"))
                return keepAlive
            }
            is LanRangeDecision.Serve -> decision
        }
        val source = try {
            RandomAccessFile(file, "r")
        } catch (_: IOException) {
            sendError(output, "file_unavailable", route.head, close = !keepAlive)
            return keepAlive
        }
        source.use {
            val stream = if (route.head) null else admit(connection, route.client.id, route.fileId)
            if (!route.head && stream == null) {
                sendError(output, "too_many_streams", headOnly = false, close = !keepAlive, extra = listOf("Retry-After" to "1"))
                return keepAlive
            }
            try {
                val headers = buildList {
                    add("Content-Type" to entry.media.mimeType)
                    add("Content-Length" to (range.end - range.start + 1).toString())
                    add("Accept-Ranges" to "bytes")
                    add("Cache-Control" to "no-store")
                    add("Connection" to "close")
                    if (range.partial) add("Content-Range" to "bytes ${range.start}-${range.end}/$size")
                }
                writeHead(output, if (range.partial) 206 else 200, headers)
                output.flush()
                if (stream != null) copyRange(source, range.start, range.end, output, stream)
            } finally {
                if (stream != null) release(stream)
            }
        }
        return false
    }

    /** null if there are already four streams; a third from the same client closes its oldest. */
    private fun admit(connection: Connection, clientId: String, fileId: String): Stream? {
        val (stream, oldest) = synchronized(lock) {
            val ofClient = streams.filter { it.clientId == clientId }
            val oldest = when (admitStream(ofClient.size, streams.size)) {
                StreamAdmission.TOO_MANY -> return null
                StreamAdmission.ADMIT -> null
                StreamAdmission.ADMIT_CLOSING_OLDEST -> ofClient.first().also { streams.remove(it) }
            }
            val stream = Stream(connection, clientId, fileId).also { streams += it }
            // Under the lock: outside it, two changes could arrive in reverse order.
            backend.onStreamsChanged(this, streamFacts())
            stream to oldest
        }
        oldest?.let { closeAside(it.connection.socket) }
        return stream
    }

    private fun release(stream: Stream) {
        synchronized(lock) {
            if (!streams.remove(stream)) return
            backend.onStreamsChanged(this, streamFacts())
        }
    }

    // Under [lock].
    private fun streamFacts(): List<LanStreamFact> = streams.map { LanStreamFact(it.clientId, it.fileId) }

    private fun copyRange(source: RandomAccessFile, start: Long, end: Long, output: OutputStream, stream: Stream) {
        val buffer = ByteArray(COPY_CHUNK_BYTES)
        source.seek(start)
        var remaining = end - start + 1
        while (remaining > 0 && !closed) {
            val read = source.read(buffer, 0, minOf(buffer.size.toLong(), remaining).toInt())
            // The file was truncated underneath: the headers are already sent, so close.
            if (read < 0) return
            // In small slices: a stalled write is «no byte accepted for 60 s», and a 64 KiB
            // slice to a slow but live client would look stalled.
            var offset = 0
            while (offset < read) {
                val slice = minOf(WRITE_SLICE_BYTES, read - offset)
                stream.writingSinceMs = System.nanoTime() / 1_000_000L
                output.write(buffer, offset, slice)
                stream.writingSinceMs = null
                offset += slice
            }
            remaining -= read
        }
        output.flush()
    }

    // A cap on a stalled write, not on the total time: phase 2 holds reads open.
    private fun closeStalledStreams() {
        val now = System.nanoTime() / 1_000_000L
        val stalled = synchronized(lock) { streams.filter { writeStalled(it.writingSinceMs, now) } }
        for (stream in stalled) closeAside(stream.connection.socket)
    }

    private fun readBody(input: InputStream, length: Int): String? {
        val bytes = ByteArray(length)
        var offset = 0
        while (offset < length) {
            val read = input.read(bytes, offset, length - offset)
            if (read < 0) return null
            offset += read
        }
        return String(bytes, Charsets.UTF_8)
    }

    private fun sendError(
        output: OutputStream,
        code: String,
        headOnly: Boolean,
        close: Boolean,
        allow: String? = null,
        extra: List<Pair<String, String>> = emptyList(),
    ) {
        val headers = buildList {
            if (code == "unauthorized") add("WWW-Authenticate" to "Bearer")
            if (allow != null) add("Allow" to allow)
            addAll(extra)
        }
        sendJson(output, lanErrorStatus(code), lanErrorJson(code), headOnly, close, headers)
    }

    private fun sendJson(
        output: OutputStream,
        status: Int,
        json: String,
        headOnly: Boolean,
        close: Boolean,
        extra: List<Pair<String, String>> = emptyList(),
    ) {
        val body = json.toByteArray(Charsets.UTF_8)
        writeHead(
            output,
            status,
            extra + listOf(
                "Content-Type" to "application/json; charset=utf-8",
                "Content-Length" to body.size.toString(),
                "Connection" to if (close) "close" else "keep-alive",
            ),
        )
        if (!headOnly) output.write(body)
        output.flush()
    }

    private fun writeHead(output: OutputStream, status: Int, headers: List<Pair<String, String>>) {
        val head = buildString {
            append("HTTP/1.1 $status ${REASONS[status] ?: "Status"}\r\n")
            for ((name, value) in headers) append("$name: $value\r\n")
            append("\r\n")
        }
        output.write(head.toByteArray(Charsets.ISO_8859_1))
    }

    companion object {
        private const val TAG = "AmuleLanServer"
        private const val COPY_CHUNK_BYTES = 64 * 1024
        private const val WRITE_SLICE_BYTES = 4 * 1024
        private const val BACKLOG = 16

        private val REASONS = mapOf(
            200 to "OK", 204 to "No Content", 206 to "Partial Content", 400 to "Bad Request",
            401 to "Unauthorized", 403 to "Forbidden", 404 to "Not Found", 405 to "Method Not Allowed",
            409 to "Conflict", 416 to "Range Not Satisfiable", 500 to "Internal Server Error", 503 to "Service Unavailable",
        )

        /**
         * Binds [address], the Wi-Fi IPv4, on the app's fixed port: no fallback to another
         * port, and never the wildcard. TLS 1.3 only: Conscrypt with
         * `SSLContext.getInstance("TLSv1.3")` enables 1.2 too, so it is set here.
         *
         * @throws IOException if the port does not open (`bindFailed`)
         */
        fun open(identity: LanIdentity, address: String, port: Int, backend: LanBackend, debuggable: Boolean): AmuleLanServer {
            val socket = identity.sslContext.serverSocketFactory.createServerSocket() as SSLServerSocket
            try {
                socket.enabledProtocols = arrayOf("TLSv1.3")
                socket.reuseAddress = true
                socket.bind(InetSocketAddress(InetAddress.getByName(address), port), BACKLOG)
            } catch (e: IOException) {
                closeQuietly(socket)
                throw e
            } catch (e: IllegalArgumentException) {
                closeQuietly(socket)
                throw IOException("TLS 1.3 not available", e)
            }
            return AmuleLanServer(socket, backend, debuggable)
        }

        private fun closeQuietly(socket: java.io.Closeable) {
            try {
                socket.close()
            } catch (_: IOException) {
            } catch (_: SocketException) {
            }
        }
    }
}
