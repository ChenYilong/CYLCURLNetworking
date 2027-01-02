package com.chenyilong.cylnetworking.cronet

import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylnetworking.CYLEngineOptions
import com.chenyilong.cylnetworking.CYLExchange
import com.chenyilong.cylnetworking.CYLHeaders
import com.chenyilong.cylnetworking.CYLNetworkEngine
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLResponse
import com.chenyilong.cylnetworking.CYLResponseBody
import org.chromium.net.CronetException
import org.chromium.net.UploadDataProviders
import org.chromium.net.UrlRequest
import org.chromium.net.UrlResponseInfo
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/** How much of a response body Cronet is asked for at a time. */
private const val READ_BUFFER_BYTES = 32 * 1024

/**
 * [EN] The Cronet engine (HTTP/2, QUIC). Requests go to the engine of [CYLCronet], so call
 * `CYLCronet.start(context, options)` first; its host mappings (HTTPDNS) apply. Cronet has no connect timeout: use
 * `CYLHttpClient.Builder.callTimeout`.
 * [CN] Cronet 引擎。先调用 `CYLCronet.start`；其 host 映射（HTTPDNS）同样生效。Cronet 不支持连接超时，请用 callTimeout。
 */
class CYLCronetEngine : CYLNetworkEngine {
    override val name = "Cronet"

    override fun newExchange(request: CYLRequest, options: CYLEngineOptions): CYLExchange = Exchange(request, options)

    private inner class Exchange(private val request: CYLRequest, private val options: CYLEngineOptions) : CYLExchange {
        private val lock = Any()
        private var urlRequest: UrlRequest? = null
        private var canceled = false

        override fun execute(): CYLResponse {
            val result = CompletableFuture<CYLResponse>()
            val builder = CYLCronet.engine().newUrlRequestBuilder(request.url, Callback(result), executor)
                .setHttpMethod(request.method)
            request.headers.forEach { (name, value) -> builder.addHeader(name, value) }
            request.body?.let { body ->
                // Cronet refuses a body without Content-Type; the same default as CYLCronet.request.
                if (request.headers[CONTENT_TYPE] == null) builder.addHeader(CONTENT_TYPE, "application/octet-stream")
                builder.setUploadDataProvider(UploadDataProviders.create(body.bytes), executor)
            }
            synchronized(lock) {
                if (canceled) throw IOException("Canceled")
                urlRequest = builder.build().also { it.start() }
            }
            val failure: Throwable? = try {
                return result.get()
            } catch (e: ExecutionException) {
                e.cause
            } catch (e: InterruptedException) {
                cancel()
                Thread.currentThread().interrupt()
                throw IOException("Canceled", e)
            }
            throw failure as? IOException ?: IOException(failure)
        }

        override fun cancel() {
            synchronized(lock) {
                canceled = true
                urlRequest?.cancel()
            }
        }

        private inner class Callback(private val result: CompletableFuture<CYLResponse>) : UrlRequest.Callback() {
            private val bytes = ByteArrayOutputStream()
            private var redirect: UrlResponseInfo? = null

            override fun onRedirectReceived(request: UrlRequest, info: UrlResponseInfo, newLocationUrl: String) {
                if (options.followRedirects) {
                    request.followRedirect()
                } else {
                    // Cronet has no "return the redirect" mode: stop here and answer with the 3xx response.
                    redirect = info
                    request.cancel()
                }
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
                result.complete(response(info, bytes.toByteArray()))
            }

            override fun onFailed(request: UrlRequest, info: UrlResponseInfo?, error: CronetException) {
                result.completeExceptionally(error)
            }

            override fun onCanceled(request: UrlRequest, info: UrlResponseInfo?) {
                val redirect = redirect
                val userCanceled = synchronized(lock) { canceled }
                if (redirect != null && !userCanceled) {
                    result.complete(response(redirect, ByteArray(0)))
                } else {
                    result.completeExceptionally(IOException("Canceled"))
                }
            }
        }

        private fun response(info: UrlResponseInfo, body: ByteArray): CYLResponse {
            val builder = CYLHeaders.Builder()
            info.allHeadersAsList.forEach { builder.add(it.key, it.value) }
            var headers = builder.build()
            // Cronet decodes the body; drop the encoding headers as OkHttp and the libcurl engine do.
            if (headers["Content-Encoding"] != null) {
                headers = headers.newBuilder().removeAll("Content-Encoding").removeAll("Content-Length").build()
            }
            return CYLResponse(
                request = request,
                code = info.httpStatusCode,
                message = info.httpStatusText.orEmpty(),
                headers = headers,
                body = CYLResponseBody(headers[CONTENT_TYPE], body),
                url = info.url,
                protocol = info.negotiatedProtocol.orEmpty(),
                engine = name,
            )
        }
    }

    private companion object {
        const val CONTENT_TYPE = "Content-Type"

        val executor: Executor = Executors.newCachedThreadPool { runnable ->
            Thread(runnable, "CYLCronetEngine").apply { isDaemon = true }
        }
    }
}
