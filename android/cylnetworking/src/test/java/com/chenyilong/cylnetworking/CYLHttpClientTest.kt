package com.chenyilong.cylnetworking

import com.chenyilong.cylnetworking.CYLRequestBody.Companion.toRequestBody
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import okio.Buffer
import okio.GzipSink
import okio.buffer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit

/** The client on the default OkHttp engine, against a local server. */
class CYLHttpClientTest {
    private val server = MockWebServer()
    private val client = CYLHttpClient()

    @Before
    fun setUp() = server.start()

    @After
    fun tearDown() = server.close()

    private fun url(path: String) = server.url(path).toString()

    @Test
    fun getReturnsStatusHeadersAndBody() {
        server.enqueue(MockResponse.Builder().code(201).addHeader("X-A", "1").addHeader("x-a", "2").body(
            "hello").build())

        val response = client.newCall(CYLRequest.Builder().url(url("/get")).header("X-Client", "cyl").build()).execute()

        assertEquals(201, response.code)
        assertEquals("hello", response.body.string())
        assertEquals(listOf("1", "2"), response.headers.values("X-A"))
        assertEquals("OkHttp", response.engine)
        assertEquals("http/1.1", response.protocol)
        assertEquals("cyl", server.takeRequest().headers["X-Client"])
    }

    @Test
    fun aMalformedHeaderNameIsSkipped() {
        server.enqueue(MockResponse.Builder().addHeaderLenient("Foo Bar", "x").addHeader("X-A", "1").body("ok").build())

        val response = client.newCall(CYLRequest.Builder().url(url("/")).build()).execute()

        assertEquals("1", response.headers["X-A"])
        assertEquals("ok", response.body.string())
    }

    @Test
    fun postSendsBodyAndContentType() {
        server.enqueue(MockResponse.Builder().body("ok").build())

        client.newCall(CYLRequest.Builder().url(url("/post")).post(
            "{\"a\":1}".toRequestBody("application/json")).build())
            .execute()

        val recorded = server.takeRequest()
        assertEquals("POST", recorded.method)
        assertEquals("{\"a\":1}", recorded.body?.utf8())
        assertEquals("application/json", recorded.headers["Content-Type"]?.substringBefore(';'))
    }

    @Test
    fun redirectsAreFollowedUnlessTurnedOff() {
        server.enqueue(MockResponse.Builder().code(302).addHeader("Location", "/final").build())
        server.enqueue(MockResponse.Builder().body("final").build())
        val followed = client.newCall(CYLRequest.Builder().url(url("/start")).build()).execute()
        assertEquals("final", followed.body.string())
        assertTrue(followed.url.endsWith("/final"))

        server.enqueue(MockResponse.Builder().code(302).addHeader("Location", "/final").build())
        val stopped = client.newBuilder().followRedirects(false).build()
            .newCall(CYLRequest.Builder().url(url("/start")).build()).execute()
        assertEquals(302, stopped.code)
        assertTrue(stopped.isRedirect)
    }

    @Test
    fun cancelReportsCanceledWhenTheEngineThenFailsOutsideIOException() {
        // [EN] An engine that fails with its own exception while it is being canceled. [CN] 取消过程中引擎抛出非 IOException。
        for (failure in listOf(IllegalStateException("torn down"), UnsatisfiedLinkError("no library"))) {
            lateinit var call: CYLCall
            val exchange = object : CYLExchange {
                override fun execute(): CYLResponse {
                    call.cancel()
                    throw failure
                }

                override fun cancel() = Unit
            }
            val engine = object : CYLNetworkEngine {
                override val name = "failing"

                override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange = exchange
            }
            val result = CompletableFuture<IOException>()
            call = CYLHttpClient.Builder().engine(engine).build().newCall(CYLRequest.Builder().url(url("/x")).build())
            call.enqueue(object : CYLCallback {
                override fun onFailure(call: CYLCall, e: IOException) {
                    result.complete(e)
                }

                override fun onResponse(call: CYLCall, response: CYLResponse) {
                    result.completeExceptionally(AssertionError("unexpected response"))
                }
            })

            val error = result.get(5, TimeUnit.SECONDS)
            assertEquals("Canceled", error.message)
            assertSame(failure, error.cause)
        }
    }

    @Test
    fun gzipBodyIsDecoded() {
        val gzip = Buffer()
        GzipSink(gzip).buffer().use { it.writeUtf8("zipped") }
        server.enqueue(MockResponse.Builder().addHeader("Content-Encoding", "gzip").body(gzip).build())

        val response = client.newCall(CYLRequest.Builder().url(url("/gzip")).build()).execute()

        assertEquals("zipped", response.body.string())
        assertNull(response.header("Content-Encoding"))
    }

    @Test
    fun enqueueCallsBack() {
        server.enqueue(MockResponse.Builder().body("async").build())
        val result = CompletableFuture<String>()

        client.newCall(CYLRequest.Builder().url(url("/async")).build()).enqueue(object : CYLCallback {
            override fun onFailure(call: CYLCall, e: IOException) { result.completeExceptionally(e) }
            override fun onResponse(call: CYLCall, response: CYLResponse) { result.complete(response.body.string()) }
        })

        assertEquals("async", result.get(10, TimeUnit.SECONDS))
    }

    @Test
    fun canceledCallFails() {
        val call = client.newCall(CYLRequest.Builder().url(url("/never")).build())
        call.cancel()
        try {
            call.execute()
            fail("expected IOException")
        } catch (e: IOException) {
            assertEquals("Canceled", e.message)
        }
        assertTrue(call.isCanceled())
    }

