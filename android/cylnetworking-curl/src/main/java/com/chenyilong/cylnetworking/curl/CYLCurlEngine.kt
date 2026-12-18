package com.chenyilong.cylnetworking.curl

import android.util.Base64
import com.chenyilong.cylnetworking.CYLEngineOptions
import com.chenyilong.cylnetworking.CYLExchange
import com.chenyilong.cylnetworking.CYLHeaders
import com.chenyilong.cylnetworking.CYLNetworkEngine
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLResponse
import com.chenyilong.cylnetworking.CYLResponseBody
import java.io.IOException
import java.security.KeyStore
import java.security.cert.Certificate

/**
 * [EN] The libcurl engine: curl 8.17.0 with OpenSSL 3.5 and nghttp2 (HTTP/1.1, HTTP/2), built by
 * `scripts/build-libcurl-android.sh`. The same curl and nghttp2 as the iOS engine. Bodies are decoded (gzip, deflate).
 * [CN] libcurl 引擎：curl 8.17.0 + OpenSSL 3.5 + nghttp2，与 iOS 使用同一版本 curl。
 *
 * @param caCertificatesPem the CA certificates to trust, in PEM. Null (default): Android's system CAs, read once from
 * `AndroidCAStore`. User-added CAs and the app's network security config do not apply to libcurl.
 */
class CYLCurlEngine @JvmOverloads constructor(
    private val caCertificatesPem: ByteArray? = null,
) : CYLNetworkEngine {
    override val name = "libcurl"

    private val caBundle: ByteArray by lazy { caCertificatesPem ?: systemCaPem() }

    override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange = Exchange(request, options)

    private inner class Exchange(private val request: CYLRequest, private val options: CYLEngineOptions) : CYLExchange {
        private val lock = Any()
        private var handle = 0L
        private var canceled = false

        override fun execute(): CYLResponse {
            // A redirect can lead from http to https, so a client that follows redirects always has the CA.
            // If the CA store cannot be read, a plain http request still works; only a redirect to https then fails.
            val https = request.url.startsWith("https", ignoreCase = true)
            val ca = when {
                https -> caBundle
                options.followRedirects -> runCatching { caBundle }.getOrNull()
                else -> null
            }
            val handle = synchronized(lock) {
                if (canceled) throw IOException("Canceled")
                CYLCurlNative.create().also {
                    handle = it
                    CYLCurlNative.configure(it, options.connectTimeoutMillis, options.followRedirects, ca)
                }
            }
            val result = try {
                CYLCurlNative.perform(handle, request.url, request.method, curlHeaderLines(request), request.body?.bytes)
            } finally {
                synchronized(lock) {
                    CYLCurlNative.destroy(handle)
                    this.handle = 0L
                }
            }
            val (message, headers) = parseHeaders(result[2] as ByteArray)
            return CYLResponse(
                request = request,
                code = result[0] as Int,
                message = message,
                headers = headers,
                body = CYLResponseBody(headers["Content-Type"], result[3] as ByteArray),
                url = result[1] as String,
                protocol = protocolName(result[4] as Int),
                engine = name,
            )
        }

        override fun cancel() = synchronized(lock) {
            canceled = true
            if (handle != 0L) CYLCurlNative.cancel(handle)
        }
    }

    internal companion object {
        /**
         * `Name: value` lines for `CURLOPT_HTTPHEADER`. A request without `Content-Type` sends none (curl would add a
         * form type to a body), and `Expect: 100-continue` is turned off, as in OkHttp.
         */
        fun curlHeaderLines(request: CYLRequest): Array<String> {
            val lines = request.headers.map { (name, value) -> if (value.isEmpty()) "$name;" else "$name: $value" }
            val removed = listOfNotNull(
                "Content-Type:".takeIf { request.body != null && request.headers["Content-Type"] == null },
                "Expect:".takeIf { request.headers["Expect"] == null },
            )
            return (lines + removed).toTypedArray()
        }

        /**
         * The status message and headers of the last response in curl's raw header lines (redirects and 1xx responses
         * come before it). The body is already decoded, so `Content-Encoding` and `Content-Length` are dropped, as
         * OkHttp does.
         */
        fun parseHeaders(raw: ByteArray): Pair<String, CYLHeaders> {
            var message = ""
            var builder = CYLHeaders.Builder()
            for (line in String(raw, Charsets.ISO_8859_1).split("\r\n", "\n")) {
                when {
                    line.startsWith("HTTP/") -> {
                        message = line.split(' ', limit = 3).getOrElse(2) { "" }
                        builder = CYLHeaders.Builder()
                    }
                    ':' in line && !line[0].isWhitespace() ->
                        builder.add(line.substringBefore(':').trim(), line.substringAfter(':').trim())
                }
            }
            val headers = builder.build()
            if (headers["Content-Encoding"] == null) return message to headers
            return message to headers.newBuilder().removeAll("Content-Encoding").removeAll("Content-Length").build()
        }

        /** `CURL_HTTP_VERSION_*` from `CURLINFO_HTTP_VERSION`. */
        fun protocolName(version: Int): String = when (version) {
            1 -> "http/1.0"
            2 -> "http/1.1"
            3 -> "h2"
            30 -> "h3"
            else -> ""
        }

        /** Android's system CAs (not user-added ones) as one PEM file. */
        private fun systemCaPem(): ByteArray {
            val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
            val certificates = store.aliases().toList().filter { it.startsWith("system:") }.mapNotNull { store.getCertificate(it) }
            check(certificates.isNotEmpty()) { "AndroidCAStore has no system certificates" }
            return pem(certificates)
        }

        private fun pem(certificates: List<Certificate>): ByteArray = certificates.joinToString("") {
            val base64 = Base64.encodeToString(it.encoded, Base64.NO_WRAP).chunked(64).joinToString("\n")
            "-----BEGIN CERTIFICATE-----\n$base64\n-----END CERTIFICATE-----\n"
        }.toByteArray(Charsets.US_ASCII)
    }
}

/** The JNI functions in `cyl_curl_jni.c`. */
internal object CYLCurlNative {
    init {
        System.loadLibrary("cylcurljni")
    }

    @JvmStatic external fun create(): Long

    @JvmStatic external fun cancel(handle: Long)

    @JvmStatic external fun destroy(handle: Long)

    /** curl's version line, for example `libcurl/8.17.0 OpenSSL/3.5.9 zlib/1.3 nghttp2/1.68.0`. */
    @JvmStatic external fun version(): String

    /** The options of the handle's request; call before [perform]. */
    @JvmStatic external fun configure(handle: Long, connectTimeoutMillis: Long, followRedirects: Boolean, caPem: ByteArray?)

    @JvmStatic external fun perform(
        handle: Long, url: String, method: String, headers: Array<String>, body: ByteArray?,
    ): Array<Any?>
}
