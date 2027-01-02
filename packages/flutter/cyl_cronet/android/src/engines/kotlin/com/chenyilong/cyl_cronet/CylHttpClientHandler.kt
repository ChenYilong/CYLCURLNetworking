package com.chenyilong.cyl_cronet

import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylnetworking.CYLCall
import com.chenyilong.cylnetworking.CYLCallback
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLNetworkEngine
import com.chenyilong.cylnetworking.CYLOkHttpEngine
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLRequestBody
import com.chenyilong.cylnetworking.CYLResponse
import com.chenyilong.cylnetworking.cronet.CYLCronetEngine
import com.chenyilong.cylnetworking.curl.CYLCurlEngine
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import okhttp3.Dns
import okhttp3.OkHttpClient
import java.io.IOException
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

private const val DEFAULT_CONNECT_TIMEOUT_MS = 10_000

/**
 * the `cyl_http_client` channel of `CylHttpClient` (lib/cyl_http_client.dart), over
 * `io.github.chenyilong:cyl-curl-networking` and its engines. Compiled in only with the Gradle property
 * `cylEnginesVersion` (see android/build.gradle.kts). The Cronet engine sends through `CYLCronet`: call
 * `CylCronet.start()` first.
 */
class CylHttpClientHandler(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "cyl_http_client").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val clients = ConcurrentHashMap<Int, CYLHttpClient>()
    private val calls = ConcurrentHashMap<Int, CYLCall>()
    private val nextClient = AtomicInteger(1)

    fun dispose() {
        channel.setMethodCallHandler(null)
        cancelAll()
    }

    /**
     * Cancels the running calls and drops the clients: the Dart code that asked for them is gone. CylCronetPlugin calls
     * this before a hot restart, which keeps this handler while Dart starts its call numbers at 1 again.
     */
    fun cancelAll() {
        calls.values.forEach { it.cancel() }
        calls.clear()
        clients.clear()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "newClient" -> newClient(call, result)
                "execute" -> execute(call, result)
                "cancel" -> {
                    calls[call.argument<Int>("callId")]?.cancel()
                    result.success(null)
                }
                "closeClient" -> {
                    clients.remove(call.argument<Int>("clientId"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: IllegalArgumentException) {
            result.error("invalid_argument", e.message, null)
        } catch (e: LinkageError) {
            result.error("unsupported", e.message, null) // the engine artifact is not in the app
        }
    }

    private fun newClient(call: MethodCall, result: MethodChannel.Result) {
        val mappings = call.argument<Map<String, String>>("hostMappings").orEmpty()
        val engine: CYLNetworkEngine = when (val name = call.argument<String>("engine") ?: "default") {
            "default", "okhttp" -> CYLOkHttpEngine(OkHttpClient.Builder().dns(mappedDns(mappings)).build())
            "libcurl" -> CYLCurlEngine(hostMappings = mappings)
            "cronet" -> {
                require(mappings.isEmpty()) {
                    "the cronet engine takes its host mappings from CylCronet.start / setHostMappings"
                }
                CYLCronetEngine()
            }
            else -> throw IllegalArgumentException("unknown engine $name")
        }
        val client = CYLHttpClient.Builder()
            .engine(engine)
            .connectTimeout(
                (call.argument<Number>("connectTimeoutMs") ?: DEFAULT_CONNECT_TIMEOUT_MS).toLong(),
                TimeUnit.MILLISECONDS,
            )
            .followRedirects(call.argument<Boolean>("followRedirects") ?: true)
            .build()
        val id = nextClient.getAndIncrement()
        clients[id] = client
        result.success(id)
    }

    /** The OkHttp engine's HTTPDNS: a mapped host resolves to its address; TLS still checks the host name. */
    private fun mappedDns(mappings: Map<String, String>): Dns {
        val byHost = mappings.mapKeys { it.key.lowercase() }
        return Dns { host ->
            byHost[host.lowercase()]?.let { listOf(InetAddress.getByName(it)) } ?: Dns.SYSTEM.lookup(host)
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun execute(call: MethodCall, result: MethodChannel.Result) {
        val client = clients[call.argument<Int>("clientId")]
            ?: return result.error("not_started", "unknown client", null)
        val callId = requireNotNull(call.argument<Int>("callId")) { "callId is required" }
        if (client.engine is CYLCronetEngine && !cronetStarted()) {
            return result.error("not_started", "call CylCronet.start() before using the cronet engine", null)
        }
        val builder = CYLRequest.Builder().url(requireNotNull(call.argument<String>("url")) { "url is required" })
        call.argument<List<List<String>>>("headers").orEmpty().forEach { builder.addHeader(it[0], it[1]) }
        val body = call.argument<ByteArray>("body")?.let { CYLRequestBody(null, it) }
        val method = requireNotNull(call.argument<String>("method")) { "method is required" }
        val cylCall = client.newCall(builder.method(method, body).build())
        calls[callId] = cylCall
        cylCall.enqueue(object : CYLCallback {
            override fun onFailure(call: CYLCall, e: IOException) {
                calls.remove(callId, cylCall) // not a newer call that has the same number
                main.post {
                    result.error(if (call.isCanceled()) "canceled" else "network", e.message ?: "request failed", null)
                }
            }

            override fun onResponse(call: CYLCall, response: CYLResponse) {
                calls.remove(callId, cylCall)
                main.post { result.success(response.toMap()) }
            }
        })
    }

    private fun cronetStarted() = try {
        CYLCronet.engine()
        true
    } catch (_: IllegalStateException) {
        false
    }

    private fun CYLResponse.toMap() = mapOf(
        "code" to code,
        "message" to message,
        "url" to url,
        "protocol" to protocol,
        "engine" to engine,
        "headers" to headers.map { (name, value) -> listOf(name, value) },
        "body" to body.bytes(),
    )
}
