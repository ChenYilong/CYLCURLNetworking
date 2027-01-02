package com.chenyilong.cylnetworking.curl

import android.util.Base64
import com.chenyilong.cylnetworking.CYLEngineOptions
import com.chenyilong.cylnetworking.CYLExchange
import com.chenyilong.cylnetworking.CYLHeaders
import com.chenyilong.cylnetworking.CYLNetworkEngine
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLResponse
import com.chenyilong.cylnetworking.CYLResponseBody
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.io.IOException
import java.security.KeyStore
import java.security.cert.Certificate

// Positions in the array that CYLCurlNative.perform returns.
private const val RESULT_CODE = 0
private const val RESULT_URL = 1
private const val RESULT_HEADERS = 2
private const val RESULT_BODY = 3
private const val RESULT_PROTOCOL = 4

// libcurl's numbers for the two HTTP versions whose values do not follow from their names.
private const val CURL_HTTP_VERSION_2 = 3
private const val CURL_HTTP_VERSION_3 = 30

private const val PEM_LINE_LENGTH = 64

// Byte and character values of the percent-encoding in encodeUrl and of the ASCII check in asciiHost.
private const val BYTE_MASK = 0xff
private const val ASCII_DEL = 127
private const val ASCII_LIMIT = 128
private const val NIBBLE_BITS = 4
private const val NIBBLE_MASK = 15

/**
 * [EN] The libcurl engine: curl 8.24.0 with OpenSSL 3.5 and nghttp2 (HTTP/1.1, HTTP/2), built by
 * `scripts/build-libcurl-android.sh`. Bodies are decoded (gzip, deflate).
 * [CN] libcurl 引擎：curl 8.24.0 + OpenSSL 3.5 + nghttp2。
 *
 * @param caCertificatesPem the CA certificates to trust, in PEM. Null (default): Android's system CAs, read once from
 * `AndroidCAStore`. User-added CAs and the app's network security config do not apply to libcurl.
 * @param hostMappings HTTPDNS: host name to IP address (IPv4 or IPv6), for every port and for redirects. The host
 * name is still sent as `Host`, as SNI and checked against the certificate. A host not in the map uses system DNS.
 * [CN] HTTPDNS：域名到 IP 的映射，对所有端口和重定向生效；Host、SNI 与证书校验仍使用原域名。
 * @param http3 try HTTP/3 first and fall back to HTTP/2 or 1.1 (default false: HTTP/2 over TCP). Needs a libcurl built
 * with HTTP/3 (`HTTP3=1` in `scripts/build-libcurl-android.sh`); with another one it is ignored.
 * @param readTimeoutMillis once connected, a transfer that sends and receives nothing for this long fails with
 * `curl error 28`; default 60000, 0 means no limit. Connecting is bounded by the client's connect timeout.
 * [CN] 读超时：连接建立后这么久没有收发任何字节即失败；默认 60000，0 表示不限。建立连接由连接超时限制。
 * @throws IllegalArgumentException if `readTimeoutMillis` is negative, or a host is empty or has `:` or white space, or
 * an address is empty or has white space, brackets or a `%` zone (a zone-scoped IPv6 address is not supported).
 */
