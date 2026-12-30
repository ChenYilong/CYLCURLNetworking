package com.chenyilong.cyllocalproxy

import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadFactory
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicInteger
import java.util.logging.Level
import java.util.logging.Logger

/**
 * A local HTTP proxy for WebView traffic with IP direct connection (HTTPDNS).
 *
 * The WebView is pointed at `127.0.0.1:<port>` (see [CYLLocalProxyWebView]). For `https://` and `wss://` it sends
 * `CONNECT host:443`; the proxy connects to the IP that [setHostMappings] or [resolver] gives for the host and then only
 * relays bytes. TLS stays between the WebView and the server, so SNI and the certificate check use the real host name,
 * and no certificate is installed. For `http://` the WebView sends the request in absolute form; the proxy forwards it
 * in origin form with `Connection: close`, so each proxied plain-HTTP connection carries one request.
 *
 * The proxy listens on the loopback address only. Other apps on the same device can still reach a loopback port, as
 * with any local server; the proxy only makes connections those apps could make themselves.
 */
class CYLLocalProxy {
    /**
     * Called for each tunnel or request, for logging. `address` is null when every address failed. An [Exception] thrown
     * here is written to the log and the connection goes on; an [Error] closes the connection.
     */
    fun interface Listener {
        fun onConnection(host: String, port: Int, address: InetAddress?, error: Throwable?)
    }

    /** Host name (lower case) to IP addresses. Looked up before [resolver] and the system DNS. */
    @Volatile
    private var hostMappings: Map<String, List<String>> = emptyMap()

    /**
     * Called when [setHostMappings] has no entry for a host, for example to read an HTTPDNS SDK's cache. Runs on a
     * proxy thread and may block. Return null or an empty list to use the system DNS. If it throws an [Exception], the
     * lookup counts as failed: the system DNS is used only when [fallbackToSystemDns] is true, otherwise the client gets
     * a 502. An [Error] closes the connection, with no 502 and no call of [listener].
     */
    @Volatile
    var resolver: ((host: String) -> List<String>?)? = null

    @Volatile
    var listener: Listener? = null

    /** When the mapped addresses all fail, also try the system DNS. Default true. */
    @Volatile
    var fallbackToSystemDns: Boolean = true

    @Volatile
    var connectTimeoutMillis: Int = 10_000

    /** How long a client may take to send the request head. */
    @Volatile
    var headTimeoutMillis: Int = 30_000

    /** After one direction of a tunnel ends, how long the other may stay silent before both sockets are closed. */
    @Volatile
    internal var halfClosedTimeoutMillis: Int = 60_000

    internal var serverSocket: ServerSocket? = null
        private set
    private var executor: ExecutorService? = null

    /** Counted down when the accept thread of the running proxy has left [acceptLoop]. */
    private var acceptEnded: CountDownLatch? = null
    private val threadCount = AtomicInteger()

    /** Makes the pool of the accept loop and the connections; a test puts one here that cannot start threads. */
    internal var newThreadPool: (ThreadFactory) -> ExecutorService = { Executors.newCachedThreadPool(it) }

    /** The port the proxy listens on, or 0 when stopped. */
    val port: Int
        get() = serverSocket?.takeIf { !it.isClosed }?.localPort ?: 0

    val isRunning: Boolean
        get() = serverSocket?.isClosed == false

    /**
     * Starts listening on 127.0.0.1. `preferredPort` 0 lets the system choose. If the preferred port is taken, a free
     * port is used instead. Returns the port. Calling it while running returns the current port. If the thread that
     * accepts cannot be created, the socket is closed and that error is thrown.
     */
    @Synchronized
    fun start(preferredPort: Int = 0): Int {
        serverSocket?.takeIf { !it.isClosed }?.let { return it.localPort }
        val loopback = InetAddress.getByName("127.0.0.1")
        val socket = try {
            ServerSocket(preferredPort, ACCEPT_BACKLOG, loopback)
        } catch (e: IOException) {
            if (preferredPort == 0) throw e
            ServerSocket(0, ACCEPT_BACKLOG, loopback)
        }
        val pool = newThreadPool { r ->
            Thread(r, "CYLLocalProxy-${threadCount.incrementAndGet()}").apply { isDaemon = true }
        }
        val ended = CountDownLatch(1)
        try {
            pool.execute {
                try {
                    acceptLoop(socket, pool)
                } finally {
                    ended.countDown()
                }
            }
        } catch (e: Throwable) {
            socket.closeQuietly()
            pool.shutdown()
            throw e
        }
        serverSocket = socket
        executor = pool
        acceptEnded = ended
        return socket.localPort
    }

