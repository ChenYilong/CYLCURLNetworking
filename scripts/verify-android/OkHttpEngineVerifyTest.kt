package com.chenyilong.cylnetworking

import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Test

/** Run only through run.sh. The network security config of the test APK trusts the test root. */
class OkHttpEngineVerifyTest {
    private val host = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))

    @Test
    fun engineCases() = EngineVerifyCases.run(CYLOkHttpEngine(), "https://$host:18443")
}