class CYLCurlEngine @JvmOverloads constructor(
    private val caCertificatesPem: ByteArray? = null,
    hostMappings: Map<String, String> = emptyMap(),
    private val http3: Boolean = false,
    private val readTimeoutMillis: Long = 60_000,
) : CYLNetworkEngine {
    init {
        require(readTimeoutMillis >= 0) { "timeout < 0" }
    }

    override val name = "libcurl"

    private val connectTo: Array<String>? = connectToLines(hostMappings)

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
                    if (it == 0L) throw IOException("out of memory")
                    handle = it
                    var configured = false
                    try {
                        CYLCurlNative.setReadTimeout(it, readTimeoutMillis)
                        CYLCurlNative.configure(
                            it,
                            options.connectTimeoutMillis,
                            CYLCurlNative.flags(options.followRedirects, http3),
                            ca,
                            connectTo,
                        )
                        configured = true
                    } finally {
                        if (!configured) {
                            // configure failed: the handle is not returned, so free it here instead of leaking it
                            CYLCurlNative.destroy(it)
                            handle = 0L
                        }
                    }
                }
            }
            val result = try {
                CYLCurlNative.perform(
                    handle, encodeUrl(request.url), request.method, curlHeaderLines(request), request.body?.bytes,
                )
            } finally {
                synchronized(lock) {
                    CYLCurlNative.destroy(handle)
                    this.handle = 0L
                }
            }
            val (message, headers) = parseHeaders(result[RESULT_HEADERS] as ByteArray)
            return CYLResponse(
                request = request,
                code = result[RESULT_CODE] as Int,
                message = message,
                headers = headers,
                body = CYLResponseBody(headers["Content-Type"], result[RESULT_BODY] as ByteArray),
                url = result[RESULT_URL] as String,
                protocol = protocolName(result[RESULT_PROTOCOL] as Int),
                engine = name,
            )
        }

        override fun cancel() = synchronized(lock) {
            canceled = true
            if (handle != 0L) CYLCurlNative.cancel(handle)
        }
    }

    internal companion object {
        /** `CURLOPT_CONNECT_TO` lines `host::address:` (any port, same port); null when there is no mapping. */
        fun connectToLines(hostMappings: Map<String, String>): Array<String>? {
            if (hostMappings.isEmpty()) return null
            return hostMappings.map { (host, address) ->
                require(host.isNotEmpty() && host.none { it == ':' || it.isWhitespace() }) { "invalid host: $host" }
                require(address.isNotEmpty() && address.none { it.isWhitespace() || it in "[]%" }) {
                    "invalid address: $address"
                }
                // A ':' means an IPv6 address; "1.2.3.4:8443" would become "[1.2.3.4:8443]" and fail only at
                // request time.
                require(
                    ':' !in address ||
                        (address.count { it == ':' } >= 2 && address.all { it in "0123456789abcdefABCDEF:." }),
                ) {
                    "invalid IPv6 address: $address"
                }
                val target = if (':' in address) "[$address]" else address
                // curl gets the URL's host in punycode (encodeUrl), so the mapping needs the same form.
                "${asciiHost(host).lowercase()}::$target:"
            }.toTypedArray()
        }

        /**
         * The URL as curl needs it: a space, a non-ASCII character or another character a URL cannot hold becomes its
         * UTF-8 percent escapes (OkHttp does the same); an existing `%XX` and the URL's own delimiters stay, and a
         * non-ASCII host becomes punycode.
         */
        fun encodeUrl(url: String): String {
            val schemeEnd = url.indexOf("://") + "://".length
            val authorityEnd =
                url.indexOfAny(charArrayOf('/', '?', '#'), schemeEnd).let { if (it < 0) url.length else it }
            val authority = url.substring(schemeEnd, authorityEnd)
            // OkHttp ends the authority at a backslash, curl does not: the two would connect to different hosts.
            // A space or control character has no place there either: a NUL can end the URL for one reader and not
            // another.
            require(authority.none { it == '\\' || it <= ' ' || it == '\u007f' }) { "invalid host: $authority" }
            val at = authority.lastIndexOf('@')
            val hostPort = authority.substring(at + 1)
            val portAt = hostPort.lastIndexOf(':').takeIf { it > hostPort.lastIndexOf(']') } ?: -1
            val host = if (portAt >= 0) hostPort.substring(0, portAt) else hostPort
            // Without this, curl takes the host of "http:///name" from the path, past the check above.
            require(host.isNotEmpty()) { "invalid host: $authority" }
            val rebuilt = authority.substring(0, at + 1) + asciiHost(host) + hostPort.substring(host.length)
            val out = StringBuilder(url.substring(0, schemeEnd)).append(rebuilt)
            val rest = url.substring(authorityEnd)
            for (ch in rest.toByteArray(Charsets.UTF_8)) {
                val c = ch.toInt() and BYTE_MASK
                if (c > ' '.code && c < ASCII_DEL && c.toChar() !in "\"<>\\^`{|}") out.append(c.toChar())
                else out.append('%')
                    .append("0123456789ABCDEF"[c shr NIBBLE_BITS])
                    .append("0123456789ABCDEF"[c and NIBBLE_MASK])
            }
            return out.toString()
        }

        /**
         * An ASCII host without percent escapes as it is; another one as OkHttp converts it (UTS #46
         * nontransitional: `ß` stays, full-width letters and dots are mapped), so the engines reach the same domain.
         */
        private fun asciiHost(host: String): String {
            // curl decodes percent escapes in a host; OkHttp decodes and checks them here. "[...%25zone]" stays.
            val escaped = '%' in host && !host.startsWith("[")
            if (!escaped && host.all { it.code < ASCII_LIMIT }) return host
            val converted = if (host.none { it in "/?#@\\" }) "http://$host/".toHttpUrlOrNull()?.host else null
            // A ':' here came out of an escape.
            return requireNotNull(converted?.takeIf { ':' !in it }) { "invalid host: $host" }
        }

        /**
         * `Name: value` lines for `CURLOPT_HTTPHEADER`. A request without `Content-Type` sends none (curl would add a
         * form type to a body), and `Expect: 100-continue` is turned off, as in OkHttp.
         */
        fun curlHeaderLines(request: CYLRequest): Array<String> {
            val lines = request.headers.map { (name, value) -> if (value.isEmpty()) "$name;" else "$name: $value" }
            val removed = listOfNotNull(
                "Content-Type:".takeIf { request.body != null && request.headers["Content-Type"] == null },
                "Expect:".takeIf { request.headers["Expect"] == null },
                // A server that compresses a range sends a piece of a gzip stream, which cannot be decoded.
                "Accept-Encoding: identity".takeIf {
                    request.headers["Range"] != null && request.headers["Accept-Encoding"] == null
                },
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
                        // A line the server sent with a name CYLHeaders refuses is skipped, not an exception from
                        // execute().
                        runCatching { builder.add(line.substringBefore(':').trim(), line.substringAfter(':').trim()) }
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
            CURL_HTTP_VERSION_2 -> "h2"
            CURL_HTTP_VERSION_3 -> "h3"
            else -> ""
        }

        /** Android's system CAs (not user-added ones) as one PEM file. */
        internal fun systemCaPem(): ByteArray {
            val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
            val certificates =
                store.aliases().toList().filter { it.startsWith("system:") }.mapNotNull { store.getCertificate(it) }
            check(certificates.isNotEmpty()) { "AndroidCAStore has no system certificates" }
            return pem(certificates)
        }

        private fun pem(certificates: List<Certificate>): ByteArray = certificates.joinToString("") {
            val base64 = Base64.encodeToString(it.encoded, Base64.NO_WRAP).chunked(PEM_LINE_LENGTH).joinToString("\n")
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

    @JvmStatic external fun setReadTimeout(handle: Long, millis: Long)

    @JvmStatic external fun destroy(handle: Long)

    /** curl's version line, for example `libcurl/8.24.0 OpenSSL/3.5.10 zlib/1.3 nghttp2/1.71.0`. */
    @JvmStatic external fun version(): String

    private const val FOLLOW_REDIRECTS = 1
    private const val HTTP3 = 2

    /** The two on/off options of [configure] as one number, which keeps the native signature short. */
    fun flags(followRedirects: Boolean, http3: Boolean): Int =
        (if (followRedirects) FOLLOW_REDIRECTS else 0) or (if (http3) HTTP3 else 0)

    /** The options of the handle's request; call before [perform]. `flags` comes from [flags]. */
    @JvmStatic external fun configure(
        handle: Long, connectTimeoutMillis: Long, flags: Int, caPem: ByteArray?, connectTo: Array<String>?,
    )

    @JvmStatic external fun perform(
        handle: Long, url: String, method: String, headers: Array<String>, body: ByteArray?,
    ): Array<Any?>
}
