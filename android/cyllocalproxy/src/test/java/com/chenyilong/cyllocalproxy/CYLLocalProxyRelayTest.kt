package com.chenyilong.cyllocalproxy

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.Timeout
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.Socket
import java.net.SocketTimeoutException

/** One relay direction, fed by a scripted stream. */
class CYLLocalProxyRelayTest {
    @get:Rule
    val timeout: Timeout = Timeout.seconds(30)

    private val proxy = CYLLocalProxy()
    private val toSocket = Socket()
    private val fromSocket = Socket()
    private val output = ByteArrayOutputStream()

    /** Each read runs the next step; after the last one the stream is at its end. */
    private fun scripted(vararg steps: () -> Int) = object : InputStream() {
        private var next = 0
        override fun read(): Int = error("not used")
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            val step = steps.getOrNull(next++) ?: return -1
            return step().also { if (it > 0) b.fill('x'.code.toByte(), off, off + it) }
        }
    }

    private fun relayOf(input: InputStream, relay: CYLLocalProxy.Relay = CYLLocalProxy.Relay(60_000)) {
        proxy.pump(input, output, toSocket, fromSocket, relay)
    }

    private fun assertBothClosed() {
        assertTrue(toSocket.isClosed)
        assertTrue(fromSocket.isClosed)
    }

    @Test
    fun aRuntimeExceptionClosesBothSockets() {
        relayOf(scripted({ throw IllegalStateException("boom") }))
        assertBothClosed()
    }

    @Test
    fun anErrorClosesBothSockets() {
        relayOf(scripted({ throw LinkageError("boom") }))
        assertBothClosed()
    }

    @Test
    fun aReadTimeoutIsIgnoredWhileBothDirectionsRun() {
        relayOf(scripted({ throw SocketTimeoutException() }, { 1 }))
        assertEquals("x", output.toString())
        assertFalse(fromSocket.isClosed)
    }

    @Test
    fun aReadTimeoutSoonAfterTheOtherDirectionEndedIsIgnored() {
        val relay = CYLLocalProxy.Relay(60_000).apply { halfClosedAt = System.nanoTime() }
        relayOf(scripted({ throw SocketTimeoutException() }, { 1 }), relay)
        assertEquals("x", output.toString())
    }

    @Test
    fun aReadTimeoutLongAfterTheOtherDirectionEndedClosesBothSockets() {
        val relay = CYLLocalProxy.Relay(60_000).apply { halfClosedAt = System.nanoTime() - 61_000_000_000L }
        relayOf(scripted({ throw SocketTimeoutException() }, { 1 }), relay)
        assertEquals("", output.toString())
        assertBothClosed()
    }
}
