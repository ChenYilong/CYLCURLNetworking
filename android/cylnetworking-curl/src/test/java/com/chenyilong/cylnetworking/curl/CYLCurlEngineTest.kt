package com.chenyilong.cylnetworking.curl

import com.chenyilong.cylnetworking.CYLCall
import com.chenyilong.cylnetworking.CYLCallback
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLRequestBody.Companion.toRequestBody
import com.chenyilong.cylnetworking.CYLResponse
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okhttp3.Protocol
import okhttp3.tls.HandshakeCertificates
import okhttp3.tls.HeldCertificate
import okio.Buffer
import okio.GzipSink
import okio.buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit

/**
 * Requests run only with the JNI library built for this computer (`scripts/verify-android/curl-host.sh`), which links
 * the system libcurl: they check the JNI bridge and the Kotlin engine, not the Android binary.
 */
class CYLCurlEngineTest {
    private val server = MockWebServer()
    private val client = CYLHttpClient.Builder().engine(CYLCurlEngine()).build()

    @Before
    fun setUp() = server.start()

    @After
    fun tearDown() = server.close()

    private fun url(path: String) = server.url(path).toString()

    private fun requireNative() {
        val loaded = runCatching { CYLCurlNative.version() }
        assumeTrue("JNI library not built: run scripts/verify-android/curl-host.sh", loaded.isSuccess)
    }

    @Test
    fun urlsAreEncodedLikeOkHttp() {
        assertEquals("http://h/a%20b/%E2%82%AC?q=%E4%BD%A0%20x&r=%41%25#f%20g",
            CYLCurlEngine.encodeUrl("http://h/a b/€?q=你 x&r=%41%25#f g"))
        assertEquals("https://u:p@h:8443/p?x=1", CYLCurlEngine.encodeUrl("https://u:p@h:8443/p?x=1"))
        assertEquals("http://xn--bcher-kva.example/", CYLCurlEngine.encodeUrl("http://bücher.example/"))
        assertEquals("http://[::1]:80/x", CYLCurlEngine.encodeUrl("http://[::1]:80/x"))
    }

    @Test
    fun aRequestWithASpaceAndNonAsciiInThePathReachesTheServerEncoded() {
        requireNative()
        server.enqueue(MockResponse.Builder().code(200).body("ok").build())
        assertEquals(200, client.newCall(CYLRequest.Builder().url(url("/a b/你")).build()).execute().code)
        assertEquals("/a%20b/%E4%BD%A0", server.takeRequest().url.encodedPath)
    }

    @Test
    fun headerLinesForCurl() {
        val get = CYLRequest.Builder().url("http://h/").header("X-Empty", "").header("Accept", "a").build()
        assertEquals(listOf("X-Empty;", "Accept: a", "Expect:"), CYLCurlEngine.curlHeaderLines(get).toList())

        val post = CYLRequest.Builder().url("http://h/").post("x".toRequestBody()).build()
        assertEquals(listOf("Content-Type:", "Expect:"), CYLCurlEngine.curlHeaderLines(post).toList())
    }

    @Test
    fun aRangeRequestAsksForNoCompression() {
        val range = CYLRequest.Builder().url("http://h/").header("Range", "bytes=0-1").build()
        assertEquals(
            listOf("Range: bytes=0-1", "Expect:", "Accept-Encoding: identity"),
                CYLCurlEngine.curlHeaderLines(range).toList(),
        )
        val own = CYLRequest.Builder().url("http://h/").header("Range", "bytes=0-1").header("Accept-Encoding",
            "br").build()
        assertEquals(listOf("Range: bytes=0-1", "Accept-Encoding: br", "Expect:"),
            CYLCurlEngine.curlHeaderLines(own).toList())
    }

    @Test
    fun aMalformedHeaderNameIsSkipped() {
        val (_, headers) = CYLCurlEngine.parseHeaders("HTTP/1.1 200 OK\r\nFoo Bar: x\r\nX-A: 1\r\n\r\n".toByteArray())
        assertEquals(1, headers.size)
        assertEquals("1", headers["X-A"])
    }

