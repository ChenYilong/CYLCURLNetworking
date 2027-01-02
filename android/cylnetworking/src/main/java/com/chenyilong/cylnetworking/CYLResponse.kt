package com.chenyilong.cylnetworking

/** A response body read in full. */
class CYLResponseBody(val contentType: String?, private val data: ByteArray) {
    fun bytes(): ByteArray = data.copyOf()

    /** The body as text, in the charset of `Content-Type` or UTF-8. */
    fun string(): String {
        val charset = contentType?.split(';')?.map { it.trim() }
            ?.firstOrNull { it.startsWith("charset=", ignoreCase = true) }
            ?.substringAfter('=')?.trim('"')
        return String(data, charset?.let { runCatching { charset(it) }.getOrNull() } ?: Charsets.UTF_8)
    }

    fun contentLength(): Long = data.size.toLong()
}

/**
 * An HTTP response, like OkHttp's `Response`. The body is already read, so there is nothing to close.
 * [url] is the final URL after redirects. [protocol] is `http/1.1`, `h2`, `h3` or empty when the engine cannot tell.
 */
class CYLResponse(
    val request: CYLRequest,
    val code: Int,
    val message: String,
    val headers: CYLHeaders,
    val body: CYLResponseBody,
    val url: String,
    val protocol: String,
    /** The name of the engine that sent the request. */
    val engine: String,
) {
    val isSuccessful: Boolean get() = code in HTTP_OK..HTTP_LAST_SUCCESSFUL

    val isRedirect: Boolean get() = code in setOf(
        HTTP_MULTIPLE_CHOICES, HTTP_MOVED_PERMANENTLY, HTTP_FOUND, HTTP_SEE_OTHER, HTTP_TEMPORARY_REDIRECT,
        HTTP_PERMANENT_REDIRECT,
    )

    fun header(name: String): String? = headers[name]

    override fun toString(): String = "CYLResponse{engine=$engine, protocol=$protocol, code=$code, url=$url}"

    private companion object {
        private const val HTTP_OK = 200
        private const val HTTP_LAST_SUCCESSFUL = 299
        private const val HTTP_MULTIPLE_CHOICES = 300
        private const val HTTP_MOVED_PERMANENTLY = 301
        private const val HTTP_FOUND = 302
        private const val HTTP_SEE_OTHER = 303
        private const val HTTP_TEMPORARY_REDIRECT = 307
        private const val HTTP_PERMANENT_REDIRECT = 308
    }
}
