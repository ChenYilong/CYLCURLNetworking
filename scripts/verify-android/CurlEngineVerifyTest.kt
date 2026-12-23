package com.chenyilong.cylnetworking.curl

import androidx.test.platform.app.InstrumentationRegistry
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.EngineVerifyCases
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.IOException

/** Run only through run.sh: the host runs the server on port 18443; the emulator reaches it at 10.0.2.2. */
class CurlEngineVerifyTest {
    private val context = InstrumentationRegistry.getInstrumentation().context
    private val host = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))

    private fun testCa(): ByteArray {
        val id = context.resources.getIdentifier("cylca", "raw", context.packageName)
        return context.resources.openRawResource(id).use { it.readBytes() }
    }

    private fun client(engine: CYLCurlEngine) = CYLHttpClient.Builder().engine(engine).build()

    @Test
    fun engineCases() = EngineVerifyCases.run(CYLCurlEngine(testCa()), "https://$host:18443")

    @Test
    fun hostMappingsReachTheServer() {
        val engine = CYLCurlEngine(testCa(), mapOf("api.cyl.test" to host))
        val response = client(engine).newCall(CYLRequest.Builder().url("https://api.cyl.test:18443/close").build()).execute()
        assertEquals("A:0", response.body.string())
    }

    /** Opt-in (CYL_TEST_LIVE=1): there is no local HTTP/3 server, so this asks a public host that has one. */
    @Test
    fun http3ToAPublicHost() {
        assumeTrue("live hosts only with CYL_TEST_LIVE=1", InstrumentationRegistry.getArguments().getString("live") == "1")
        val request = CYLRequest.Builder().url("https://www.cloudflare.com/cdn-cgi/trace").build()
        val client = client(CYLCurlEngine(http3 = true))
        repeat(2) { // the second one takes the pooled handle
            val response = client.newCall(request).execute()
            assertEquals("h3", response.protocol)
            assertTrue(response.body.string().contains("http=http/3"))
        }
    }

    @Test
    fun systemCasAreRead() {
        val pem = String(CYLCurlEngine.systemCaPem(), Charsets.US_ASCII)
        val count = pem.split("-----BEGIN CERTIFICATE-----").size - 1
        assertTrue("only $count system CAs", count > 100)
    }

    @Test
    fun theTestRootIsNotASystemCa() {
        try {
            client(CYLCurlEngine()).newCall(CYLRequest.Builder().url("https://$host:18443/close").build()).execute()
            fail("an untrusted certificate was accepted")
        } catch (e: IOException) {
            assertTrue(e.message, e.message.orEmpty().startsWith("curl error 60"))
        }
    }
}
