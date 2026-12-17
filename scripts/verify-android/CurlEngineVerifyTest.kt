package com.chenyilong.cylnetworking.curl

import androidx.test.platform.app.InstrumentationRegistry
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException

/** Run only through run.sh: the host runs the server on port 18443; the emulator reaches it at 10.0.2.2. */
class CurlEngineVerifyTest {
    private val context = InstrumentationRegistry.getInstrumentation().context
    private val host = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))

    private fun client(engine: CYLCurlEngine) = CYLHttpClient.Builder().engine(engine).build()

    private fun request() = CYLRequest.Builder().url("https://$host:18443/close").build()

    @Test
    fun androidBinary() {
        val id = context.resources.getIdentifier("cylca", "raw", context.packageName)
        val ca = context.resources.openRawResource(id).use { it.readBytes() }
        val response = client(CYLCurlEngine(ca)).newCall(request()).execute()
        assertEquals("libcurl", response.engine)
        assertEquals("A:0", response.body.string())

        // The test root is not a system CA, so the default engine must refuse the server.
        try {
            client(CYLCurlEngine()).newCall(request()).execute()
            fail("an untrusted certificate was accepted")
        } catch (e: IOException) {
            assertTrue(e.message, "certificate" in e.message.orEmpty())
        }
    }
}
