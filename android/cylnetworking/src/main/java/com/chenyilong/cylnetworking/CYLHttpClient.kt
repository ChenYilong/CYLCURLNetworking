package com.chenyilong.cylnetworking

import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

private const val DEFAULT_CONNECT_TIMEOUT_MILLIS = 10_000L

/**
 * [EN] An OkHttp-style client. The network engine is [CYLOkHttpEngine] unless [Builder.engine] picks another one;
 * [newBuilder] switches engines and keeps the other settings.
 * [CN] OkHttp 风格的客户端。默认引擎是 OkHttp，用 [Builder.engine] 切换到 libcurl 或 Cronet。
 *
 * ```
 * val client = CYLHttpClient.Builder().engine(CYLCurlEngine()).build()
 * client.newCall(CYLRequest.Builder().url("https://example.com").build()).enqueue(callback)
 * ```
 */
class CYLHttpClient private constructor(builder: Builder) {
    val engine: CYLNetworkEngine = builder.engine ?: CYLOkHttpEngine()
    val connectTimeoutMillis: Long = builder.connectTimeoutMillis
    val callTimeoutMillis: Long = builder.callTimeoutMillis
    val followRedirects: Boolean = builder.followRedirects

    /** Runs [CYLCall.enqueue] calls; callbacks run on its threads. */
    val executorService: ExecutorService = builder.executorService ?: defaultExecutor

    constructor() : this(Builder())

    fun newCall(request: CYLRequest): CYLCall = RealCall(this, request)

    fun newBuilder(): Builder = Builder(this)

    internal val engineOptions get() = CYLEngineOptions(connectTimeoutMillis, followRedirects)

    class Builder() {
        internal var engine: CYLNetworkEngine? = null
        internal var connectTimeoutMillis = DEFAULT_CONNECT_TIMEOUT_MILLIS
        internal var callTimeoutMillis = 0L
        internal var followRedirects = true
        internal var executorService: ExecutorService? = null

        internal constructor(client: CYLHttpClient) : this() {
            engine = client.engine
            connectTimeoutMillis = client.connectTimeoutMillis
            callTimeoutMillis = client.callTimeoutMillis
            followRedirects = client.followRedirects
            executorService = client.executorService
        }

        /** OkHttp (default), libcurl or Cronet. */
        fun engine(engine: CYLNetworkEngine) = apply { this.engine = engine }

        /** Default 10 s; 0 means the engine's own default. Ignored by Cronet. */
        fun connectTimeout(timeout: Long, unit: TimeUnit) = apply { connectTimeoutMillis = millis(timeout, unit) }

        /** The whole call, from start to the last body byte, on every engine. Default 0: no limit. */
        fun callTimeout(timeout: Long, unit: TimeUnit) = apply { callTimeoutMillis = millis(timeout, unit) }

        /** Default true. When false, a 3xx response is returned as it is. */
        fun followRedirects(follow: Boolean) = apply { followRedirects = follow }

        fun executorService(executorService: ExecutorService) = apply { this.executorService = executorService }

        fun build() = CYLHttpClient(this)

        private fun millis(timeout: Long, unit: TimeUnit): Long {
            require(timeout >= 0) { "timeout < 0" }
            return unit.toMillis(timeout)
        }
    }

    internal companion object {
        val defaultExecutor: ExecutorService = Executors.newCachedThreadPool { runnable ->
            Thread(runnable, "CYLHttpClient Dispatcher").apply { isDaemon = true }
        }
        val timeoutScheduler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "CYLHttpClient Timeout").apply { isDaemon = true }
        }
    }
}

/** One request, ready to run once. Like OkHttp's `Call`. */
interface CYLCall {
    fun request(): CYLRequest

    /** Runs the call on this thread. Throws [IOException] on failure, cancel or call timeout. */
    @Throws(IOException::class)
    fun execute(): CYLResponse

    /** Runs the call on the client's executor; [callback] runs there too. */
    fun enqueue(callback: CYLCallback)

    fun cancel()

    fun isCanceled(): Boolean

    fun isExecuted(): Boolean
}

interface CYLCallback {
    fun onFailure(call: CYLCall, e: IOException)

    fun onResponse(call: CYLCall, response: CYLResponse)
}

private class RealCall(private val client: CYLHttpClient, private val request: CYLRequest) : CYLCall {
    private val executed = AtomicBoolean()
    private val canceled = AtomicBoolean()
    private val timedOut = AtomicBoolean()

    @Volatile
    private var exchange: CYLExchange? = null

    override fun request() = request

    override fun execute(): CYLResponse {
        check(executed.compareAndSet(false, true)) { "Already Executed" }
        return run()
    }

    override fun enqueue(callback: CYLCallback) {
        check(executed.compareAndSet(false, true)) { "Already Executed" }
        client.executorService.execute {
            val response = try {
                run()
            } catch (e: IOException) {
                callback.onFailure(this, e)
                return@execute
            } catch (e: RuntimeException) {
                // [EN] An engine bug must still reach the callback; OkHttp would kill the thread and never call back.
                // [CN] 引擎抛出的运行时异常也要回调 onFailure，否则回调永远不会被调用。
                callback.onFailure(this, engineFailure(e))
                return@execute
            } catch (e: LinkageError) {
                // [EN] A native library missing for this ABI: UnsatisfiedLinkError, then NoClassDefFoundError.
                // [CN] 当前 ABI 缺少原生库（UnsatisfiedLinkError / NoClassDefFoundError）也回调 onFailure。
                callback.onFailure(this, engineFailure(e))
                return@execute
            }
            callback.onResponse(this, response)
        }
    }

    // [EN] After cancel() the caller expects "Canceled", whatever the engine threw while it was torn down.
    // [CN] cancel() 之后一律报告 "Canceled"，不论引擎在拆除过程中抛出什么。
    private fun engineFailure(e: Throwable) = IOException(if (canceled.get()) "Canceled" else "engine failed: $e", e)

    override fun cancel() {
        canceled.set(true)
        exchange?.cancel()
    }

    override fun isCanceled() = canceled.get()

    override fun isExecuted() = executed.get()

    private fun run(): CYLResponse {
        val exchange = client.engine.newExchange(request, client.engineOptions)
        this.exchange = exchange
        // cancel() may have run before the exchange existed.
        if (canceled.get()) throw IOException("Canceled")
        val timeout: ScheduledFuture<*>? = client.callTimeoutMillis.takeIf { it > 0 }?.let {
            CYLHttpClient.timeoutScheduler.schedule({
                timedOut.set(true)
                exchange.cancel()
            }, it, TimeUnit.MILLISECONDS)
        }
        try {
            return exchange.execute()
        } catch (e: IOException) {
            throw when {
                timedOut.get() -> InterruptedIOException("timeout").apply { initCause(e) }
                canceled.get() && e.message != "Canceled" -> IOException("Canceled", e)
                else -> e
            }
        } finally {
            timeout?.cancel(false)
        }
    }
}
