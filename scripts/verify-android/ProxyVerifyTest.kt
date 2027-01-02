package com.chenyilong.cyllocalproxy

import android.app.Activity
import android.content.Intent
import android.util.Log
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

private const val APPLY_TIMEOUT_SECONDS = 10L
private const val PAGE_TIMEOUT_SECONDS = 60L

/** Gives the WebView a window: a detached one reports no page callbacks. */
class HostActivity : Activity()

/** Run only through run.sh: the host runs the server on port 18443; the emulator reaches it at 10.0.2.2. */
class ProxyVerifyTest {
    @Test
    fun webViewThroughProxy() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val proxy = CYLLocalProxy()
        val serverIp = requireNotNull(InstrumentationRegistry.getArguments().getString("serverIp"))
        proxy.setHostMappings(mapOf("proxy.cyl.test" to serverIp))
        proxy.start()
        val applied = CountDownLatch(1)
        instrumentation.runOnMainSync {
            assertTrue("PROXY_OVERRIDE", CYLLocalProxyWebView.apply(proxy, onApplied = { applied.countDown() }))
        }
        assertTrue("apply finished", applied.await(APPLY_TIMEOUT_SECONDS, TimeUnit.SECONDS))

        val loaded = CountDownLatch(1)
        var failure: String? = null
        var page: String? = null
        val intent = Intent(instrumentation.targetContext, HostActivity::class.java).addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK)
        val activity = instrumentation.startActivitySync(intent)
        instrumentation.runOnMainSync {
            val webView = WebView(activity)
            activity.setContentView(webView)
            webView.settings.javaScriptEnabled = true
            webView.webViewClient = object : WebViewClient() {
                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    Log.i("CYLVERIFY", "error ${request.url} ${error.errorCode} ${error.description}")
                    if (request.isForMainFrame) failure = error.description.toString()
                }

                override fun onPageFinished(view: WebView, url: String) {
                    Log.i("CYLVERIFY", "finished $url")
                    view.evaluateJavascript("document.body.innerText") {
                        page = it
                        loaded.countDown()
                    }
                }
            }
            webView.loadUrl("https://proxy.cyl.test:18443/webview-close")
        }
        val finished = loaded.await(PAGE_TIMEOUT_SECONDS, TimeUnit.SECONDS)
        assertTrue("page loaded ${failure.orEmpty()}", finished)
        assertEquals(null, failure)
        assertEquals("\"A:0\"", page)
        proxy.stop()
    }
}
