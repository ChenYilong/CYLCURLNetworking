package com.chenyilong.cylnetworking

import java.io.IOException

/**
 * [EN] The network stack under [CYLHttpClient]: [CYLOkHttpEngine] (default), `CYLCurlEngine` (artifact
 * `cyl-curl-networking-engine-curl`) or `CYLCronetEngine` (artifact `cyl-curl-networking-engine-cronet`).
 * The same idea as `CYLNetworkEngine` on iOS, where a SwiftPM trait picks libcurl or Cronet.
 * [CN] [CYLHttpClient] 下层的网络引擎：OkHttp（默认）、libcurl 或 Cronet，与 iOS 的 `CYLNetworkEngine` 同一思路。
 */
interface CYLNetworkEngine {
    /** `OkHttp`, `libcurl` or `Cronet`. */
    val name: String

    /** Prepares one request; nothing is sent before [CYLExchange.execute]. */
    fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange
}

/** One request on one engine. [execute] is called once, on the caller's thread; [cancel] may come from any thread. */
interface CYLExchange {
    /** Sends the request and reads the whole body. Throws [IOException] on a network error or after [cancel]. */
    @Throws(IOException::class)
    fun execute(): CYLResponse

    fun cancel()
}

/** The client settings an engine applies to each request. */
data class CYLEngineOptions(
    /** 0 means the engine's default. Cronet has no connect timeout and ignores it. */
    val connectTimeoutMillis: Long,
    val followRedirects: Boolean,
)
