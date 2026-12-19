package com.chenyilong.cylnetworking.cronet

import androidx.test.platform.app.InstrumentationRegistry
import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylcronet.CYLCronetOptions
import com.chenyilong.cylnetworking.EngineVerifyCases
import org.junit.Test

/** Run only through run.sh. */
class CronetEngineVerifyTest {
    private val host = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))

    @Test
    fun engineCasesThroughAHostMapping() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        CYLCronet.start(context, CYLCronetOptions(hostMappings = mapOf("api.cyl.test" to host)))
        EngineVerifyCases.run(CYLCronetEngine(), "https://api.cyl.test:18443")
    }
}