    @Test
    fun parseKeepsTheLastResponse() {
        val raw = "HTTP/1.1 302 Found\r\nLocation: /b\r\nX-Old: 1\r\n\r\n" +
            "HTTP/1.1 100 Continue\r\n\r\n" +
            "HTTP/2 200 \r\ncontent-type: text/plain\r\nx-a: 1\r\nx-a: 2\r\n" +
                "content-encoding: gzip\r\ncontent-length: 9\r\n\r\n"
        val (message, headers) = CYLCurlEngine.parseHeaders(raw.toByteArray())
        assertEquals("", message)
        assertEquals(listOf("1", "2"), headers.values("X-A"))
        assertNull(headers["X-Old"])
        assertNull(headers["Content-Encoding"])
        assertNull(headers["Content-Length"])
        assertEquals("Found", CYLCurlEngine.parseHeaders("HTTP/1.1 302 Found\r\n\r\n".toByteArray()).first)
        assertEquals("h2", CYLCurlEngine.protocolName(3))
    }

    @Test
    fun getReturnsStatusHeadersAndBody() {
        requireNative()
        server.enqueue(MockResponse.Builder().status("HTTP/1.1 201 Created").addHeader("X-A", "1").addHeader("x-a", "2")
            .body("hello").build())

        val response = client.newCall(CYLRequest.Builder().url(url("/get")).header("X-Client", "cyl").build()).execute()

        assertEquals(201, response.code)
        assertEquals("Created", response.message)
        assertEquals("hello", response.body.string())
        assertEquals(listOf("1", "2"), response.headers.values("X-A"))
        assertEquals("libcurl", response.engine)
        assertEquals("http/1.1", response.protocol)
        assertEquals("cyl", server.takeRequest().headers["X-Client"])
    }

    @Test
    fun postSendsTheBodyWithoutAFormType() {
        requireNative()
        server.enqueue(MockResponse.Builder().body("ok").build())
        server.enqueue(MockResponse.Builder().body("ok").build())

        client.newCall(CYLRequest.Builder().url(url("/json")).post(
            "{\"a\":1}".toRequestBody("application/json")).build())
            .execute()
        client.newCall(CYLRequest.Builder().url(url("/put")).put(ByteArray(3) { 0 }.toRequestBody()).build()).execute()

        val json = server.takeRequest()
        assertEquals("POST", json.method)
        assertEquals("{\"a\":1}", json.body?.utf8())
        assertEquals("application/json", json.headers["Content-Type"])
        val put = server.takeRequest()
        assertEquals("PUT", put.method)
        assertEquals(3L, put.bodySize)
        assertNull(put.headers["Content-Type"])
    }

    @Test
    fun redirectsAreFollowedUnlessTurnedOff() {
        requireNative()
        server.enqueue(MockResponse.Builder().code(302).addHeader("Location", "/final").build())
        server.enqueue(MockResponse.Builder().body("final").build())
        val followed = client.newCall(CYLRequest.Builder().url(url("/start")).build()).execute()
        assertEquals("final", followed.body.string())
        assertTrue(followed.url.endsWith("/final"))

        server.enqueue(MockResponse.Builder().code(302).addHeader("Location", "/final").build())
        val stopped = client.newBuilder().followRedirects(false).build()
            .newCall(CYLRequest.Builder().url(url("/start")).build()).execute()
        assertEquals(302, stopped.code)
    }

    @Test
    fun aRedirectKeepsTheMethodAndBodyOfAPut() {
        requireNative()
        server.enqueue(MockResponse.Builder().code(307).addHeader("Location", "/next").build())
        server.enqueue(MockResponse.Builder().body("ok").build())

        client.newCall(CYLRequest.Builder().url(url("/start")).put(
            ByteArray(3) { 0 }.toRequestBody()).build()).execute()
            .body.string()

        val first = server.takeRequest()
        assertEquals("PUT", first.method)
        val next = server.takeRequest()
        assertEquals("/next", next.target)
        assertEquals("PUT", next.method)
        assertEquals(3L, next.bodySize)
    }

    @Test
    fun gzipBodyIsDecoded() {
        requireNative()
        val gzip = Buffer()
        GzipSink(gzip).buffer().use { it.writeUtf8("zipped") }
        server.enqueue(MockResponse.Builder().addHeader("Content-Encoding", "gzip").body(gzip).build())

        val response = client.newCall(CYLRequest.Builder().url(url("/gzip")).build()).execute()

        assertEquals("zipped", response.body.string())
        assertNull(response.header("Content-Encoding"))
    }

