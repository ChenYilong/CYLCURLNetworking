package com.chenyilong.cylnetworking

private const val DEL_CHAR_CODE = 127

/**
 * Header lines in order. Names compare case-insensitively; a repeated name keeps every value.
 * Like OkHttp's `Headers`.
 */
class CYLHeaders private constructor(private val lines: List<Pair<String, String>>) : Iterable<Pair<String, String>> {
    /** The last value of [name], or null. */
    operator fun get(name: String): String? = lines.lastOrNull { it.first.equals(name, ignoreCase = true) }?.second

    fun values(name: String): List<String> = lines.filter { it.first.equals(name, ignoreCase = true) }.map { it.second }

    fun names(): Set<String> = lines.mapTo(sortedSetOf(String.CASE_INSENSITIVE_ORDER)) { it.first }

    val size: Int get() = lines.size

    override fun iterator(): Iterator<Pair<String, String>> = lines.iterator()

    /** Every name with all of its values, for example to compare engines. */
    fun toMultimap(): Map<String, List<String>> = names().associateWith { values(it) }

    fun newBuilder(): Builder = Builder().also { it.lines.addAll(lines) }

    override fun equals(other: Any?): Boolean = other is CYLHeaders && other.lines == lines

    override fun hashCode(): Int = lines.hashCode()

    override fun toString(): String = lines.joinToString("\n") { "${it.first}: ${it.second}" }

    class Builder {
        internal val lines = mutableListOf<Pair<String, String>>()

        fun add(name: String, value: String) = apply {
            require(name.isNotEmpty() && name.none { it <= ' ' || it == ':' || it.code >= DEL_CHAR_CODE }) {
                "invalid header name: $name"
            }
            require(value.none { it == '\r' || it == '\n' }) { "invalid value for header $name" }
            lines.add(name to value)
        }

        fun set(name: String, value: String) = apply { removeAll(name); add(name, value) }

        fun removeAll(name: String) = apply { lines.removeAll { it.first.equals(name, ignoreCase = true) } }

        fun build() = CYLHeaders(lines.toList())
    }

    companion object {
        @JvmStatic
        fun of(vararg namesAndValues: String): CYLHeaders {
            require(namesAndValues.size % 2 == 0) { "expected name and value pairs" }
            val builder = Builder()
            for (i in namesAndValues.indices step 2) builder.add(namesAndValues[i], namesAndValues[i + 1])
            return builder.build()
        }
    }
}

/** A request body held in memory. [contentType] is sent as `Content-Type` unless the request sets that header. */
class CYLRequestBody(val contentType: String?, val bytes: ByteArray) {
    companion object {
        @JvmStatic
        @JvmName("create")
        fun ByteArray.toRequestBody(contentType: String? = null) = CYLRequestBody(contentType, this)

        /** UTF-8 text. */
        @JvmStatic
        @JvmName("create")
        fun String.toRequestBody(contentType: String? = null) = CYLRequestBody(contentType, toByteArray(Charsets.UTF_8))
    }
}

/** An HTTP request. Build it with [Builder], as with OkHttp's `Request.Builder`. */
class CYLRequest private constructor(builder: Builder) {
    val url: String = requireNotNull(builder.url) { "url == null" }
    val method: String = builder.method
    val body: CYLRequestBody? = builder.body

    /**
     * The headers the request set itself: [newBuilder] starts from these, so a new body brings its own
     * `Content-Type`.
     */
    private val ownHeaders: CYLHeaders = builder.headers.build()

    /** The request's own headers, with `Content-Type` from [body] added when absent. */
    val headers: CYLHeaders = ownHeaders.let { own ->
        val type = body?.contentType
        if (type == null || own["Content-Type"] != null) own else own.newBuilder().add("Content-Type", type).build()
    }

    fun header(name: String): String? = headers[name]

    fun newBuilder(): Builder = Builder(this)

    override fun toString(): String = "CYLRequest{method=$method, url=$url}"

    class Builder() {
        internal var url: String? = null
        internal var method = "GET"
        internal var body: CYLRequestBody? = null
        internal var headers = CYLHeaders.Builder()

        internal constructor(request: CYLRequest) : this() {
            url = request.url
            method = request.method
            body = request.body
            headers = request.ownHeaders.newBuilder()
        }

        /** An `http` or `https` URL. */
        fun url(url: String) = apply {
            val scheme = url.substringBefore("://", "").lowercase()
            require(scheme == "http" || scheme == "https") { "expected an http or https URL: $url" }
            this.url = url
        }

        fun header(name: String, value: String) = apply { headers.set(name, value) }

        fun addHeader(name: String, value: String) = apply { headers.add(name, value) }

        fun removeHeader(name: String) = apply { headers.removeAll(name) }

        fun headers(headers: CYLHeaders) = apply { this.headers = headers.newBuilder() }

        fun get() = method("GET", null)

        fun head() = method("HEAD", null)

        fun post(body: CYLRequestBody) = method("POST", body)

        fun put(body: CYLRequestBody) = method("PUT", body)

        fun patch(body: CYLRequestBody) = method("PATCH", body)

        @JvmOverloads
        fun delete(body: CYLRequestBody? = null) = method("DELETE", body)

        fun method(method: String, body: CYLRequestBody?) = apply {
            require(method.isNotEmpty() && method.all { it.isLetter() }) { "invalid method: $method" }
            require(body == null || (method != "GET" && method != "HEAD")) { "method $method must not have a body" }
            require(body != null || method !in setOf("POST", "PUT", "PATCH")) { "method $method must have a body" }
            this.method = method
            this.body = body
        }

        fun build() = CYLRequest(this)
    }
}
