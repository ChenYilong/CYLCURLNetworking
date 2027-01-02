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
import java.net.Inet4Address
import java.net.InetAddress

private const val MIN_SYSTEM_CA_COUNT = 100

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
        val engine = CYLCurlEngine(testCa(), mapOf(EngineVerifyCases.TEST_HOST to host))
        val response = client(engine).newCall(CYLRequest.Builder().url(
            "https://${EngineVerifyCases.TEST_HOST}:18443/close").build()).execute()
        assertEquals("A:0", response.body.string())
    }

    /** Opt-in (CYL_TEST_LIVE=1): there is no local HTTP/3 server, so this asks a public host that has one. */
    @Test
    fun http3ToAPublicHost() {
        assumeTrue("live hosts only with CYL_TEST_LIVE=1", InstrumentationRegistry.getArguments().getString(
            "live") == "1")
        val request = CYLRequest.Builder().url("https://www.cloudflare.com/cdn-cgi/trace").build()
        // IPv4 only: with an IPv6 address that leads nowhere (the emulator's) libcurl 8.24.0 settles on HTTP/2.
        val host = "www.cloudflare.com"
        val address = requireNotNull(InetAddress.getAllByName(host).first { it is Inet4Address }.hostAddress)
        val client = client(CYLCurlEngine(hostMappings = mapOf(host to address), http3 = true))
        // The second request takes the pooled handle. Both protocols are in the message of a failure.
        val answers = List(2) { client.newCall(request).execute() }
        assertEquals(listOf("h3", "h3"), answers.map { it.protocol })
        answers.forEach { assertTrue(it.body.string().contains("http=http/3")) }
    }

    @Test
    fun systemCasAreRead() {
        val pem = String(CYLCurlEngine.systemCaPem(), Charsets.US_ASCII)
        val count = pem.split("-----BEGIN CERTIFICATE-----").size - 1
        assertTrue("only $count system CAs", count > MIN_SYSTEM_CA_COUNT)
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
