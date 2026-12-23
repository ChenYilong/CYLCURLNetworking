package com.chenyilong.cylnetworking.curl

import org.junit.Assert.assertThrows
import org.junit.Test

/** URL and mapping checks that need no native library, so they run wherever the unit tests do. */
class CYLCurlUrlTest {
    /** UTS #46 turns U+FF0F, U+FF20, U+2100 and U+FF1A into `/`, `@`, `a/c` and `:`, which would name another host. */
    @Test
    fun hostsThatMapToUrlDelimitersAreRefused() {
        val urls = listOf(
            "http://attacker.test\uff0f.trusted.test/", "http://trusted.test\uff20attacker.test/", "http://x.test\u2100.trusted.test/",
        )
        for (url in urls) {
            assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.encodeUrl(url) }
        }
        assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.connectToLines(mapOf("x\uff1a80.test" to "203.0.113.7")) }
    }

    @Test
    fun aBackslashInTheAuthorityIsRefused() {
        assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.encodeUrl("http://trusted.test\\@attacker.test/") }
    }
}
