package com.chenyilong.cylnetworking.curl

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

/** URL and mapping checks that need no native library, so they run wherever the unit tests do. */
class CYLCurlUrlTest {
    /** UTS #46 turns U+FF0F, U+FF20, U+2100 and U+FF1A into `/`, `@`, `a/c` and `:`, which would name another host. */
    @Test
    fun hostsThatMapToUrlDelimitersAreRefused() {
        val urls = listOf(
            "http://attacker.test\uff0f.trusted.test/", "http://trusted.test\uff20attacker.test/",
                "http://x.test\u2100.trusted.test/",
        )
        for (url in urls) {
            assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.encodeUrl(url) }
        }
        assertThrows(IllegalArgumentException::class.java) {
            CYLCurlEngine.connectToLines(mapOf("x\uff1a80.test" to "203.0.113.7"))
        }
    }

    @Test
    fun aBackslashInTheAuthorityIsRefused() {
        for (url in listOf(
            "http://trusted.test\\@attacker.test/", "http:///trusted.test\\@attacker.test/",
            "http://127.0.0.1:1\u0000@trusted.test:1/secret", "http://a b@trusted.test/",
        )) {
            assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.encodeUrl(url) }
        }
    }

    @Test
    fun percentEscapesInAHostAreDecodedAndChecked() {
        assertEquals("http://xn--bcher-kva.test:8/", CYLCurlEngine.encodeUrl("http://b%C3%BCcher.test:8/"))
        assertEquals("http://[fe80::1%25eth0]/", CYLCurlEngine.encodeUrl("http://[fe80::1%25eth0]/"))
        for (escape in listOf("%2F", "%40", "%5C", "%3A")) {
            assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.encodeUrl("http://a${escape}b.test/") }
        }
    }
}
