package com.chenyilong.cylnetworking.cronet

import androidx.test.platform.app.InstrumentationRegistry
import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylcronet.CYLCronetOptions
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLRequest
import org.junit.Assert.assertEquals
import org.junit.Test

/** Run only through run.sh. */
class CronetEngineVerifyTest {
    private val host = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))

    @Test
    fun hostMappingApplies() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        CYLCronet.start(context, CYLCronetOptions(hostMappings = mapOf("api.cyl.test" to host)))
        val client = CYLHttpClient.Builder().engine(CYLCronetEngine()).build()
        val response = client.newCall(CYLRequest.Builder().url("https://api.cyl.test:18443/close").build()).execute()
        assertEquals("Cronet", response.engine)
        assertEquals("A:0", response.body.string())
    }
}
