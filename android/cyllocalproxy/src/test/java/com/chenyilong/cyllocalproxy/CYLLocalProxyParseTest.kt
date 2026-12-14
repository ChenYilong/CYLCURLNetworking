package com.chenyilong.cyllocalproxy

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CYLLocalProxyParseTest {
    private fun parse(head: String) = CYLLocalProxy.parseHead(head.toByteArray(Charsets.ISO_8859_1))

    @Test
    fun connect() {
        val r = parse("CONNECT api.example.com:443 HTTP/1.1\r\nHost: api.example.com:443\r\n\r\n")!!
        assertTrue(r.isConnect)
        assertEquals("api.example.com", r.host)
        assertEquals(443, r.port)
    }

    @Test
    fun connectIpv6() {
        val r = parse("CONNECT [2001:db8::1]:8443 HTTP/1.1\r\n\r\n")!!
        assertEquals("2001:db8::1", r.host)
        assertEquals(8443, r.port)
    }

    @Test
    fun absoluteForm() {
        val r = parse("GET http://Example.com:8080/a/b?c=1 HTTP/1.1\r\nHost: example.com\r\n\r\n")!!
        assertFalse(r.isConnect)
        assertEquals("Example.com", r.host)
        assertEquals(8080, r.port)
        assertEquals("/a/b?c=1", r.path)
        val q = parse("GET http://example.com?x HTTP/1.1\r\n\r\n")!!
        assertEquals(80, q.port)
        assertEquals("/?x", q.path)
    }

    @Test
    fun rejects() {
        assertNull(parse("GET /origin-form HTTP/1.1\r\n\r\n"))
        assertNull(parse("GET https://example.com/ HTTP/1.1\r\n\r\n"))
        assertNull(parse("CONNECT example.com HTTP/1.1\r\n\r\n"))
        assertNull(parse("CONNECT example.com:0 HTTP/1.1\r\n\r\n"))
        assertNull(parse("CONNECT example.com:443 SPDY/3\r\n\r\n"))
        assertNull(parse("garbage\r\n\r\n"))
    }

    @Test
    fun rewriteDropsHopByHopHeaders() {
        val head = "POST http://example.com/x HTTP/1.1\r\nHost: example.com\r\nProxy-Connection: keep-alive\r\n" +
            "Connection: keep-alive\r\nContent-Length: 3\r\n\r\n"
        val r = parse(head)!!
        val out = String(CYLLocalProxy.rewriteForOrigin(head.toByteArray(Charsets.ISO_8859_1), r), Charsets.ISO_8859_1)
        assertEquals("POST /x HTTP/1.1\r\nHost: example.com\r\nContent-Length: 3\r\nConnection: close\r\n\r\n", out)
    }

    @Test
    fun ipLiterals() {
        assertEquals("192.0.2.4", CYLLocalProxy.parseIpLiteral("192.0.2.4")!!.hostAddress)
        assertTrue(CYLLocalProxy.parseIpLiteral("[::1]")!!.isLoopbackAddress)
        assertNull(CYLLocalProxy.parseIpLiteral("256.1.1.1"))
        assertNull(CYLLocalProxy.parseIpLiteral("example.com"))
        assertNull(CYLLocalProxy.parseIpLiteral("evil.com:80"))
    }

    @Test
    fun candidatesPutMappedAddressesFirst() {
        val proxy = CYLLocalProxy()
        proxy.setHostMappings(mapOf("API.example.test" to "127.0.0.9"))
        proxy.fallbackToSystemDns = false
        assertEquals(listOf("127.0.0.9"), proxy.candidates("api.EXAMPLE.test").map { it.hostAddress }.toList())
        proxy.resolver = { host -> if (host == "other.test") listOf("192.0.2.1", "not-an-ip") else null }
        assertEquals(listOf("192.0.2.1"), proxy.candidates("other.test").map { it.hostAddress }.toList())
    }
}
