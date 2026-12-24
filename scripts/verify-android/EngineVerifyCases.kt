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
    fun run(engine: CYLNetworkEngine, base: String) {
        val client = CYLHttpClient.Builder().engine(engine).build()
        fun get(path: String, c: CYLHttpClient = client) = c.newCall(CYLRequest.Builder().url(base + path).build())

        val plain = get("/close").execute()
        assertEquals(engine.name, plain.engine)
        assertEquals("A:0", plain.body.string())

        val followed = get("/redirect").execute()
        assertEquals(200, followed.code)
        assertTrue(followed.url, followed.url.endsWith("/after-redirect-close"))

        val notFollowed = get("/redirect", client.newBuilder().followRedirects(false).build()).execute()
        assertEquals(302, notFollowed.code)
        assertEquals("/after-redirect-close", notFollowed.header("Location"))

        // A 307 keeps the method: /method answers with the one the server received.
        val put = CYLRequest.Builder().url("$base/goto307?url=/method").put(CYLRequestBody(null, "abc".toByteArray())).build()
        assertEquals("PUT", client.newCall(put).execute().body.string())

        val gzip = get("/gzip").execute()
        assertEquals("hello gzip", gzip.body.string())
        assertNull(gzip.header("Content-Encoding"))

        // A header line with an invalid name is skipped by every engine (the timeout ends a call that never completes).
        val odd = get("/bad-header", client.newBuilder().callTimeout(10, TimeUnit.SECONDS).build()).execute()
        assertEquals("1", odd.header("X-A"))

        val missing = get("/status404").execute()
        assertEquals(404, missing.code)
        assertFalse(missing.isSuccessful)

        // cancel() right after the call starts: it may run before or after the engine's exchange exists.
        val slow = get("/slow-cancel")
        var failure: Throwable? = null
        val started = System.nanoTime()
        val worker = thread { failure = runCatching { slow.execute() }.exceptionOrNull() }
        slow.cancel()
        worker.join(10_000)
        assertFalse("the call is still running after cancel", worker.isAlive)
        assertTrue("cancel did not stop the call", TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started) < 4_000)
        assertTrue("expected an IOException, got $failure", failure is IOException)
        assertEquals("Canceled", failure?.message)

        try {
            get("/slow-timeout", client.newBuilder().callTimeout(300, TimeUnit.MILLISECONDS).build()).execute()
            fail("callTimeout did not stop the call")
        } catch (e: InterruptedIOException) {
            assertEquals("timeout", e.message)
        }
    }
}
