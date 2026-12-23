package com.chenyilong.cyllocalproxy

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.AbstractExecutorService
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** An exception on one connection ends that connection only: on Android an uncaught one ends the whole app. */
class CYLLocalProxyFailureTest {
    private val proxy = CYLLocalProxy().apply { fallbackToSystemDns = false }
    private val closeables = mutableListOf<AutoCloseable>()
    private val loopback = InetAddress.getByName("127.0.0.1")

    @After
    fun tearDown() {
        proxy.stop()
        closeables.forEach { runCatching { it.close() } }
    }

    private fun server() = ServerSocket(0, 50, loopback).also { closeables += it }

    /** Keeps the tasks instead of running them, to choose when the second relay direction starts. */
    private class HeldExecutor : AbstractExecutorService() {
        val tasks = LinkedBlockingQueue<Runnable>()
        override fun execute(command: Runnable) { tasks.add(command) }
        override fun shutdown() = Unit
        override fun shutdownNow(): List<Runnable> = emptyList()
        override fun isShutdown() = false
        override fun isTerminated() = false
        override fun awaitTermination(timeout: Long, unit: TimeUnit) = true
    }

    @Test
    fun clientSocketClosedBeforeTheSecondRelayDirectionStarts() {
        val origin = server()
        val front = server()
        proxy.setHostMappings(mapOf("closed.cyl.invalid" to "127.0.0.1"))
        val held = HeldExecutor()
        val client = Socket(loopback, front.localPort).also { closeables += it }
        client.soTimeout = 5_000
        val accepted = front.accept()
        var failure: Throwable? = null
        val handling = thread {
            try { proxy.handle(accepted, held) } catch (e: Throwable) { failure = e }
        }
        client.getOutputStream().write("CONNECT closed.cyl.invalid:${origin.localPort} HTTP/1.1\r\n\r\n".toByteArray())
        val upstreamPeer = origin.accept().also { closeables += it }
        upstreamPeer.soTimeout = 5_000
        val second = held.tasks.poll(5, TimeUnit.SECONDS)!!

        accepted.close() // the client socket is closed while handle is relaying it
        handling.join(5_000)

        assertEquals(null, failure)
        second.run() // threw "SocketException: Socket is closed" on a proxy thread
        assertEquals(-1, upstreamPeer.getInputStream().read())
    }

    @Test
    fun aResolverThatThrowsEndsOnlyThatConnection() {
        val front = server()
        proxy.resolver = { throw IllegalStateException("resolver failed") }
        val client = Socket(loopback, front.localPort).also { closeables += it }
        client.soTimeout = 5_000
        val accepted = front.accept()
        client.getOutputStream().write("CONNECT boom.cyl.invalid:443 HTTP/1.1\r\n\r\n".toByteArray())

        proxy.handle(accepted, HeldExecutor())

        assertTrue(accepted.isClosed)
        assertEquals(-1, client.getInputStream().read())
    }

    @Test
    fun aListenerThatThrowsAlsoClosesTheUpstreamSocket() {
        val origin = server()
        val front = server()
        proxy.setHostMappings(mapOf("listener.cyl.invalid" to "127.0.0.1"))
        proxy.listener = CYLLocalProxy.Listener { _, _, _, _ -> throw IllegalStateException("listener failed") }
        val client = Socket(loopback, front.localPort).also { closeables += it }
        val accepted = front.accept()
        client.getOutputStream().write("CONNECT listener.cyl.invalid:${origin.localPort} HTTP/1.1\r\n\r\n".toByteArray())

        proxy.handle(accepted, HeldExecutor())

        assertTrue(accepted.isClosed)
        val upstreamPeer = origin.accept().also { closeables += it }
        upstreamPeer.soTimeout = 5_000
        assertEquals(-1, upstreamPeer.getInputStream().read())
    }
}
