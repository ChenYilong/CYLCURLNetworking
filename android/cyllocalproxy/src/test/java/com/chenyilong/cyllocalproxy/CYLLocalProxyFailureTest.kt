package com.chenyilong.cyllocalproxy

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executors
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.logging.Handler
import java.util.logging.LogRecord
import java.util.logging.Logger
import kotlin.concurrent.thread

/** An exception on one connection ends that connection only: on Android an uncaught one ends the whole app. */
class CYLLocalProxyFailureTest {
    @get:Rule
    val timeout: Timeout = Timeout.seconds(30)

    private val proxy = CYLLocalProxy().apply { fallbackToSystemDns = false }
    private val closeables = mutableListOf<AutoCloseable>()
    private val loopback = InetAddress.getByName("127.0.0.1")

    private val logged = CopyOnWriteArrayList<Throwable>()
    private val logger = Logger.getLogger("CYLLocalProxy")
    private val handler = object : Handler() {
        override fun publish(record: LogRecord) { record.thrown?.let { logged.add(it) } }
        override fun flush() = Unit
        override fun close() = Unit
    }.also { logger.addHandler(it) }

    @After
    fun tearDown() {
        logger.removeHandler(handler)
        proxy.stop()
        closeables.forEach { runCatching { it.close() } }
    }

    private fun server() = ServerSocket(0, 50, loopback).also { closeables += it }

    /** Keeps the tasks instead of running them, to choose when the second relay direction starts. */
    private open class HeldExecutor : AbstractExecutorService() {
        val tasks = LinkedBlockingQueue<Runnable>()
        override fun execute(command: Runnable) { tasks.add(command) }
        override fun shutdown() = Unit
        override fun shutdownNow(): List<Runnable> = emptyList()
        override fun isShutdown() = false
        override fun isTerminated() = false
        override fun awaitTermination(timeout: Long, unit: TimeUnit) = true
    }

    private fun throwingExecutor(error: () -> Throwable) = object : HeldExecutor() {
        override fun execute(command: Runnable) { throw error() }
    }

    /** A client connected to a socket that stands for the one the proxy accepted, with a CONNECT already sent. */
    private fun connectRequest(target: String): Pair<Socket, Socket> {
        val front = server()
        val client = Socket(loopback, front.localPort).also { closeables += it }
        client.soTimeout = 5_000
        val accepted = front.accept().also { closeables += it }
        client.getOutputStream().write("CONNECT $target HTTP/1.1\r\n\r\n".toByteArray())
        return client to accepted
    }

    private fun ServerSocket.acceptPeer(): Socket = accept().also {
        closeables += it
        it.soTimeout = 5_000
    }

    private fun statusAndHeaders(client: Socket): String =
        String(CYLLocalProxy.readHead(client.getInputStream())!!.first, Charsets.ISO_8859_1)

    private fun handleInThread(accepted: Socket, pool: HeldExecutor) = thread { proxy.handle(accepted, pool) }

    @Test
    fun clientSocketClosedBeforeTheSecondRelayDirectionStarts() {
        val origin = server()
        proxy.setHostMappings(mapOf("closed.cyl.invalid" to "127.0.0.1"))
        val held = HeldExecutor()
        val (_, accepted) = connectRequest("closed.cyl.invalid:${origin.localPort}")
        var failure: Throwable? = null
        val handling = thread {
            try { proxy.handle(accepted, held) } catch (e: Throwable) { failure = e }
        }
        val upstreamPeer = origin.acceptPeer()
        val second = held.tasks.poll(5, TimeUnit.SECONDS)!!

        accepted.close() // the client socket is closed while handle is relaying it
        handling.join(5_000)

        assertFalse(handling.isAlive)
        assertEquals(null, failure)
        second.run() // threw "SocketException: Socket is closed" on a proxy thread
        assertEquals(-1, upstreamPeer.getInputStream().read())
    }

    @Test
    fun aRejectedSecondDirectionClosesBothSockets() {
        val origin = server()
        proxy.setHostMappings(mapOf("rejected.cyl.invalid" to "127.0.0.1"))
        val (client, accepted) = connectRequest("rejected.cyl.invalid:${origin.localPort}")

        proxy.handle(accepted, throwingExecutor { RejectedExecutionException("stopped") })

        assertTrue(accepted.isClosed)
        statusAndHeaders(client)
        assertEquals(-1, client.getInputStream().read())
        assertEquals(-1, origin.acceptPeer().getInputStream().read())
    }

    @Test
    fun anErrorFromTheExecutorClosesBothSockets() {
        val origin = server()
        proxy.setHostMappings(mapOf("nothread.cyl.invalid" to "127.0.0.1"))
        val (_, accepted) = connectRequest("nothread.cyl.invalid:${origin.localPort}")

        proxy.handle(accepted, throwingExecutor { OutOfMemoryError("unable to create native thread") })

        assertTrue(accepted.isClosed)
        assertEquals(-1, origin.acceptPeer().getInputStream().read())
        assertTrue(logged.any { it is OutOfMemoryError })
    }

    @Test
    fun anErrorWhenAcceptingClosesThatClientAndTheLoopGoesOn() {
        val listening = server()
        thread(isDaemon = true) {
            proxy.acceptLoop(listening, throwingExecutor { OutOfMemoryError("unable to create native thread") })
        }
        repeat(2) {
            Socket(loopback, listening.localPort).use { client ->
                client.soTimeout = 5_000
                assertEquals(-1, client.getInputStream().read())
            }
        }
        assertFalse(listening.isClosed)
    }