    @Test
    fun httpsWithHttp2AndTheGivenCa() {
        requireNative()
        val root = HeldCertificate.Builder().certificateAuthority(0).build()
        val leaf = HeldCertificate.Builder().addSubjectAlternativeName("localhost").signedBy(root).build()
        server.useHttps(HandshakeCertificates.Builder().heldCertificate(leaf).build().sslSocketFactory())
        server.protocols = listOf(Protocol.HTTP_2, Protocol.HTTP_1_1)
        server.enqueue(MockResponse.Builder().body("secure").build())
        val https = CYLHttpClient.Builder().engine(CYLCurlEngine(root.certificatePem().toByteArray())).build()

        val response = https.newCall(CYLRequest.Builder().url(server.url("/tls").toString()).build()).execute()

        assertEquals("secure", response.body.string())
        assertEquals("h2", response.protocol)
    }

    @Test
    fun httpRedirectToHttpsUsesTheGivenCa() {
        requireNative()
        val root = HeldCertificate.Builder().certificateAuthority(0).build()
        val leaf = HeldCertificate.Builder().addSubjectAlternativeName("localhost").signedBy(root).build()
        MockWebServer().use { secure ->
            secure.useHttps(HandshakeCertificates.Builder().heldCertificate(leaf).build().sslSocketFactory())
            secure.start()
            secure.enqueue(MockResponse.Builder().body("secure").build())
            server.enqueue(MockResponse.Builder().code(302).addHeader("Location",
                secure.url("/tls").toString()).build())
            val https = CYLHttpClient.Builder().engine(CYLCurlEngine(root.certificatePem().toByteArray())).build()

            val response = https.newCall(CYLRequest.Builder().url(url("/start")).build()).execute()

            assertEquals("secure", response.body.string())
            assertTrue(response.url.startsWith("https://"))
        }
    }

    @Test
    fun connectToLinesForHostMappings() {
        assertNull(CYLCurlEngine.connectToLines(emptyMap()))
        // curl gets the URL's host in punycode, so the mapping must name it the same way.
        assertEquals(
            listOf("xn--bcher-kva.cyl.test::203.0.113.7:"),
            CYLCurlEngine.connectToLines(mapOf("B\u00fccher.cyl.test" to "203.0.113.7"))!!.toList(),
        )
        // UTS #46 nontransitional, as OkHttp: the sharp s stays, full-width letters and the ideographic dot are mapped.
        assertEquals(
            listOf("xn--fa-hia.test::203.0.113.7:"),
            CYLCurlEngine.connectToLines(mapOf("\uff26\uff21\u00df\u3002test" to "203.0.113.7"))!!.toList(),
        )
        assertEquals("http://xn--fa-hia.test/", CYLCurlEngine.encodeUrl("http://fa\u00df.test/"))
        assertEquals(
            listOf("api.cyl.test::203.0.113.7:", "v6.cyl.test::[2001:db8::1]:"),
            CYLCurlEngine.connectToLines(mapOf("API.cyl.test" to "203.0.113.7",
                "v6.cyl.test" to "2001:db8::1"))!!.toList(),
        )
        assertThrows(IllegalArgumentException::class.java) {
            CYLCurlEngine.connectToLines(mapOf("a.test:443" to "203.0.113.7"))
        }
        assertThrows(IllegalArgumentException::class.java) { CYLCurlEngine.connectToLines(mapOf("a.test" to "")) }
        assertThrows(IllegalArgumentException::class.java) {
            CYLCurlEngine.connectToLines(mapOf("a.test" to "2001:db8::1%wlan0"))
        }
        assertThrows(IllegalArgumentException::class.java) {
            CYLCurlEngine.connectToLines(mapOf("a.test" to "203.0.113.7:8443"))
        }
        assertThrows(IllegalArgumentException::class.java) {
            CYLCurlEngine.connectToLines(mapOf("a.test" to "host:name"))
        }
        assertThrows(IllegalArgumentException::class.java) {
            CYLCurlEngine(hostMappings = mapOf("a.test:443" to "203.0.113.7"))
        }
    }