    @Test
    fun callTimeoutStopsASlowResponse() {
        server.enqueue(MockResponse.Builder().headersDelay(5, TimeUnit.SECONDS).body("late").build())
        val quick = client.newBuilder().callTimeout(200, TimeUnit.MILLISECONDS).build()
        try {
            quick.newCall(CYLRequest.Builder().url(url("/slow")).build()).execute()
            fail("expected a timeout")
        } catch (e: InterruptedIOException) {
            assertEquals("timeout", e.message)
        }
    }

    @Test
    fun callRunsOnce() {
        server.enqueue(MockResponse.Builder().body("once").build())
        val call = client.newCall(CYLRequest.Builder().url(url("/once")).build())
        call.execute()
        try {
            call.execute()
            fail("expected IllegalStateException")
        } catch (_: IllegalStateException) {
            assertTrue(call.isExecuted())
        }
    }

    @Test
    fun newBuilderTakesTheContentTypeOfTheNewBody() {
        val first = CYLRequest.Builder().url("http://example.invalid/").post("a".toRequestBody("text/plain")).build()
        assertEquals("text/plain", first.header("Content-Type"))
        val second = first.newBuilder().post("{}".toRequestBody("application/json")).build()
        assertEquals("application/json", second.header("Content-Type"))
        // a Content-Type the request set itself stays
        val own = CYLRequest.Builder().url("http://example.invalid/").header("Content-Type", "text/csv")
            .post("a".toRequestBody("text/plain")).build()
        assertEquals("text/csv", own.newBuilder().post("b".toRequestBody("application/json")).build().header(
            "Content-Type"))
        // and no body means no type from the old one
        assertNull(first.newBuilder().get().build().header("Content-Type"))
    }

    @Test
    fun newBuilderSwitchesEngineAndKeepsSettings() {
        val fake = object : CYLNetworkEngine {
            override val name = "Fake"
            var options: CYLEngineOptions? = null
            override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange {
                this.options = options
                return object : CYLExchange {
                    override fun execute() = CYLResponse(request, 204, "", CYLHeaders.of(),
                        CYLResponseBody(null, ByteArray(0)),
                        request.url, "", name)
                    override fun cancel() = Unit
                }
            }
        }
        val base = CYLHttpClient.Builder().connectTimeout(3, TimeUnit.SECONDS).followRedirects(false).build()
        assertTrue(base.engine is CYLOkHttpEngine)

        val switched = base.newBuilder().engine(fake).build()
        val response = switched.newCall(CYLRequest.Builder().url("https://example.invalid/").build()).execute()

        assertSame(fake, switched.engine)
        assertEquals("Fake", response.engine)
        assertEquals(CYLEngineOptions(3_000, false), fake.options)
    }

    @Test
    fun enqueueReportsARuntimeExceptionFromTheEngine() {
        val failing = object : CYLNetworkEngine {
            override val name = "failing"
            override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange =
                throw IllegalStateException("engine bug")
        }
        val client = CYLHttpClient.Builder().engine(failing).build()
        val result = CompletableFuture<IOException>()
        client.newCall(CYLRequest.Builder().url(url("/never")).build()).enqueue(object : CYLCallback {
            override fun onFailure(call: CYLCall, e: IOException) { result.complete(e) }
            override fun onResponse(call: CYLCall, response: CYLResponse) {
                result.completeExceptionally(AssertionError("response"))
            }
        })
        val e = result.get(5, TimeUnit.SECONDS)
        assertTrue(e.cause is IllegalStateException)
    }

    @Test
    fun enqueueReportsAMissingNativeLibrary() {
        val missing = object : CYLNetworkEngine {
            override val name = "missing"
            override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange =
                throw UnsatisfiedLinkError("dlopen failed: library \"libcylcurljni.so\" not found")
        }
        val client = CYLHttpClient.Builder().engine(missing).build()
        val result = CompletableFuture<IOException>()
        client.newCall(CYLRequest.Builder().url(url("/never")).build()).enqueue(object : CYLCallback {
            override fun onFailure(call: CYLCall, e: IOException) { result.complete(e) }
            override fun onResponse(call: CYLCall, response: CYLResponse) {
                result.completeExceptionally(AssertionError("response"))
            }
        })
        assertTrue(result.get(5, TimeUnit.SECONDS).cause is UnsatisfiedLinkError)
    }

    @Test
    fun requestBuilderChecksItsInput() {
        val request = CYLRequest.Builder().url("https://example.com/a").addHeader("Accept", "a").addHeader("accept",
            "b")
            .delete().build()
        assertEquals(listOf("a", "b"), request.headers.values("ACCEPT"))
        assertEquals("DELETE", request.method)
        assertNull(request.body)
        assertEquals("text/plain", CYLRequest.Builder().url("http://h/").put("x".toRequestBody("text/plain")).build()
            .header("content-type"))

        assertThrows { CYLRequest.Builder().url("ftp://example.com/") }
        assertThrows { CYLRequest.Builder().method("GET", "x".toRequestBody()) }
        assertThrows { CYLRequest.Builder().method("POST", null) }
        assertThrows { CYLRequest.Builder().header("Bad Name", "x") }
        assertThrows { CYLRequest.Builder().header("X", "a\r\nInjected: 1") }
        assertFalse(CYLRequest.Builder().url("http://h/").build().headers.names().contains("Content-Type"))
    }

    private fun assertThrows(block: () -> Unit) {
        try {
            block()
            fail("expected IllegalArgumentException")
        } catch (_: IllegalArgumentException) {
            // Expected.
        }
    }
}