    /**
     * Stops listening. Waits up to one second for the accept thread to release the port, so this call, also from the
     * main thread, can block that long; after that a warning is logged and the port may still be taken. Tunnels already
     * open keep running until either side closes.
     */
    @Synchronized
    fun stop() {
        serverSocket?.close()
        serverSocket = null
        executor?.shutdown()
        executor = null
        awaitAcceptEnd()
    }

    /**
     * On Linux and Android, closing a socket while a thread is in accept() only wakes that thread: the port stays taken
     * until it has left the call, and a start() right after stop() would move to another port.
     */
    private fun awaitAcceptEnd() {
        try {
            if (acceptEnded?.await(ACCEPT_END_MILLIS, TimeUnit.MILLISECONDS) == false) {
                logWarning("the port may still be taken", TimeoutException("accept thread still running"))
            }
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        acceptEnded = null
    }

    /** Replaces the host-to-IP mapping. Takes effect for new connections; open tunnels are not touched. */
    fun setHostMappings(hostMappings: Map<String, String>) {
        setHostAddresses(hostMappings.mapValues { listOf(it.value) })
    }

    /** Like [setHostMappings], with several addresses per host, tried in order. */
    fun setHostAddresses(hostAddresses: Map<String, List<String>>) {
        this.hostMappings = hostAddresses.entries.associate { (host, ips) -> host.lowercase() to ips.toList() }
    }

    /** Accepts until the listening socket is closed, and leaves it closed, so that [isRunning] is then false. */
    internal fun acceptLoop(server: ServerSocket, pool: ExecutorService) {
        var failing = false
        try {
            while (!server.isClosed) {
                try {
                    val client = server.accept()
                    failing = false
                    serve(client, server, pool)
                } catch (e: IOException) {
                    if (server.isClosed) break
                    // For example out of file descriptors: try again, and log the first failure of a run only.
                    if (!failing) logWarning("accept failed, retrying", e)
                    failing = true
                    Thread.sleep(ACCEPT_RETRY_MILLIS)
                }
            }
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
        } catch (e: Throwable) {
            logWarning("the proxy stopped accepting", e)
        } finally {
            server.closeQuietly()
        }
    }

    /** Hands an accepted connection to the pool; closes it when that fails, also with an Error. */
    private fun serve(client: Socket, server: ServerSocket, pool: ExecutorService) {
        try {
            pool.execute { handle(client, pool) }
        } catch (e: Throwable) {
            client.closeQuietly()
            if (!server.isClosed) logWarning("could not serve a connection", e)
        }
    }

    /**
     * Serves one client connection. Nothing may be thrown from here or from a task it starts, neither an Exception nor
     * an Error: an uncaught one on a proxy thread ends the whole app.
     */
    internal fun handle(client: Socket, pool: ExecutorService) {
        var upstream: Socket? = null
        try {
            client.tcpNoDelay = true
            client.soTimeout = headTimeoutMillis
            val input = client.getInputStream()
            val (headBytes, extra) = readHead(input) ?: return client.closeQuietly()
            val request = parseHead(headBytes)
            if (request == null) {
                respond(client, 400, "Bad Request")
                return
            }
            val server = connect(request.host, request.port)
            upstream = server
            if (server == null) {
                respond(client, 502, "Bad Gateway")
                return
            }
            // Set before the first read of either direction: a read that is already blocked keeps its old timeout.
            val idleTimeout = halfClosedTimeoutMillis
            client.soTimeout = idleTimeout
            server.soTimeout = idleTimeout
            val clientOut = client.getOutputStream()
            val upstreamIn = server.getInputStream()
            val upstreamOut = server.getOutputStream()
            val relay = Relay(idleTimeout)
            // The second direction is handed over before anything is sent: a proxy stopped while this request was
            // connecting rejects it, and then the origin gets nothing and the client no 200.
            val headSent = CountDownLatch(1)
            pool.execute { pumpAfter(headSent, upstreamIn, clientOut, client, server, relay) }
            try {
                if (request.isConnect) {
                    clientOut.write("HTTP/1.1 200 Connection Established\r\n\r\n".toByteArray(Charsets.ISO_8859_1))
                    clientOut.flush()
                } else {
                    upstreamOut.write(rewriteForOrigin(headBytes, request))
                }
                if (extra.isNotEmpty()) upstreamOut.write(extra)
                upstreamOut.flush()
            } finally {
                headSent.countDown()
            }
            pump(input, upstreamOut, server, client, relay)
        } catch (e: Throwable) {
            client.closeQuietly()
            upstream?.closeQuietly()
            // Rejected: the proxy was stopped, which is no fault of the connection.
            if (e !is IOException && e !is RejectedExecutionException) logWarning("connection closed", e)
        }
    }

    /** [pump], once the other direction has sent the head. */
    private fun pumpAfter(
        headSent: CountDownLatch,
        from: InputStream,
        to: OutputStream,
        toSocket: Socket,
        fromSocket: Socket,
        relay: Relay,
    ) {
        try {
            headSent.await()
        } catch (e: InterruptedException) {
            toSocket.closeQuietly()
            fromSocket.closeQuietly()
            Thread.currentThread().interrupt()
            return
        }
        pump(from, to, toSocket, fromSocket, relay)
    }

    /** What the two directions of one tunnel share. */
    internal class Relay(private val idleTimeoutMillis: Int) {
        val done = AtomicInteger()

        /** `System.nanoTime()` when the first direction ended, or null while both run. */
        @Volatile
        var halfClosedAt: Long? = null

        /** Whether a silent direction should give up: the other one ended at least the idle timeout ago. */
        fun expired(): Boolean {
            val since = halfClosedAt ?: return false
            return System.nanoTime() - since >= idleTimeoutMillis * NANOS_PER_MILLI
        }
    }

    /**
     * Copies until EOF and half-closes the destination. The second direction to finish closes both sockets. A read
     * timeout is ignored while both directions run; after one ended, it ends the other once [Relay.expired].
     */
    internal fun pump(from: InputStream, to: OutputStream, toSocket: Socket, fromSocket: Socket, relay: Relay) {
        try {
            val buffer = ByteArray(RELAY_BUFFER_BYTES)
            while (true) {
                val n = try {
                    from.read(buffer)
                } catch (e: SocketTimeoutException) {
                    if (relay.expired()) throw e
                    continue
                }
                if (n < 0) break
                to.write(buffer, 0, n)
                to.flush()
            }
            relay.halfClosedAt = System.nanoTime()
            try { toSocket.shutdownOutput() } catch (_: IOException) { /* the peer already closed */ }
            if (relay.done.incrementAndGet() == 2) {
                toSocket.closeQuietly()
                fromSocket.closeQuietly()
            }
        } catch (e: Throwable) {
            toSocket.closeQuietly()
            fromSocket.closeQuietly()
            if (e !is IOException) logWarning("tunnel closed", e)
        }
    }

    private fun connect(host: String, port: Int): Socket? {
        var lastError: Throwable? = null
        for (address in candidates(host) { lastError = it }) {
            val socket = Socket()
            var connected = false
            try {
                socket.tcpNoDelay = true
                socket.connect(InetSocketAddress(address, port), connectTimeoutMillis)
                report(host, port, address, null)
                connected = true
                return socket
            } catch (e: Exception) {
                lastError = e
            } finally {
                if (!connected) socket.closeQuietly()
            }
        }
        report(host, port, null, lastError ?: IOException("no address for $host"))
        return null
    }

    /** Calls [listener]. It only reports, so its exception does not end the connection. */
    private fun report(host: String, port: Int, address: InetAddress?, error: Throwable?) {
        try {
            listener?.onConnection(host, port, address, error)
        } catch (e: Exception) {
            logWarning("the listener threw", e)
        }
    }

    /** Mapped addresses first, then [resolver], then (if allowed or nothing was mapped) the system DNS. */
    internal fun candidates(host: String, onResolverError: (Exception) -> Unit = {}): Sequence<InetAddress> = sequence {
        val key = host.lowercase()
        var resolverFailed = false
        val mapped = hostMappings[key].orEmpty().ifEmpty {
            try {
                resolver?.invoke(key).orEmpty()
            } catch (e: Exception) {
                resolverFailed = true
                logWarning("the resolver threw", e)
                onResolverError(e)
                emptyList()
            }
        }
        for (ip in mapped) {
            parseIpLiteral(ip)?.let { yield(it) }
        }
        if (fallbackToSystemDns || (mapped.isEmpty() && !resolverFailed)) {
            val system = try {
                InetAddress.getAllByName(host).toList()
            } catch (e: IOException) {
                emptyList()
            }
            yieldAll(system)
        }
    }

    private fun respond(client: Socket, status: Int, reason: String) {
        try {
            val body = "$status $reason\n"
            client.getOutputStream().write(
                ("HTTP/1.1 $status $reason\r\nContent-Type: text/plain\r\nContent-Length: ${body.length}\r\n" +
                    "Connection: close\r\n\r\n$body").toByteArray(Charsets.ISO_8859_1),
            )
            client.getOutputStream().flush()
        } catch (_: IOException) {
            // The client went away before the error response was written.
        } finally {
            client.closeQuietly()
        }
    }

    /** A parsed request head: a CONNECT, or a plain-HTTP request in absolute form. */
    internal data class Request(
        val isConnect: Boolean,
        val method: String,
        val host: String,
        val port: Int,
        /** Origin-form target (`/path?query`) for plain HTTP; empty for CONNECT. */
        val path: String,
        val version: String,
    )

    internal companion object {
        private const val MAX_HEAD = 64 * 1024
        private const val HEAD_READ_BYTES = 4 * 1024
        private const val RELAY_BUFFER_BYTES = 16 * 1024
        private const val ACCEPT_BACKLOG = 128
        private const val MAX_PORT = 65_535
        private const val NANOS_PER_MILLI = 1_000_000L
        private const val HTTP_PREFIX = "http://"
        private const val ACCEPT_RETRY_MILLIS = 100L
        private const val ACCEPT_END_MILLIS = 1_000L
        private val CRLFCRLF = byteArrayOf(13, 10, 13, 10)

        /** Reads up to and including the blank line. Returns the head and any bytes read past it, or null on EOF. */
        fun readHead(input: InputStream): Pair<ByteArray, ByteArray>? {
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(HEAD_READ_BYTES)
            while (out.size() < MAX_HEAD) {
                val n = input.read(buffer)
                if (n < 0) return null
                out.write(buffer, 0, n)
                val all = out.toByteArray()
                val end = indexOf(all, CRLFCRLF)
                if (end >= 0) {
                    val headEnd = end + CRLFCRLF.size
                    return all.copyOfRange(0, headEnd) to all.copyOfRange(headEnd, all.size)
                }
            }
            return null
        }

        fun parseHead(head: ByteArray): Request? {
            val text = String(head, Charsets.ISO_8859_1)
            val requestLine = text.substringBefore("\r\n")
            val parts = requestLine.split(' ')
            if (parts.size != 3 || !parts[2].startsWith("HTTP/1.")) return null
            val (method, target, version) = parts
            if (method.equals("CONNECT", ignoreCase = true)) {
                val (host, port) = splitHostPort(target, defaultPort = -1) ?: return null
                if (port !in 1..MAX_PORT) return null
                return Request(true, "CONNECT", host, port, "", version)
            }
            if (!target.regionMatches(0, HTTP_PREFIX, 0, HTTP_PREFIX.length, ignoreCase = true)) return null
            val rest = target.substring(HTTP_PREFIX.length)
            val slash = rest.indexOfAny(charArrayOf('/', '?')).let { if (it < 0) rest.length else it }
            val authority = rest.substring(0, slash).substringAfterLast('@')
            var path = rest.substring(slash).ifEmpty { "/" }
            if (path.startsWith("?")) path = "/$path"
            val (host, port) = splitHostPort(authority, defaultPort = 80) ?: return null
            if (port !in 1..MAX_PORT) return null
            return Request(false, method, host, port, path, version)
        }

        /** `host:port`, `[v6]:port`, or (with a default port) a bare host. Returns the host without brackets. */
        fun splitHostPort(authority: String, defaultPort: Int): Pair<String, Int>? {
            if (authority.isEmpty()) return null
            if (authority.startsWith("[")) {
                val close = authority.indexOf(']')
                if (close < 0) return null
                val host = authority.substring(1, close)
                val after = authority.substring(close + 1)
                val port = when {
                    after.isEmpty() -> defaultPort
                    after.startsWith(":") -> after.substring(1).toIntOrNull() ?: return null
                    else -> return null
                }
                return if (host.isEmpty() || port < 0) null else host to port
            }
            val colon = authority.lastIndexOf(':')
            if (colon < 0) return if (defaultPort < 0) null else authority to defaultPort
            val host = authority.substring(0, colon)
            if (host.isEmpty() || host.contains(':')) return null
            val port = authority.substring(colon + 1).toIntOrNull() ?: return null
            return host to port
        }

        private val HOP_BY_HOP = setOf("proxy-connection", "proxy-authorization", "connection", "keep-alive")

        /** The request line in origin form, hop-by-hop headers removed, `Connection: close` added. */
        fun rewriteForOrigin(head: ByteArray, request: Request): ByteArray {
            val lines = String(head, Charsets.ISO_8859_1).removeSuffix("\r\n\r\n").split("\r\n")
            val out = StringBuilder("${request.method} ${request.path} ${request.version}\r\n")
            for (line in lines.drop(1)) {
                val name = line.substringBefore(':').trim().lowercase()
                if (name in HOP_BY_HOP) continue
                out.append(line).append("\r\n")
            }
            out.append("Connection: close\r\n\r\n")
            return out.toString().toByteArray(Charsets.ISO_8859_1)
        }

        /** An IPv4 or IPv6 literal, without DNS. Null for anything else. */
        fun parseIpLiteral(ip: String): InetAddress? {
            val s = ip.trim().removePrefix("[").removeSuffix("]")
            val isV4 = Regex("""\d{1,3}(\.\d{1,3}){3}""").matches(s) && s.split('.').all { it.toInt() <= 255 }
            val isV6 = s.contains(':') && Regex("""[0-9A-Fa-f:.]+(%[A-Za-z0-9]+)?""").matches(s)
            if (!isV4 && !isV6) return null
            return try {
                InetAddress.getByName(s) // a literal: no lookup
            } catch (e: IOException) {
                null
            }
        }

        private fun indexOf(haystack: ByteArray, needle: ByteArray): Int {
            outer@ for (i in 0..haystack.size - needle.size) {
                for (j in needle.indices) if (haystack[i + j] != needle[j]) continue@outer
                return i
            }
            return -1
        }
    }
}

/** java.util.logging reaches logcat on Android and, unlike android.util.Log, also works in JVM unit tests. */
private val logger = Logger.getLogger("CYLLocalProxy")

private fun logWarning(message: String, error: Throwable) {
    try {
        logger.log(Level.WARNING, message, error)
    } catch (_: Throwable) {
        // Logging must not end a proxy thread either, for example when memory has run out.
    }
}

private fun Closeable.closeQuietly() {
    try { close() } catch (_: IOException) { /* nothing to do when closing fails */ }
}
