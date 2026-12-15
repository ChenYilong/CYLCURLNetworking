package com.chenyilong.rncylcronet

import android.util.Base64
import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylcronet.CYLCronetOptions
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReadableMap

/** Forwards `NativeModules.CylCronet` to [CYLCronet] (`io.github.chenyilong:cyl-curl-networking-cronet`). */
class CylCronetModule(private val reactContext: ReactApplicationContext) : ReactContextBaseJavaModule(reactContext) {
    override fun getName() = NAME

    @ReactMethod
    fun start(options: ReadableMap, promise: Promise) = settle(promise) {
        CYLCronet.start(
            reactContext,
            CYLCronetOptions(
                enableQuic = options.getBoolean("enableQuic"),
                enableHttp2 = options.getBoolean("enableHttp2"),
                enableBrotli = options.getBoolean("enableBrotli"),
                userAgent = if (options.isNull("userAgent")) null else options.getString("userAgent"),
                hostMappings = options.getMap("hostMappings").toStringMap(),
            ),
        )
        promise.resolve(null)
    }

    @ReactMethod
    fun setHostMappings(hostMappings: ReadableMap, promise: Promise) = settle(promise) {
        CYLCronet.setHostMappings(hostMappings.toStringMap())
        promise.resolve(null)
    }

    @ReactMethod
    fun request(url: String, method: String, headers: ReadableMap, bodyBase64: String?, promise: Promise) =
        settle(promise) {
            CYLCronet.request(
                url = url,
                method = method,
                headers = headers.toStringMap(),
                body = bodyBase64?.let { Base64.decode(it, Base64.DEFAULT) },
            ) { response, error ->
                if (response == null) {
                    promise.reject("network", error?.message ?: "request failed", error)
                    return@request
                }
                val headerMap = Arguments.createMap()
                response.headers.forEach { (name, values) -> headerMap.putString(name, values.joinToString(", ")) }
                promise.resolve(
                    Arguments.createMap().apply {
                        putString("url", response.url)
                        putInt("status", response.status)
                        putMap("headers", headerMap)
                        putString("bodyBase64", Base64.encodeToString(response.body, Base64.NO_WRAP))
                    },
                )
            }
        }

    private inline fun settle(promise: Promise, block: () -> Unit) {
        try {
            block()
        } catch (e: IllegalArgumentException) {
            promise.reject("invalid_argument", e.message, e)
        } catch (e: IllegalStateException) {
            promise.reject("not_started", e.message, e)
        }
    }

    private fun ReadableMap?.toStringMap(): Map<String, String> =
        this?.toHashMap()?.mapValues { it.value.toString() } ?: emptyMap()

    companion object {
        const val NAME = "CylCronet"
    }
}
