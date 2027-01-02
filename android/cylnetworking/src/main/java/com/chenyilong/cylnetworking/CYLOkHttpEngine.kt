package com.chenyilong.cylnetworking

import okhttp3.Call
import okhttp3.Headers
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

/**
 * [EN] The default engine: OkHttp. Pass your own [OkHttpClient] to share its connection pool, interceptors or `Dns`
 * (for example HTTPDNS); the client's connect timeout and redirect setting replace the ones of [okHttpClient].
 * [CN] 默认引擎 OkHttp。可传入自己的 [OkHttpClient]（连接池、拦截器、`Dns` 等）。
 */
class CYLOkHttpEngine @JvmOverloads constructor(
    val okHttpClient: OkHttpClient = OkHttpClient(),
) : CYLNetworkEngine {
    override val name = "OkHttp"

    override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange {
        val builder = okHttpClient.newBuilder()
            .followRedirects(options.followRedirects)
            .followSslRedirects(options.followRedirects)
        if (options.connectTimeoutMillis > 0) {
            builder.connectTimeout(options.connectTimeoutMillis, TimeUnit.MILLISECONDS)
        }
        val headers = Headers.Builder().apply { request.headers.forEach { (name, value) -> add(name, value) } }.build()
        val body = request.body?.let { it.bytes.toRequestBody(request.headers["Content-Type"]?.toMediaTypeOrNull()) }
        val call = builder.build().newCall(
            Request.Builder().url(request.url).headers(headers).method(request.method, body).build(),
        )
        return Exchange(call, request)
    }

    private inner class Exchange(private val call: Call, private val request: CYLRequest) : CYLExchange {
        override fun execute(): CYLResponse = call.execute().use { response ->
            // OkHttp keeps a header line with a name CYLHeaders refuses; it is skipped,
            // not an exception from execute().
            val headers = CYLHeaders.Builder().apply {
                response.headers.forEach { (name, value) -> runCatching { add(name, value) } }
            }.build()
            CYLResponse(
                request = request,
                code = response.code,
                message = response.message,
                headers = headers,
                body = CYLResponseBody(headers["Content-Type"], response.body.bytes()),
                url = response.request.url.toString(),
                protocol = response.protocol.toString(),
                engine = name,
            )
        }

        override fun cancel() = call.cancel()
    }
}