    @Test
    fun hostMappingsConnectToTheMappedAddressAndKeepTheHostName() {
        requireNative()
        val root = HeldCertificate.Builder().certificateAuthority(0).build()
        val leaf = HeldCertificate.Builder().addSubjectAlternativeName("api.cyl.test").signedBy(root).build()
        server.useHttps(HandshakeCertificates.Builder().heldCertificate(leaf).build().sslSocketFactory())
        server.enqueue(MockResponse.Builder().body("mapped").build())
        val engine = CYLCurlEngine(root.certificatePem().toByteArray(), mapOf("api.cyl.test" to "127.0.0.1"))
        val client = CYLHttpClient.Builder().engine(engine).build()

        val response = client.newCall(CYLRequest.Builder().url(
            "https://api.cyl.test:${server.port}/dns").build()).execute()

        assertEquals("mapped", response.body.string())
        assertEquals("api.cyl.test", server.takeRequest().url.host) // :authority over h2, Host over HTTP/1.1
    }

    @Test
    fun theSameConfigurationReusesTheConnection() {
        requireNative()
        server.enqueue(MockResponse.Builder().body("one").build())
        server.enqueue(MockResponse.Builder().body("two").build())

        assertEquals("one", client.newCall(CYLRequest.Builder().url(url("/a")).build()).execute().body.string())
        assertEquals("two", client.newCall(CYLRequest.Builder().url(url("/b")).build()).execute().body.string())

        assertEquals(0, server.takeRequest().connectionIndex)
        assertEquals(0, server.takeRequest().connectionIndex)
    }

    @Test
    fun aDifferentCaDoesNotReuseAConnectionTheOtherOneOpened() {
        requireNative()
        val root = HeldCertificate.Builder().certificateAuthority(0).build()
        val leaf = HeldCertificate.Builder().addSubjectAlternativeName("localhost").signedBy(root).build()
        server.useHttps(HandshakeCertificates.Builder().heldCertificate(leaf).build().sslSocketFactory())
        server.enqueue(MockResponse.Builder().body("trusted").build())
        server.enqueue(MockResponse.Builder().body("must not be served").build())
        val trusting = CYLHttpClient.Builder().engine(CYLCurlEngine(root.certificatePem().toByteArray())).build()
        val other = HeldCertificate.Builder().certificateAuthority(0).build()
        val distrusting = CYLHttpClient.Builder().engine(CYLCurlEngine(other.certificatePem().toByteArray())).build()
        val https = server.url("/tls").toString()

        assertEquals("trusted", trusting.newCall(CYLRequest.Builder().url(https).build()).execute().body.string())
        try {
            distrusting.newCall(CYLRequest.Builder().url(https).build()).execute()
            fail("the second CA does not trust the server: the open connection must not be reused")
        } catch (e: IOException) {
            assertTrue(e.message, e.message!!.startsWith("curl error 60"))
        }
    }

    @Test
    fun aDifferentHostMappingDoesNotReuseAConnectionToTheOtherAddress() {
        requireNative()
        val root = HeldCertificate.Builder().certificateAuthority(0).build()
        val leaf = HeldCertificate.Builder().addSubjectAlternativeName("api.cyl.test").signedBy(root).build()
        val sockets = HandshakeCertificates.Builder().heldCertificate(leaf).build().sslSocketFactory()
        server.useHttps(sockets)
        val ipv4 = java.net.InetAddress.getByName("127.0.0.1")
        val ipv6 = java.net.InetAddress.getByName("::1")
        server.close()
        val first = MockWebServer().apply { useHttps(sockets); start(ipv4, 0) }
        val second = MockWebServer()
        try {
            second.useHttps(sockets)
            second.start(ipv6, first.port)
        } catch (e: IOException) {
            first.close()
            assumeTrue("no IPv6 loopback with the same port: ${e.message}", false)
        }
        try {
            first.enqueue(MockResponse.Builder().body("first").build())
            second.enqueue(MockResponse.Builder().body("second").build())
            val ca = root.certificatePem().toByteArray()
            val toFirst = CYLHttpClient.Builder().engine(CYLCurlEngine(ca,
                mapOf("api.cyl.test" to "127.0.0.1"))).build()
            val toSecond = CYLHttpClient.Builder().engine(CYLCurlEngine(ca, mapOf("api.cyl.test" to "::1"))).build()
            val https = "https://api.cyl.test:${first.port}/dns"

            assertEquals("first", toFirst.newCall(CYLRequest.Builder().url(https).build()).execute().body.string())
            assertEquals("second", toSecond.newCall(CYLRequest.Builder().url(https).build()).execute().body.string())
        } finally {
            first.close()
            second.close()
        }
    }

