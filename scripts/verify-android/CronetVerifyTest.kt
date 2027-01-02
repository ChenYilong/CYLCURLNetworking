package com.chenyilong.cylcronet

import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private const val TEST_HOST = "api.cyl.test"
private const val REQUEST_TIMEOUT_SECONDS = 30L

/** Run only through run.sh: the host runs the server on port 18443; the emulator reaches it at 10.0.2.2. */
class CronetVerifyTest {
    private val base = "https://$TEST_HOST:18443"
    // The host machine as the emulator sees it; run.sh passes it.
    private val host = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))

    private fun text(url: String, method: String = "GET", body: ByteArray? = null): String {
        val done = CountDownLatch(1)
        var result = "no callback"
        CYLCronet.request(url, method, body = body) { response, error ->
            result = response?.let { String(it.body) } ?: "error ${error?.message}"
            done.countDown()
        }
        assertTrue("no callback for $url", done.await(REQUEST_TIMEOUT_SECONDS, TimeUnit.SECONDS))
        return result
    }

    @Test
    fun ipDirect() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        CYLCronet.start(context, CYLCronetOptions(hostMappings =
            mapOf(TEST_HOST to host, "wrong.cyl.test" to host)))

        assertEquals("mapping at start", "A:0", text("$base/close"))
        assertEquals("POST body", "A:2", text("$base/close", "POST", "hi".toByteArray()))
        assertEquals("redirect", "A:0", text("$base/redirect-close"))
        text("https://wrong.cyl.test:18443/close").let { assertTrue(it, "ERR_CERT_COMMON_NAME_INVALID" in it) }
        text("https://nomap.cyl.test:18443/close").let { assertTrue(it, "ERR_NAME_NOT_RESOLVED" in it) }

        // The emulator's own loopback has no server: a refused connection shows that the new mapping is in use.
        CYLCronet.setHostMappings(mapOf(TEST_HOST to "127.0.0.1"))
        text("$base/close").let { assertTrue(it, "ERR_CONNECTION_REFUSED" in it) }
        CYLCronet.setHostMappings(mapOf(TEST_HOST to host))
        assertEquals("mapping back", "A:0", text("$base/close"))
    }
}
