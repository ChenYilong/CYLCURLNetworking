package com.chenyilong.cyl_cronet

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.chenyilong.cylcronet.CYLCronet
import com.chenyilong.cylcronet.CYLCronetOptions
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Forwards the `cyl_cronet` channel to [CYLCronet] (`com.chenyilong:cylcronet`). */
class CylCronetPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "cyl_cronet")
        channel.setMethodCallHandler(this)
        // Present only when the app set the Gradle property cylEnginesVersion (the engines are then compiled in).
        engineHandler = try {
            Class.forName("com.chenyilong.cyl_cronet.CylHttpClientHandler")
                .getConstructor(io.flutter.plugin.common.BinaryMessenger::class.java)
                .newInstance(binding.binaryMessenger)
        } catch (_: ClassNotFoundException) {
            null
        }
        // A hot restart does not detach the plugin, so the handler hears of it only from the engine.
        @Suppress("DEPRECATION") // no other way to the engine from a plugin
        binding.flutterEngine.addEngineLifecycleListener(restartListener)
    }

    private var engineHandler: Any? = null

    private val restartListener = object : FlutterEngine.EngineLifecycleListener {
        override fun onPreEngineRestart() {
            engineHandler?.let { it.javaClass.getMethod("cancelAll").invoke(it) }
        }

        override fun onEngineWillDestroy() = Unit // onDetachedFromEngine does the work
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        @Suppress("DEPRECATION")
        binding.flutterEngine.removeEngineLifecycleListener(restartListener)
        engineHandler?.let { it.javaClass.getMethod("dispose").invoke(it) }
        engineHandler = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "start" -> {
                    CYLCronet.start(
                        context,
                        CYLCronetOptions(
                            enableQuic = call.argument<Boolean>("enableQuic") ?: true,
                            enableHttp2 = call.argument<Boolean>("enableHttp2") ?: true,
                            enableBrotli = call.argument<Boolean>("enableBrotli") ?: true,
                            userAgent = call.argument<String>("userAgent"),
                            hostMappings = call.argument<Map<String, String>>("hostMappings").orEmpty(),
                        ),
                    )
                    result.success(null)
                }
                "setHostMappings" -> {
                    CYLCronet.setHostMappings(call.argument<Map<String, String>>("hostMappings").orEmpty())
                    result.success(null)
                }
                "request" -> request(call, result)
                else -> result.notImplemented()
            }
        } catch (e: IllegalArgumentException) {
            result.error("invalid_argument", e.message, null)
        } catch (e: IllegalStateException) {
            result.error("not_started", e.message, null)
        }
    }

    private fun request(call: MethodCall, result: MethodChannel.Result) {
        CYLCronet.request(
            url = call.argument<String>("url") ?: throw IllegalArgumentException("url is required"),
            method = call.argument<String>("method") ?: "GET",
            headers = call.argument<Map<String, String>>("headers").orEmpty(),
            body = call.argument<ByteArray>("body"),
        ) { response, error ->
            // Cronet calls back on its executor; a MethodChannel result must be answered on the main thread.
            mainHandler.post {
                if (response != null) {
                    result.success(
                        mapOf(
                            "url" to response.url,
                            "status" to response.status,
                            "headers" to response.headers.mapValues { it.value.joinToString(", ") },
                            "body" to response.body,
                        ),
                    )
                } else {
                    result.error("network", error?.message ?: "request failed", error?.javaClass?.name)
                }
            }
        }
    }
}