    @Test
    fun untrustedCertificateFails() {
        requireNative()
        val leaf = HeldCertificate.Builder().addSubjectAlternativeName("localhost").build()
        server.useHttps(HandshakeCertificates.Builder().heldCertificate(leaf).build().sslSocketFactory())
        val other = HeldCertificate.Builder().certificateAuthority(0).build()
        val https = CYLHttpClient.Builder().engine(CYLCurlEngine(other.certificatePem().toByteArray())).build()

        try {
            https.newCall(CYLRequest.Builder().url(server.url("/tls").toString()).build()).execute()
            fail("expected a certificate error")
        } catch (e: IOException) {
            assertTrue(e.message, e.message!!.startsWith("curl error 60"))
        }
    }

    @Test
    fun manyConcurrentCallsGetTheirOwnAnswerWhileOthersAreCanceled() {
        requireNative()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse =
                MockResponse.Builder().body(request.url.encodedPath).build()
        }
        val count = 48
        val results = List(count) { CompletableFuture<String>() }
        val calls = List(count) { client.newCall(CYLRequest.Builder().url(url("/p$it")).build()) }
        calls.forEachIndexed { index, call ->
            call.enqueue(object : CYLCallback {
                override fun onFailure(call: CYLCall, e: IOException) { results[index].completeExceptionally(e) }
                override fun onResponse(call: CYLCall, response: CYLResponse) {
                    results[index].complete(response.body.string())
                }
            })
        }
        calls.filterIndexed { index, _ -> index % 4 == 3 }.forEach { it.cancel() }

        for (index in 0 until count) {
            val outcome = runCatching { results[index].get(20, TimeUnit.SECONDS) }
            if (index % 4 == 3) {
                // A canceled call may fail or, if it was already done, answer: never with another call's body.
                outcome.onSuccess { assertEquals("/p$index", it) }
            } else {
                assertEquals("/p$index", outcome.getOrThrow())
            }
        }
    }

    @Test
    fun enqueueCallsBack() {
        requireNative()
        server.enqueue(MockResponse.Builder().body("async").build())
        val result = CompletableFuture<String>()

        client.newCall(CYLRequest.Builder().url(url("/async")).build()).enqueue(object : CYLCallback {
            override fun onFailure(call: CYLCall, e: IOException) { result.completeExceptionally(e) }
            override fun onResponse(call: CYLCall, response: CYLResponse) { result.complete(response.body.string()) }
        })

        assertEquals("async", result.get(10, TimeUnit.SECONDS))
    }

    @Test
    fun callTimeoutCancelsTheTransfer() {
        requireNative()
        server.enqueue(MockResponse.Builder().headersDelay(5, TimeUnit.SECONDS).body("late").build())
        val quick = client.newBuilder().callTimeout(300, TimeUnit.MILLISECONDS).build()
        val started = System.nanoTime()
        try {
            quick.newCall(CYLRequest.Builder().url(url("/slow")).build()).execute()
            fail("expected a timeout")
        } catch (e: InterruptedIOException) {
            assertEquals("timeout", e.message)
        }
        // The progress callback aborts the transfer within about a second, long before the 5 s response.
        assertTrue(System.nanoTime() - started < TimeUnit.SECONDS.toNanos(3))
    }

    @Test
    fun connectionErrorIsAnIOException() {
        requireNative()
        val port = server.port
        server.close()
        try {
            client.newCall(CYLRequest.Builder().url("http://127.0.0.1:$port/").build()).execute()
            fail("expected IOException")
        } catch (e: IOException) {
            assertTrue(e.message, e.message!!.startsWith("curl error 7"))
        }
    }
}
