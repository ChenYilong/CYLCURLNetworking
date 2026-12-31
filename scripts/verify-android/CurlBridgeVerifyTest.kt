package com.chenyilong.cylnetworking.curl

import androidx.test.platform.app.InstrumentationRegistry
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLRequestBody
import com.chenyilong.cylnetworking.CYLResponse
import com.chenyilong.cylnetworking.EngineVerifyCases
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import mockwebserver3.SocketEffect
import okio.Buffer
import okio.GzipSink
import okio.buffer
import okhttp3.tls.HandshakeCertificates
import okhttp3.tls.HeldCertificate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.DataInputStream
import java.util.concurrent.CountDownLatch
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket
import kotlin.concurrent.thread

private const val LOOPBACK = "127.0.0.1"
private const val CURL_ERROR = "curl error"
private const val CURL_ERROR_TIMEOUT = "curl error 28"
private const val BASIC_X_Y = "Basic eDp5" // the login x:y

/**
 * The shipped libcurl and the JNI bridge against servers inside the test process (loopback of the device):
 * redirects, the pool of idle handles (connection reuse, another CA, another mapping) and the HTTP/3 fallback.
 */
class CurlBridgeVerifyTest {
    private fun client(engine: CYLCurlEngine) = CYLHttpClient.Builder().engine(engine).build()

    private fun CYLHttpClient.get(url: String): CYLResponse = newCall(CYLRequest.Builder().url(url).build()).execute()

