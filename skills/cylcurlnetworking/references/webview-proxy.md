# WebView HTTPDNS with CYLLocalProxy

A local HTTP proxy on `127.0.0.1`. The WebView sends `CONNECT host:443` to it; the proxy connects to the mapped IP and only relays bytes, so the WebView's own TLS keeps the host name for SNI and certificate checks. Plain `http://` is forwarded in origin form with `Connection: close`. No certificate is installed. Without a mapping (and by default when mapped IPs fail) it uses the system DNS.

Cronet is not involved; the proxy is a separate product. If the app also uses `CYLCronet`/`cylcronet`, pass the same HTTPDNS answers to both.

## iOS 17+ (`CYLLocalProxy` SPM product)

```swift
import CYLLocalProxy
import WebKit

let proxy = CYLLocalProxy.shared
proxy.setHostMappings(["api.example.com": "203.0.113.10"])
proxy.hostTable.resolver = { host in /* optional: synchronous lookup in the HTTPDNS SDK cache */ nil }
proxy.start { port, error in
    guard error == nil else { return }
    if #available(iOS 17.0, *) { proxy.apply(to: WKWebsiteDataStore.default()) }
}
proxy.portDidChange = { _ in
    if #available(iOS 17.0, *) { proxy.apply(to: WKWebsiteDataStore.default()) }
}
```

- `apply(to:)` sets `WKWebsiteDataStore.proxyConfigurations`. Apply it to every data store the app's WKWebViews use (non-persistent stores included), before loading pages.
- iOS 16 and below: no `proxyConfigurations`; keep the app's existing approach there (CYLWebViewController: its `NSURLProtocol` path).
- iOS may tear the listener down in the background; the proxy rebuilds it on `willEnterForeground`, on the same port when possible, and calls `portDidChange` if the port changed.
- **Status:** the Network.framework code has not been compiled or run by the maintainers yet (only its parsing logic is tested). Build it and test on a device before relying on it, and tell the user this.

## Android (`com.chenyilong:cyllocalproxy:0.1.0`)

```kotlin
val proxy = CYLLocalProxy()            // keep one instance for the process, e.g. in Application
proxy.setHostMappings(mapOf("api.example.com" to "203.0.113.10"))
proxy.resolver = { host -> null }      // optional HTTPDNS cache lookup; runs on a proxy thread
proxy.start()
if (!CYLLocalProxyWebView.apply(proxy)) {
    // WebView without PROXY_OVERRIDE: fall back to WebViewClient.shouldInterceptRequest + cylcronet for GETs
}
```

- `apply` (main thread) uses `androidx.webkit.ProxyController`, which affects every WebView in the process. `localhost`/loopback stay direct.
- `CYLLocalProxyWebView.clear()` removes the override.
- Tested on the JVM end to end, including TLS SNI through the tunnel; not yet run in a device WebView.

## Check it works

Map a test host to a known IP that serves it (for example the host's current IP from `nslookup`), load an HTTPS page in the WebView, and confirm it loads. Then map it to an IP that does not serve it and confirm the load fails (proving traffic goes through the mapping), and restore the mapping.
