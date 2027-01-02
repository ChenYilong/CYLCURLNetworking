package com.chenyilong.cylcronet

import android.content.Context
import org.chromium.net.CronetEngine
import org.chromium.net.CronetException
import org.chromium.net.ExperimentalCronetEngine
import org.chromium.net.UploadDataProviders
import org.chromium.net.UrlRequest
import org.chromium.net.UrlResponseInfo
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/** How much of a response body Cronet is asked for at a time. */
private const val READ_BUFFER_BYTES = 32 * 1024

/** Engine options. The same fields exist on every platform wrapper (iOS, Flutter, React Native, HarmonyOS). */
data class CYLCronetOptions(
    val enableQuic: Boolean = true,
    val enableHttp2: Boolean = true,
    val enableBrotli: Boolean = true,
    val userAgent: String? = null,
    /**
     * Host name to IP address, for example from HTTPDNS. TLS still uses the host name for SNI and certificate checks.
     */
    val hostMappings: Map<String, String> = emptyMap(),
)

/** A finished response. `headers` keeps every value of a repeated header. */
class CYLCronetResponse(
    val url: String,
    val status: Int,
    val headers: Map<String, List<String>>,
    val body: ByteArray,
)

/**
 * A small wrapper around Cronet (Chromium's network stack) with IP direct connection.
 *
 * Android's Cronet has no call to change the host mapping of a running engine. [setHostMappings] therefore builds a
 * new engine with the new mapping: requests already running finish on the old engine, new ones use the new one, and
 * the new engine starts without the old one's open connections.
 */
object CYLCronet {
    private val callbackExecutor: Executor = Executors.newCachedThreadPool()
    private var context: Context? = null
    private var options = CYLCronetOptions()

    @Volatile
    private var engine: ExperimentalCronetEngine? = null

    /** Builds the engine. Call once, for example in `Application.onCreate`. */
    @JvmStatic
    @Synchronized
    fun start(context: Context, options: CYLCronetOptions = CYLCronetOptions()) {
        this.context = context.applicationContext
        this.options = options
        replaceEngine()
    }

    /**
     * Replaces the host-to-IP mapping (for example when HTTPDNS answers). Builds a new engine; see the class comment.
     */
    @JvmStatic
    @Synchronized
    fun setHostMappings(hostMappings: Map<String, String>) {
        options = options.copy(hostMappings = hostMappings)
        if (context != null) replaceEngine()
    }

    /** The Cronet engine, for callers that need Cronet's own API (for example `openConnection`). */
    @JvmStatic
    fun engine(): CronetEngine = engine ?: error("CYLCronet.start(context) has not been called")

    /**
     * Sends one request. [callback] runs on a background thread with either a response or an error.
     * Redirects are followed. A body without a `Content-Type` header is sent as `application/octet-stream`.
     */
    @JvmStatic
    @JvmOverloads
    fun request(
        url: String,
        method: String = "GET",
        headers: Map<String, String> = emptyMap(),
        body: ByteArray? = null,
        callback: (CYLCronetResponse?, Throwable?) -> Unit,
    ): UrlRequest {
        val collector = Collector(callback)
        val builder = (engine ?: error("CYLCronet.start(context) has not been called"))
            .newUrlRequestBuilder(url, collector, callbackExecutor)
            .setHttpMethod(method)
        headers.forEach { (name, value) -> builder.addHeader(name, value) }
        if (body != null) {
            if (headers.keys.none { it.equals("Content-Type", ignoreCase = true) }) {
                builder.addHeader("Content-Type", "application/octet-stream")
            }
            builder.setUploadDataProvider(UploadDataProviders.create(body), callbackExecutor)
        }
        return builder.build().also { it.start() }
    }

    private fun replaceEngine() {
        val context = context ?: return
        // Not chained: some setters (enableBrotli) return the base CronetEngine.Builder.
        val builder = ExperimentalCronetEngine.Builder(context)
        builder.enableQuic(options.enableQuic)
        builder.enableHttp2(options.enableHttp2)
        builder.enableBrotli(options.enableBrotli)
        options.userAgent?.let { builder.setUserAgent(it) }
        experimentalOptions(options.hostMappings)?.let { builder.setExperimentalOptions(it) }
        val old = engine
        engine = builder.build()
        // shutdown() throws while requests are running on the old engine; it is then left to finish them.
        try {
            old?.shutdown()
        } catch (_: IllegalStateException) {
            // Expected while requests are running, see above.
        }
    }

    /** `MAP host ip, MAP host ip` in Chromium's host mapping rule syntax. */
    internal fun hostResolverRules(hostMappings: Map<String, String>): String =
        hostMappings.entries.sortedBy { it.key }.joinToString(", ") { (host, ip) ->
            require(host.isNotEmpty() && host.all { it.isLetterOrDigit() || it in ".-*" }) { "invalid host: $host" }
            require(ip.isNotEmpty() && ip.all { it.isLetterOrDigit() || it in ".:[]" }) { "invalid IP address: $ip" }
            // An IPv6 literal must be in brackets in a mapping rule.
            val target = if (':' in ip && !ip.startsWith("[")) "[$ip]" else ip
            "MAP $host $target"
        }

    /**
     * The JSON for `setExperimentalOptions`, or null when there is no mapping.
     * Built by hand: the characters are checked above.
     */
    internal fun experimentalOptions(hostMappings: Map<String, String>): String? {
        if (hostMappings.isEmpty()) return null
        return "{\"HostResolverRules\":{\"host_resolver_rules\":\"${hostResolverRules(hostMappings)}\"}}"
    }

    private class Collector(
        private val callback: (CYLCronetResponse?, Throwable?) -> Unit,
    ) : UrlRequest.Callback() {
        private val bytes = ByteArrayOutputStream()

        override fun onRedirectReceived(request: UrlRequest, info: UrlResponseInfo, newLocationUrl: String) {
            request.followRedirect()
        }

        override fun onResponseStarted(request: UrlRequest, info: UrlResponseInfo) {
            request.read(ByteBuffer.allocateDirect(READ_BUFFER_BYTES))
        }

        override fun onReadCompleted(request: UrlRequest, info: UrlResponseInfo, byteBuffer: ByteBuffer) {
            byteBuffer.flip()
            val chunk = ByteArray(byteBuffer.remaining())
            byteBuffer.get(chunk)
            bytes.write(chunk)
            byteBuffer.clear()
            request.read(byteBuffer)
        }

        override fun onSucceeded(request: UrlRequest, info: UrlResponseInfo) {
            callback(CYLCronetResponse(info.url, info.httpStatusCode, info.allHeaders, bytes.toByteArray()), null)
        }

        override fun onFailed(request: UrlRequest, info: UrlResponseInfo?, error: CronetException) {
            callback(null, error)
        }

        override fun onCanceled(request: UrlRequest, info: UrlResponseInfo?) {
            callback(null, IllegalStateException("canceled"))
        }
    }
}
