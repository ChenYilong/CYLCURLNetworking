package com.chenyilong.rncylcronet

import android.util.Base64
import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylnetworking.CYLCall
import com.chenyilong.cylnetworking.CYLCallback
import com.chenyilong.cylnetworking.CYLHttpClient
import com.chenyilong.cylnetworking.CYLNetworkEngine
import com.chenyilong.cylnetworking.CYLOkHttpEngine
import com.chenyilong.cylnetworking.CYLRequest
import com.chenyilong.cylnetworking.CYLRequestBody
import com.chenyilong.cylnetworking.CYLResponse
import com.chenyilong.cylnetworking.curl.CYLCurlEngine
import com.chenyilong.cylnetworking.cronet.CYLCronetEngine
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReadableArray
import com.facebook.react.bridge.ReadableMap
import okhttp3.Dns
import okhttp3.OkHttpClient
import java.io.IOException
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * `NativeModules.CylHttpClient`, the bridge of `createClient()` in src/client.ts, over
 * `io.github.chenyilong:cyl-curl-networking` and its engines. Compiled in only with the Gradle property
 * `cylEnginesVersion` (see android/build.gradle).
 *
 * The Cronet engine sends through `CYLCronet`: start it first with `CylCronet.start()` (index.ts); its host
 * mappings apply.
 */
class CylHttpClientModule(reactContext: ReactApplicationContext) : ReactContextBaseJavaModule(reactContext) {
    override fun getName() = NAME

    private val clients = ConcurrentHashMap<Int, CYLHttpClient>()
    private val calls = ConcurrentHashMap<Int, CYLCall>()
    private val nextClient = AtomicInteger(1)

    /** A reload makes a new module. The old JavaScript's calls are cancelled here: nothing else would end them. */
    override fun invalidate() {
        calls.values.forEach { it.cancel() }
        calls.clear()
        clients.clear()
        super.invalidate()
    }

    @ReactMethod
    fun newClient(config: ReadableMap, promise: Promise) {
        try {
            // Missing keys take the defaults: ReadableMap.getDouble and getBoolean throw on them.
            fun has(key: String) = config.hasKey(key) && !config.isNull(key)
            val mappings = if (has("hostMappings")) {
                requireNotNull(config.getMap("hostMappings")) { "hostMappings must not be null" }
                    .toHashMap()
                    .mapValues { it.value.toString() }
            } else {
                emptyMap()
            }
            val name = if (has("engine")) {
                requireNotNull(config.getString("engine")) { "engine must not be null" }
            } else {
                "default"
            }
            val engine: CYLNetworkEngine = when (name) {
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
                    if (has("connectTimeoutMs")) {
                        config.getDouble("connectTimeoutMs").toLong()
                    } else {
                        DEFAULT_CONNECT_TIMEOUT_MS
                    },
                    TimeUnit.MILLISECONDS,
                )
                .followRedirects(!has("followRedirects") || config.getBoolean("followRedirects"))
                .build()
            val id = nextClient.getAndIncrement()
            clients[id] = client
            promise.resolve(id)
        } catch (e: IllegalArgumentException) {
            promise.reject("invalid_argument", e.message, e)
        } catch (e: LinkageError) {
            // The engine artifact is not in the app (cyl-curl-networking-engine-curl / -cronet).
            promise.reject("unsupported", e.message, e)
        }
    }

    /** The OkHttp engine's HTTPDNS: a mapped host resolves to its address; TLS still checks the host name. */
    private fun mappedDns(mappings: Map<String, String>): Dns {
        val byHost = mappings.mapKeys { it.key.lowercase() }
        return Dns { host ->
            byHost[host.lowercase()]?.let { listOf(InetAddress.getByName(it)) } ?: Dns.SYSTEM.lookup(host)
        }
    }

    @ReactMethod
    fun execute(
        clientId: Int,
        callId: Int,
        url: String,
        method: String,
        headers: ReadableArray,
        bodyBase64: String?,
        promise: Promise,
    ) {
        val client = clients[clientId] ?: return promise.reject("not_started", "unknown client $clientId")
        if (client.engine is CYLCronetEngine && !cronetStarted()) {
            return promise.reject("not_started", "call CylCronet.start() before using the cronet engine")
        }
        try {
            val builder = CYLRequest.Builder().url(url)
            for (i in 0 until headers.size()) {
                val pair = headers.getArray(i)!!
                builder.addHeader(pair.getString(0)!!, pair.getString(1)!!)
            }
            val body = bodyBase64?.let { CYLRequestBody(null, Base64.decode(it, Base64.DEFAULT)) }
            val call = client.newCall(builder.method(method, body).build())
            calls[callId] = call
            call.enqueue(object : CYLCallback {
                override fun onFailure(call: CYLCall, e: IOException) {
                    calls.remove(callId)
                    promise.reject(if (call.isCanceled()) "canceled" else "network", e.message ?: "request failed", e)
                }

                override fun onResponse(call: CYLCall, response: CYLResponse) {
                    calls.remove(callId)
                    promise.resolve(response.toMap())
                }
            })
        } catch (e: IllegalArgumentException) {
            promise.reject("invalid_argument", e.message, e)
        }
    }

    @ReactMethod
    fun cancel(callId: Int, promise: Promise) {
        calls[callId]?.cancel()
        promise.resolve(null)
    }

    @ReactMethod
    fun closeClient(clientId: Int, promise: Promise) {
        clients.remove(clientId)
        promise.resolve(null)
    }

    private fun cronetStarted() = try {
        CYLCronet.engine()
        true
    } catch (_: IllegalStateException) {
        false
    }

    private fun CYLResponse.toMap() = Arguments.createMap().apply {
        putInt("code", code)
        putString("message", message)
        putString("url", url)
        putString("protocol", protocol)
        putString("engine", engine)
        val lines = Arguments.createArray()
        headers.forEach { (name, value) ->
            lines.pushArray(Arguments.createArray().apply { pushString(name); pushString(value) })
        }
        putArray("headers", lines)
        putString("bodyBase64", Base64.encodeToString(body.bytes(), Base64.NO_WRAP))
    }

    companion object {
        const val NAME = "CylHttpClient"
        private const val DEFAULT_CONNECT_TIMEOUT_MS = 10_000L
    }
}
