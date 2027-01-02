package com.chenyilong.cylnetworking

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * The same cases for every engine against `scripts/verify-ios/server.py`; run.sh copies this file into each module.
 * [CN] 三个引擎共用的模拟器用例，由 run.sh 复制到各模块。
 */
object EngineVerifyCases {
    /** The name the device tests map to their server; make-cert.sh puts it in the certificate. */
    const val TEST_HOST = "api.cyl.test"

    private const val HTTP_OK = 200
    private const val HTTP_FOUND = 302
    private const val HTTP_NOT_FOUND = 404
    private const val CALL_TIMEOUT_MS = 300L
    private const val CANCEL_DEADLINE_MS = 4_000L
    private const val WORKER_JOIN_TIMEOUT_MS = 10_000L

    fun run(engine: CYLNetworkEngine, base: String) {
        val client = CYLHttpClient.Builder().engine(engine).build()
        fun get(path: String, c: CYLHttpClient = client) = c.newCall(CYLRequest.Builder().url(base + path).build())

        val plain = get("/close").execute()
        assertEquals(engine.name, plain.engine)
        assertEquals("A:0", plain.body.string())

        val followed = get("/redirect").execute()
        assertEquals(HTTP_OK, followed.code)
        assertTrue(followed.url, followed.url.endsWith("/after-redirect-close"))

        val notFollowed = get("/redirect", client.newBuilder().followRedirects(false).build()).execute()
        assertEquals(HTTP_FOUND, notFollowed.code)
        assertEquals("/after-redirect-close", notFollowed.header("Location"))

        // A 307 keeps the method: /method answers with the one the server received.
        val put = CYLRequest.Builder().url("$base/goto307?url=/method").put(
            CYLRequestBody(null, "abc".toByteArray())).build()
        assertEquals("PUT", client.newCall(put).execute().body.string())

        val gzip = get("/gzip").execute()
        assertEquals("hello gzip", gzip.body.string())
        assertNull(gzip.header("Content-Encoding"))

        val missing = get("/status404").execute()
        assertEquals(HTTP_NOT_FOUND, missing.code)
        assertFalse(missing.isSuccessful)

        // cancel() right after the call starts: it may run before or after the engine's exchange exists.
        val slow = get("/slow-cancel")
        var failure: Throwable? = null
        val started = System.nanoTime()
        val worker = thread { failure = runCatching { slow.execute() }.exceptionOrNull() }
        slow.cancel()
        worker.join(WORKER_JOIN_TIMEOUT_MS)
        assertFalse("the call is still running after cancel", worker.isAlive)
        assertTrue(
            "cancel did not stop the call",
            TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started) < CANCEL_DEADLINE_MS
        )
        assertTrue("expected an IOException, got $failure", failure is IOException)
        assertEquals("Canceled", failure?.message)

        try {
            get(
                "/slow-timeout",
                client.newBuilder().callTimeout(CALL_TIMEOUT_MS, TimeUnit.MILLISECONDS).build()
            ).execute()
            fail("callTimeout did not stop the call")
        } catch (e: InterruptedIOException) {
            assertEquals("timeout", e.message)
        }
    }
}