    @Test
    fun aFailedAcceptIsRetried() {
        var failures = 0
        val listening = object : ServerSocket(0, 50, loopback) {
            override fun accept(): Socket {
                if (failures++ == 0) throw java.io.IOException("too many open files")
                return super.accept()
            }
        }.also { closeables += it }
        val held = HeldExecutor()
        thread(isDaemon = true) { proxy.acceptLoop(listening, held) }

        Socket(loopback, listening.localPort).also { closeables += it }

        assertTrue(held.tasks.poll(5, TimeUnit.SECONDS) != null)
    }

    @Test
    fun anAcceptLoopThatEndsClosesTheListeningSocket() {
        val listening = object : ServerSocket(0, 50, loopback) {
            override fun accept(): Socket = throw IllegalStateException("broken")
        }.also { closeables += it }

        val loop = thread { runCatching { proxy.acceptLoop(listening, HeldExecutor()) } }
        loop.join(5_000)

        assertFalse(loop.isAlive)
        assertTrue(listening.isClosed)
    }

    @Test
    fun aResolverThatThrowsGets502AndReportsItsException() {
        val thrown = IllegalStateException("resolver failed")
        var reported: Throwable? = null
        proxy.resolver = { throw thrown }
        proxy.listener = CYLLocalProxy.Listener { _, _, _, error -> reported = error }
        val (client, accepted) = connectRequest("localhost:443")

        proxy.handle(accepted, HeldExecutor())

        assertTrue(statusAndHeaders(client).startsWith("HTTP/1.1 502"))
        assertTrue(reported === thrown)
        assertTrue(logged.any { it === thrown })
    }

    @Test
    fun aResolverThatThrowsFallsBackToTheSystemDnsWhenAllowed() {
        val origin = server()
        proxy.fallbackToSystemDns = true
        proxy.resolver = { throw IllegalStateException("resolver failed") }
        val (client, accepted) = connectRequest("localhost:${origin.localPort}")

        handleInThread(accepted, HeldExecutor())

        assertTrue(statusAndHeaders(client).startsWith("HTTP/1.1 200"))
        assertTrue(logged.any { it.message == "resolver failed" })
    }

    @Test
    fun aResolverThatThrowsAnErrorClosesTheConnection() {
        proxy.resolver = { throw UnsatisfiedLinkError("no HTTPDNS library") }
        val (client, accepted) = connectRequest("linkage.cyl.invalid:443")

        proxy.handle(accepted, HeldExecutor())

        assertTrue(accepted.isClosed)
        assertEquals(-1, client.getInputStream().read())
        assertTrue(logged.any { it is UnsatisfiedLinkError })
    }

    @Test
    fun aFailedConnectionDoesNotStopTheNextOne() {
        val origin = server()
        val uncaught = CopyOnWriteArrayList<Throwable>()
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { _, e -> uncaught.add(e) }
        try {
            proxy.resolver = { host ->
                if (host == "bad.cyl.invalid") throw IllegalStateException("resolver failed") else listOf("127.0.0.1")
            }
            val port = proxy.start()
            fun request(target: String) = Socket(loopback, port).also {
                closeables += it
                it.soTimeout = 5_000
                it.getOutputStream().write("CONNECT $target HTTP/1.1\r\n\r\n".toByteArray())
            }

            assertTrue(statusAndHeaders(request("bad.cyl.invalid:443")).startsWith("HTTP/1.1 502"))
            val second = request("good.cyl.invalid:${origin.localPort}")
            assertTrue(statusAndHeaders(second).startsWith("HTTP/1.1 200"))
            second.getOutputStream().write('x'.code)
            assertEquals('x'.code, origin.acceptPeer().getInputStream().read())
            assertTrue(uncaught.toString(), uncaught.isEmpty())
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(previous)
        }
    }

    @Test
    fun aListenerThatThrowsIsLoggedAndTheTunnelGoesOn() {
        val origin = server()
        proxy.setHostMappings(mapOf("listener.cyl.invalid" to "127.0.0.1"))
        proxy.listener = CYLLocalProxy.Listener { _, _, _, _ -> throw IllegalStateException("listener failed") }
        val (client, accepted) = connectRequest("listener.cyl.invalid:${origin.localPort}")

        handleInThread(accepted, HeldExecutor())

        assertTrue(statusAndHeaders(client).startsWith("HTTP/1.1 200"))
        client.getOutputStream().write('x'.code)
        assertEquals('x'.code, origin.acceptPeer().getInputStream().read())
        assertTrue(logged.any { it.message == "listener failed" })
    }

    @Test
    fun aSilentOriginIsClosedAfterTheClientHalfCloses() {
        val origin = server()
        val pool = Executors.newCachedThreadPool()
        closeables += AutoCloseable { pool.shutdownNow() }
        proxy.halfClosedTimeoutMillis = 300
        proxy.setHostMappings(mapOf("silent.cyl.invalid" to "127.0.0.1"))
        val (client, accepted) = connectRequest("silent.cyl.invalid:${origin.localPort}")
        pool.execute { proxy.handle(accepted, pool) }
        val upstreamPeer = origin.acceptPeer()
        statusAndHeaders(client)
        // The second direction must already be blocked in read(): a timeout set only later would not reach that read.
        upstreamPeer.getOutputStream().write('a'.code)
        assertEquals('a'.code, client.getInputStream().read())
        Thread.sleep(200) // only for that: correct code passes however long it takes

        client.shutdownOutput()

        assertEquals(-1, upstreamPeer.getInputStream().read())
        assertEquals(-1, client.getInputStream().read()) // the origin never answers or closes
        assertTrue(accepted.isClosed)
    }
}
