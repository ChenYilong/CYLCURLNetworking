package com.chenyilong.cyllocalproxy

import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import java.util.concurrent.Executor

/**
 * Points every WebView in this process at a [CYLLocalProxy], with `androidx.webkit`'s ProxyController.
 *
 * Call on the main thread, after [CYLLocalProxy.start]. ProxyController's default bypass rules stay in place, so
 * `localhost` and loopback addresses are not sent through the proxy.
 */
object CYLLocalProxyWebView {
    /** Whether this device's WebView supports a proxy override (WebView 72 and later, via androidx.webkit). */
    @JvmStatic
    fun isSupported(): Boolean = WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)

    /**
     * Applies the override. Returns false, and changes nothing, when the WebView does not support it; use
     * `shouldInterceptRequest` with Cronet (cylcronet) as the fallback there. `onApplied` runs on [executor].
     */
    @JvmStatic
    @JvmOverloads
    fun apply(
        proxy: CYLLocalProxy,
        executor: Executor = Executor { it.run() },
        onApplied: Runnable = Runnable {},
    ): Boolean {
        check(proxy.isRunning) { "start the proxy first" }
        if (!isSupported()) return false
        val config = ProxyConfig.Builder()
            .addProxyRule("127.0.0.1:${proxy.port}")
            .build()
        ProxyController.getInstance().setProxyOverride(config, executor, onApplied)
        return true
    }

    /** Removes the override; WebViews connect directly again. */
    @JvmStatic
    @JvmOverloads
    fun clear(executor: Executor = Executor { it.run() }, onCleared: Runnable = Runnable {}) {
        if (!isSupported()) return
        ProxyController.getInstance().clearProxyOverride(executor, onCleared)
    }
}