    private fun answering(address: String = LOOPBACK, port: Int = 0, answer: (RecordedRequest) -> MockResponse) =
        MockWebServer().apply {
            dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest) = answer(request)
            }
            start(InetAddress.getByName(address), port)
        }

    private fun body(text: String) = MockResponse.Builder().body(text).build()

    private fun certificate() = HeldCertificate.Builder().addSubjectAlternativeName("localhost").build()

    private fun https(certificate: HeldCertificate, server: MockWebServer) = server.apply {
        useHttps(HandshakeCertificates.Builder().heldCertificate(certificate).build().sslSocketFactory())
    }

    private fun pem(certificate: HeldCertificate) = certificate.certificatePem().toByteArray()

    /** The method the redirect target receives. */
    private fun methodAfter(status: Int, request: CYLRequest.Builder): String {
        val server = answering { received ->
            if (received.url.encodedPath == "/target") body(received.method)
            else MockResponse.Builder().code(status).addHeader("Location", "/target").build()
        }
        server.use {
            val url = "http://127.0.0.1:${it.port}/from"
            return client(CYLCurlEngine()).newCall(request.url(url).build()).execute().body.string()
        }
    }

    @Test
    fun aDeleteWithoutABodyBecomesGetAfter303() = assertEquals("GET", methodAfter(303, CYLRequest.Builder().delete()))

    @Test
    fun aCustomMethodWithoutABodyBecomesGetAfter303() =
        assertEquals("GET", methodAfter(303, CYLRequest.Builder().method("PURGE", null)))

    @Test
    fun aPutBecomesGetAfter303() =
        assertEquals("GET", methodAfter(303, CYLRequest.Builder().put(CYLRequestBody(null, "abc".toByteArray()))))

    @Test
    fun aDeleteStaysDeleteAfter307() = assertEquals("DELETE", methodAfter(307, CYLRequest.Builder().delete()))

    @Test
    fun aNonAsciiHostMappingApplies() {
        answering { body(it.headers["Host"].orEmpty()) }.use { server ->
            val engine = CYLCurlEngine(hostMappings = mapOf("bücher.cyl.test" to LOOPBACK))
            val answer = client(engine).get("http://bücher.cyl.test:${server.port}/").body.string()
            assertEquals("xn--bcher-kva.cyl.test:${server.port}", answer)
        }
    }

    @Test
    fun twoRequestsUseOneConnection() {
        val certificate = certificate()
        https(certificate, answering { body("ok") }).use { server ->
            val client = client(CYLCurlEngine(pem(certificate)))
            val url = "https://localhost:${server.port}/"
            assertEquals("ok", client.get(url).body.string())
            assertEquals("ok", client.get(url).body.string())
            val first = server.takeRequest()
            val second = server.takeRequest()
            assertEquals("the second request opened a new connection", first.connectionIndex, second.connectionIndex)
            assertEquals(1, second.exchangeIndex)
        }
    }

    @Test
    fun anotherCaDoesNotReuseTheConnection() {
        val certificate = certificate()
        https(certificate, answering { body("ok") }).use { server ->
            val url = "https://localhost:${server.port}/"
            assertEquals("ok", client(CYLCurlEngine(pem(certificate))).get(url).body.string())
            try {
                client(CYLCurlEngine(pem(certificate()))).get(url)
                fail("a connection made with another CA was reused")
            } catch (e: IOException) {
                assertTrue(e.message, e.message.orEmpty().startsWith("curl error 60"))
            }
        }
    }

    @Test
    fun anotherMappingOfTheSameHostReachesItsOwnServer() {
        answering(LOOPBACK) { body("one") }.use { one ->
            answering("127.0.0.2", one.port) { body("two") }.use { _ ->
                val url = "http://${EngineVerifyCases.TEST_HOST}:${one.port}/"
                for ((address, expected) in listOf(LOOPBACK to "one", "127.0.0.2" to "two", LOOPBACK to "one")) {
                    val engine = CYLCurlEngine(hostMappings = mapOf(EngineVerifyCases.TEST_HOST to address))
                    assertEquals(expected, client(engine).get(url).body.string())
                }
            }
        }
    }

    @Test
    fun aSilentServerHitsTheReadTimeout() {
        answering { MockResponse.Builder().headersDelay(5, TimeUnit.SECONDS).body("late").build() }.use { server ->
            val started = System.nanoTime()
            try {
                client(CYLCurlEngine(readTimeoutMillis = 1000)).get("http://127.0.0.1:${server.port}/")
                fail("the read timeout did not fire")
            } catch (e: IOException) {
                assertTrue(e.message, e.message.orEmpty().startsWith(CURL_ERROR_TIMEOUT))
            }
            assertTrue(TimeUnit.NANOSECONDS.toSeconds(System.nanoTime() - started) < 4)
        }
    }

    // A listening socket that never answers: TCP connects, the TLS handshake never ends.
    private fun silentServer() =
        ServerSocket(0, 8, InetAddress.getByName(LOOPBACK)).apply { soTimeout = 10_000 } // bounds accept()

    private fun millisSince(started: Long) = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started)

    @Test
    fun callTimeoutEndsAStalledTlsHandshake() {
        silentServer().use { server ->
            val certificate = certificate()
            val client = client(CYLCurlEngine(pem(certificate))).newBuilder().callTimeout(300,
                TimeUnit.MILLISECONDS).build()
            val started = System.nanoTime()
            try {
                client.get("https://127.0.0.1:${server.localPort}/")
                fail("the call timeout did not fire")
            } catch (e: InterruptedIOException) {
                assertEquals("timeout", e.message)
            }
            assertTrue("took ${millisSince(started)} ms", millisSince(started) < 1500)
        }
    }

    @Test
    fun cancelEndsAStalledTlsHandshake() {
        silentServer().use { server ->
            val certificate = certificate()
            val call = client(CYLCurlEngine(pem(certificate)))
                .newCall(CYLRequest.Builder().url("https://127.0.0.1:${server.localPort}/").build())
            var failure: Throwable? = null
            val worker = thread { failure = runCatching { call.execute() }.exceptionOrNull() }
            server.accept().use { socket ->
                socket.soTimeout = 10_000
                socket.getInputStream().read() // the ClientHello: the handshake is under way
                val started = System.nanoTime()
                call.cancel()
                worker.join(20_000)
                assertTrue("took ${millisSince(started)} ms", millisSince(started) < 1500)
            }
            assertEquals("Canceled", failure?.message)
        }
    }

    /** Answers one request with [answer] and then stays silent, the connection open. */
    private fun stallingServer(answer: String, test: (port: Int) -> Unit) {
        silentServer().use { server ->
            var accepted: Socket? = null
            val writer = thread {
                runCatching {
                    accepted = server.accept().also {
                        it.soTimeout = 10_000
                        it.getInputStream().read(ByteArray(4096))
                        it.getOutputStream().write(answer.toByteArray(Charsets.ISO_8859_1))
                    }
                }
            }
            try {
                test(server.localPort)
            } finally {
                writer.join(5_000)
                accepted?.close()
            }
        }
    }

    private fun assertReadTimeout(request: CYLRequest.Builder, port: Int) {
        val started = System.nanoTime()
        try {
            client(CYLCurlEngine(readTimeoutMillis = 1000)).newCall(
                request.url("http://127.0.0.1:$port/").build()).execute()
            fail("the read timeout did not fire")
        } catch (e: IOException) {
            assertTrue(e.message, e.message.orEmpty().startsWith(CURL_ERROR_TIMEOUT))
        }
        assertTrue("took ${millisSince(started)} ms", millisSince(started) < 2500)
    }

    @Test
    fun readTimeoutAfterBodyDataIsOnTime() = stallingServer(
        "HTTP/1.1 200 OK\r\nContent-Length: 100000\r\n\r\n" + "x".repeat(1024),
    ) { assertReadTimeout(CYLRequest.Builder(), it) }

    @Test
    fun readTimeoutOfAPostToASilentServerIsOnTime() = stallingServer("") {
        assertReadTimeout(CYLRequest.Builder().post(CYLRequestBody(null, ByteArray(2048))), it)
    }

    @Test
    fun nonAsciiHostsFollowOkHttp() {
        answering { body(it.headers["Host"].orEmpty()) }.use { server ->
            val engine = CYLCurlEngine(hostMappings = mapOf("fa\u00df.test" to LOOPBACK))
            val answer = client(engine).get("http://\uff26\uff21\u00df\u3002TEST:${server.port}/").body.string()
            assertEquals("xn--fa-hia.test:${server.port}", answer)
        }
    }

    @Test
    fun threeHostsInTurnKeepTheirConnections() {
        val servers = List(3) { answering { body("ok") } }
        try {
            val client = client(CYLCurlEngine())
            fun round() = servers.forEach {
                assertEquals("ok", client.get("http://127.0.0.1:${it.port}/").body.string())
                Thread.sleep(1_200) // curl's own limit of 2 connections spares those younger than 1 s
            }
            round()
            round()
            for (server in servers) {
                val first = server.takeRequest()
                val second = server.takeRequest()
                assertEquals("a host lost its connection", first.connectionIndex, second.connectionIndex)
            }
        } finally {
            servers.forEach { it.close() }
        }
    }

    @Test
    fun aMalformedHeaderNameIsSkipped() {
        answering { MockResponse.Builder().addHeaderLenient("Foo Bar", "x").addHeader("X-A", "1").body(
            "ok").build() }.use {
            val response = client(CYLCurlEngine()).get("http://127.0.0.1:${it.port}/")
            assertEquals("1", response.headers["X-A"])
            assertEquals("ok", response.body.string())
        }
    }

    @Test
    fun aRangeRequestAsksForNoCompression() {
        answering { body(it.headers["Accept-Encoding"].orEmpty()) }.use {
            val request = CYLRequest.Builder().url("http://127.0.0.1:${it.port}/").header("Range", "bytes=0-1").build()
            assertEquals("identity", client(CYLCurlEngine()).newCall(request).execute().body.string())
        }
    }

    // The three behaviour changes of curl 8.24.0 that reach these engines (there is no proxy setting for the fourth).
    @Test
    fun aLoginInTheUrlIsKeptOverARedirectToTheSameOrigin() {
        var port = 0
        answering { body(it.headers["Authorization"].orEmpty()) }.use { other ->
            val away = other.port
            answering {
                val target = when (it.url.encodedPath) {
                    "/from" -> "http://127.0.0.1:$port/to"
                    "/away" -> "http://127.0.0.1:$away/to"
                    "/other" -> "http://x:y@127.0.0.1:$port/to"
                    "/one" -> "http:/x:y@127.0.0.1:$port/to"
                    "/three" -> "///x:y@127.0.0.1:$port/to"
                    else -> null
                }
                if (target == null) body(it.headers["Authorization"].orEmpty())
                else MockResponse.Builder().code(302).addHeader("Location", target).build()
            }.use {
                port = it.port
                val client = client(CYLCurlEngine())
                fun sent(login: String, path: String) = client.get("http://$login@127.0.0.1:$port/$path").body.string()
                assertEquals("Basic dTpw", sent("u:p", "to"))
                assertEquals("Basic dTpw", sent("u:p", "from"))
                assertEquals("Basic dUB4OnA6cQ==", sent("u%40x:p%3Aq", "from")) // u@x and p:q
                assertEquals("", sent("u:p", "away"))
                assertEquals(BASIC_X_Y, sent("u:p", "other"))
                assertEquals(BASIC_X_Y, sent("u:p", "one"))
                assertEquals(BASIC_X_Y, sent("u:p", "three"))
                assertEquals("Basic YQliOnA=", sent("a%09b:p", "from")) // a tab in the user name
                val own = CYLRequest.Builder().url("http://u:p@127.0.0.1:$port/from").header("Authorization",
                    "Token t").build()
                assertEquals("Token t", client.newCall(own).execute().body.string())
            }
        }
    }

    @Test
    fun aFailedLookupClosesThePooledConnections() {
        answering { body(it.connectionIndex.toString()) }.use {
            val client = client(CYLCurlEngine())
            val url = "http://127.0.0.1:${it.port}/"
            val first = client.get(url).body.string()
            assertEquals(first, client.get(url).body.string())
            try {
                client.get("https://nope.cyl.invalid/")
                fail("the name was resolved")
            } catch (e: IOException) {
                assertTrue(e.message, e.message.orEmpty().startsWith(CURL_ERROR))
            }
            assertNotEquals(first, client.get(url).body.string())
        }
    }

    /** Opt-in (CYL_TEST_DNS_HANG=1): needs a resolver that does not answer, `emulator -dns-server 10.255.255.1`. */
    @Test
    fun cancelAndCallTimeoutEndAHangingLookup() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("dnsHang") == "1")
        val control = thread(isDaemon = true) { runCatching { InetAddress.getByName("control.cyl.example") } }
        control.join(3000)
        assertTrue("the resolver answers, so this shows nothing", control.isAlive)
        val timed = client(CYLCurlEngine()).newBuilder().callTimeout(500, TimeUnit.MILLISECONDS).build()
        var started = System.nanoTime()
        try {
            timed.get("http://timeout.cyl.example/")
            fail("the call timeout did not fire")
        } catch (e: InterruptedIOException) {
            assertEquals("timeout", e.message)
        }
        assertTrue("took ${millisSince(started)} ms", millisSince(started) < 1500)
        val call = client(CYLCurlEngine()).newCall(CYLRequest.Builder().url("http://cancel.cyl.example/").build())
        var failure: Throwable? = null
        val worker = thread { failure = runCatching { call.execute() }.exceptionOrNull() }
        Thread.sleep(500) // the lookup is under way
        assertTrue("the call ended before cancel: $failure", worker.isAlive)
        started = System.nanoTime()
        call.cancel()
        worker.join(20_000)
        assertTrue("took ${millisSince(started)} ms", millisSince(started) < 1500)
        assertEquals("Canceled", failure?.message)
    }

    // Opt-in (CYL_TEST_SLOW=1, it takes two minutes): a handle idle for 118 s is closed, also when another one is
    // taken. Two handles are needed: with one, curl itself closes the old connection when the handle is used again.
    // The call to
    // `other` ends last, so its handle is taken first.
    @Test
    fun aHandleIdleForTwoMinutesIsClosed() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("slow") == "1")
        val address = InetAddress.getByName(LOOPBACK)
        ServerSocket(0, 8, address).use { watched ->
            ServerSocket(0, 8, address).use { other ->
                val closed = CountDownLatch(1)
                val received = CountDownLatch(1)
                val answer = CountDownLatch(1)
                thread {
                    runCatching {
                        watched.accept().use { answerAndWait(it, CountDownLatch(0), CountDownLatch(0), closed) }
                    }
                }
                thread {
                    runCatching {
                        while (true) {
                            val socket = other.accept()
                            thread {
                                runCatching { socket.use { answerAndWait(it, received, answer, CountDownLatch(1)) } }
                            }
                        }
                    }
                }
                val client = client(CYLCurlEngine())
                val otherUrl = "http://127.0.0.1:${other.localPort}/"
                var first = ""
                val call = thread { first = client.get(otherUrl).body.string() }
                assertTrue(received.await(5, TimeUnit.SECONDS))
                assertEquals("ok", client.get("http://127.0.0.1:${watched.localPort}/").body.string())
                answer.countDown()
                call.join(5_000)
                assertEquals("ok", first)
                assertTrue("closed too early", !closed.await(121, TimeUnit.SECONDS))
                assertEquals("ok", client.get(otherUrl).body.string())
                assertTrue("the idle connection was not closed", closed.await(5, TimeUnit.SECONDS))
            }
        }
    }

    /** Reads one request, answers it when [answer] allows, and counts [closed] down when the client closes. */
    private fun answerAndWait(socket: Socket, received: CountDownLatch, answer: CountDownLatch,
        closed: CountDownLatch) {
        socket.soTimeout = 180_000
        val input = DataInputStream(socket.getInputStream())
        while (!readHeadLine(input).isNullOrEmpty()) Unit
        received.countDown()
        check(answer.await(10, TimeUnit.SECONDS)) { "never allowed to answer" }
        socket.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".toByteArray())
        runCatching { while (input.read() != -1) Unit }
        closed.countDown()
    }

    @Test
    fun anUploadCutOnAReusedConnectionIsSentAgain() {
        ServerSocket(0, 8, InetAddress.getByName(LOOPBACK)).use { server ->
            val writer = thread {
                runCatching {
                    while (true) {
                        val socket = server.accept()
                        thread { runCatching { socket.use { cutSecondUpload(it) } } }
                    }
                }
            }
            val client = client(CYLCurlEngine())
            val url = "http://127.0.0.1:${server.localPort}/"
            assertEquals("0", client.get(url).body.string())
            val body = CYLRequestBody("text/plain", "x".repeat(4 shl 20).toByteArray())
            val upload = CYLRequest.Builder().url(url).post(body).build()
            // curl reports a send error only in some rounds, so there are many: 40 did not always reach one.
            repeat(200) { round ->
                assertEquals("round $round", (4 shl 20).toString(), client.newCall(upload).execute().body.string())
            }
            server.close()
            writer.join(5_000)
        }
    }

    /** One line of a request head without its CR LF, or null at the end of the stream. */
    private fun readHeadLine(input: DataInputStream): String? {
        val line = StringBuilder()
        while (true) {
            val byte = input.read()
            if (byte < 0) return null
            if (byte == '\n'.code) return line.toString().trimEnd('\r')
            line.append(byte.toChar())
        }
    }

    /** Answers each request with the length of its body; each connection is reset at its second request. */
    private fun cutSecondUpload(socket: Socket) {
        socket.soTimeout = 10_000
        val input = DataInputStream(socket.getInputStream().buffered())
        var number = 0
        while (true) {
            var length = 0
            while (true) {
                val line = readHeadLine(input) ?: return
                if (line.isEmpty()) break
                if (line.startsWith("Content-Length:", ignoreCase = true)) length =
                    line.substringAfter(':').trim().toInt()
            }
            if (++number == 2) {
                socket.setSoLinger(true, 0) // close sends a reset, with the body still on its way
                return
            }
            input.readFully(ByteArray(length))
            val answer = length.toString()
            socket.getOutputStream().write(
                "HTTP/1.1 200 OK\r\nContent-Length: ${answer.length}\r\n\r\n$answer".toByteArray())
        }
    }

    @Test
    fun aGzipAnswerWithoutItsEndFails() {
        val whole = Buffer().also { sink -> GzipSink(sink).buffer().use {
            it.writeUtf8("x".repeat(1000))
        } }.readByteArray()
        val cut = Buffer().write(whole, 0, whole.size - 8) // without the CRC and length trailer
        answering { MockResponse.Builder().addHeader("Content-Encoding", "gzip").body(cut.clone()).build() }.use {
            try {
                val text = client(CYLCurlEngine()).get("http://127.0.0.1:${it.port}/").body.string()
                fail("a cut gzip answer gave ${text.length} characters")
            } catch (e: IOException) {
                assertTrue(e.message, e.message.orEmpty().startsWith(CURL_ERROR))
            }
        }
    }

    @Test
    fun aGoawayWithAnErrorFailsTheRequest() {
        val certificate = certificate()
        val context = HandshakeCertificates.Builder().heldCertificate(certificate).build().sslContext()
        (context.serverSocketFactory.createServerSocket(0, 8,
            InetAddress.getByName(LOOPBACK)) as SSLServerSocket).use { server ->
            server.soTimeout = 10_000
            val connections = AtomicInteger()
            val writer = thread {
                runCatching {
                    while (true) {
                        val socket = server.accept() as SSLSocket
                        connections.incrementAndGet()
                        // On each socket: Android does not pass the protocols of the server socket on to it.
                        socket.sslParameters = socket.sslParameters.apply { applicationProtocols = arrayOf("h2") }
                        thread { runCatching { socket.use(::goaway) } }
                    }
                }
            }
            val client = client(CYLCurlEngine(pem(certificate), readTimeoutMillis = 3000))
            val error = runCatching { client.get("https://localhost:${server.localPort}/") }.exceptionOrNull()
            assertTrue("got ${error?.message}", error?.message.orEmpty().startsWith("curl error 92"))
            assertEquals("the request was sent again", 1, connections.get())
            server.close()
            writer.join(5_000)
        }
    }

    /** Reads up to the first HEADERS frame and answers with GOAWAY (last stream 0, INTERNAL_ERROR). */
    private fun goaway(socket: SSLSocket) {
        socket.soTimeout = 10_000
        val input = DataInputStream(socket.inputStream)
        val out = socket.outputStream
        input.readFully(ByteArray(24)) // the client's preface
        out.write(byteArrayOf(0, 0, 0, 4, 0, 0, 0, 0, 0)) // SETTINGS
        while (true) {
            val head = ByteArray(9).also(input::readFully)
            val size = (head[0].toInt() and 0xff shl 16) or (head[1].toInt() and 0xff shl 8) or (
                head[2].toInt() and 0xff)
            input.readFully(ByteArray(size))
            if (head[3].toInt() == 1) break
        }
        out.write(byteArrayOf(0, 0, 8, 7, 0, 0, 0, 0, 0) + byteArrayOf(0, 0, 0, 0, 0, 0, 0, 2))
        out.flush()
        while (input.read() >= 0) Unit // until the client closes
    }

    private fun threads() = File("/proc/self/task").list().orEmpty().size

    /** 100 calls to [url] that each fail with curl error [code] must not leave a thread each behind. */
    private fun assertNoThreadsLeft(url: String, code: Int) {
        // Lookups must be answered: with the silent resolver of CYL_TEST_DNS_HANG=1 they end in curl error 28.
        assumeTrue(InstrumentationRegistry.getArguments().getString("dnsHang") != "1")
        val client = client(CYLCurlEngine())
        val before = threads()
        repeat(100) {
            try {
                client.get(url)
                fail("$url answered")
            } catch (e: IOException) {
                assertTrue(e.message, e.message.orEmpty().startsWith("curl error $code"))
            }
        }
        val after = threads()
        assertTrue("$before threads before, $after after", after - before < 20)
    }

    @Test
    fun refusedCallsLeaveNoThreads() {
        val port = ServerSocket(0, 1, InetAddress.getByName(LOOPBACK)).use { it.localPort }
        // curl answers "localhost" itself; this name it resolves on a thread.
        assertNoThreadsLeft("http://ip6-localhost:$port/", 7)
    }

    @Test
    fun failedLookupsLeaveNoThreads() = assertNoThreadsLeft("https://nowhere.cyl.invalid/", 6)

    /**
     * An HTTP/2 server whose connections each answer their first request and give [later] to every further one.
     * The second call shows the reuse (it fails), the third succeeds on a new connection.
     */
    private fun failsOnceOnHttp2(later: MockResponse, failure: String, cancel: Boolean = false) {
        val certificate = certificate()
        val server = MockWebServer().apply {
            dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest) = if (request.exchangeIndex == 0) body("ok") else later
            }
            useHttps(HandshakeCertificates.Builder().heldCertificate(certificate).build().sslSocketFactory())
            start(InetAddress.getByName(LOOPBACK), 0)
        }
        server.use {
            val client = client(CYLCurlEngine(pem(certificate), readTimeoutMillis = 1000))
            val request = CYLRequest.Builder().url("https://localhost:${it.port}/").build()
            val first = client.newCall(request).execute()
            assertEquals("h2", first.protocol)
            assertEquals("ok", first.body.string())
            val call = client.newCall(request)
            val canceler = if (cancel) thread { Thread.sleep(300); call.cancel() } else null
            val error = runCatching { call.execute() }.exceptionOrNull()
            canceler?.join()
            assertTrue("got ${error?.message}", error?.message.orEmpty().startsWith(failure))
            assertEquals("ok", client.newCall(request).execute().body.string())
        }
    }

    private fun silent() = MockResponse.Builder().headersDelay(5, TimeUnit.SECONDS).body("late").build()

    @Test
    fun aCallAfterASilentHttp2ConnectionSucceeds() = failsOnceOnHttp2(silent(), CURL_ERROR_TIMEOUT)

    @Test
    fun aCallAfterACanceledCallOnASilentHttp2ConnectionSucceeds() =
        failsOnceOnHttp2(silent(), "Canceled", cancel = true)

    @Test
    fun aCallAfterAResetHttp2StreamSucceeds() = failsOnceOnHttp2(
        // While the body is written: over HTTP/2 the server takes the two "start" effects from Dispatcher.peek() only.
        MockResponse.Builder().body("cut").onResponseBody(SocketEffect.CloseStream(2)).build(), // 2: INTERNAL_ERROR
        "curl error 92",
    )

    @Test
    fun theReadTimeoutStopsWhileADeadConnectionIsReplaced() {
        val certificate = certificate()
        val factory = HandshakeCertificates.Builder().heldCertificate(certificate).build().sslSocketFactory()
        silentServer().use { server ->
            fun tls(socket: Socket) = (factory.createSocket(socket, "localhost", socket.port, true) as SSLSocket)
                .apply { useClientMode = false }
            fun readRequest(socket: Socket) {
                val input = socket.getInputStream()
                var end = 0
                while (end < 4) {
                    val byte = input.read()
                    if (byte < 0) throw IOException("closed")
                    end = if (byte.toChar() == "\r\n\r\n"[end]) end + 1 else if (byte == '\r'.code) 1 else 0
                }
            }
            fun answer(socket: Socket) = socket.getOutputStream().run {
                write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".toByteArray())
                flush()
            }
            val writer = thread {
                runCatching {
                    server.accept().use { plain ->
                        plain.soTimeout = 10_000
                        val first = tls(plain)
                        readRequest(first)
                        answer(first)
                        readRequest(first) // the second request arrives on it, and the connection dies
                    }
                    server.accept().use { plain ->
                        plain.soTimeout = 10_000
                        Thread.sleep(1_500) // longer than the read timeout, before the TLS handshake
                        val second = tls(plain)
                        readRequest(second)
                        answer(second)
                    }
                }
            }
            val client = client(CYLCurlEngine(pem(certificate), readTimeoutMillis = 1000))
            val url = "https://localhost:${server.localPort}/"
            assertEquals("ok", client.get(url).body.string())
            assertEquals("ok", client.get(url).body.string())
            writer.join(5_000)
        }
    }

    @Test
    fun rawBytesInARedirectEndAsAnIOException() = stallingServer(
        "HTTP/1.1 302 Found\r\nLocation: http://\u00f0\u009f\u0098\u0080.test/\r\nContent-Length: 0\r\n\r\n",
    ) { port ->
        try {
            client(CYLCurlEngine()).get("http://127.0.0.1:$port/")
            fail("the redirect host does not exist")
        } catch (e: IOException) {
            assertTrue(e.message, e.message.orEmpty().startsWith(CURL_ERROR))
            assertTrue(e.message, e.message.orEmpty().all { it.code < 128 })
        }
    }

    @Test
    fun aBackslashInTheAuthorityIsRefused() {
        for (url in listOf(
            "http://trusted.test\\@127.0.0.1:1/", "http:///trusted.test\\@127.0.0.1:1/",
                "http://127.0.0.1:1\u0000@trusted.test:1/",
        )) {
            try {
                client(CYLCurlEngine()).get(url)
                fail("curl got a URL it reads differently")
            } catch (e: IllegalArgumentException) {
                assertNotEquals(-1, e.message.orEmpty().indexOf("invalid host"))
            }
        }
    }

    /** A body larger than the Java heap must end as OutOfMemoryError, not as an aborted process. */
    @Test
    fun aBodyLargerThanTheHeapThrows() {
        val size = Runtime.getRuntime().maxMemory() + 16 * 1024 * 1024
        ServerSocket(0, 1, InetAddress.getByName(LOOPBACK)).use { server ->
            server.soTimeout = 10_000
            val writer = thread {
                runCatching {
                    server.accept().use { socket ->
                        socket.soTimeout = 10_000
                        socket.getInputStream().read(ByteArray(4096))
                        val out = socket.getOutputStream()
                        out.write("HTTP/1.1 200 OK\r\nContent-Length: $size\r\nConnection: close\r\n\r\n".toByteArray())
                        val chunk = ByteArray(64 * 1024)
                        var left = size
                        while (left > 0) {
                            val count = minOf(left, chunk.size.toLong()).toInt()
                            out.write(chunk, 0, count)
                            left -= count
                        }
                    }
                }
            }
            try {
                client(CYLCurlEngine()).get("http://127.0.0.1:${server.localPort}/")
                fail("a body of $size bytes fitted into the heap")
            } catch (e: OutOfMemoryError) {
                // expected
            }
            writer.join(30_000)
        }
    }

    @Test
    fun http3FallsBackToHttp2() {
        val certificate = certificate()
        https(certificate, answering { body("ok") }).use { server ->
            val client = client(CYLCurlEngine(pem(certificate), http3 = true))
            repeat(2) {
                val response = client.get("https://localhost:${server.port}/")
                assertEquals("h2", response.protocol)
                assertEquals("ok", response.body.string())
            }
        }
    }

    @Test
    fun concurrentCallsGetTheirOwnAnswers() {
        val certificate = certificate()
        https(certificate, answering { body(it.url.encodedPath) }).use { server ->
            val client = client(CYLCurlEngine(pem(certificate)))
            val pool = Executors.newFixedThreadPool(16)
            try {
                val answers = (0 until 64).map { i ->
                    pool.submit<String> { client.get("https://localhost:${server.port}/$i").body.string() }
                }
                answers.forEachIndexed { i, answer -> assertEquals("/$i", answer.get(60, TimeUnit.SECONDS)) }
            } finally {
                pool.shutdownNow()
            }
        }
    }
}
