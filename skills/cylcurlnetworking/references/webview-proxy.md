# WebView HTTPDNS with CYLLocalProxy

Full document: [cyllocalproxy.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/cyllocalproxy.md). Why a proxy and not a local web server: [webview-local-server-research.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/webview-local-server-research.md).

`CYLLocalProxy` is a local HTTP proxy on `127.0.0.1`. For `https://` and `wss://` the WebView sends `CONNECT host:443`; the proxy connects to the mapped IP and only relays bytes, so the WebView's own TLS keeps the host name for SNI and the certificate check, and no certificate is installed. Plain `http://` is forwarded with `Connection: close`. Without a mapping, and by default when every mapped IP fails, it uses the system DNS. It does not use Cronet; if the app also uses Cronet, pass the same HTTPDNS answers to both.

## iOS 17+ (SPM product `CYLLocalProxy`)

```swift
import CYLLocalProxy
import WebKit

let proxy = CYLLocalProxy.shared
proxy.setHostMappings(["api.example.com": "203.0.113.10"])
proxy.hostTable.resolver = { host in nil }   // optional: synchronous lookup in the HTTPDNS SDK's cache
proxy.start { port, error in
    guard error == nil else { return }
    if #available(iOS 17.0, *) { proxy.apply(to: WKWebsiteDataStore.default()) }
}
proxy.portDidChange = { _ in
    if #available(iOS 17.0, *) { proxy.apply(to: WKWebsiteDataStore.default()) }
}
```

- `apply(to:)` sets `WKWebsiteDataStore.proxyConfigurations`. Apply it to every data store the app's web views use, non-persistent ones included, before loading pages.
- iOS 16 and earlier have no `proxyConfigurations`: keep the app's current approach there.
- iOS may tear the listener down in the background. The proxy rebuilds it when the app returns to the foreground, on the same port when possible, and calls `portDidChange` when the port changed.
- `connectionLogger` reports the address used, or the error, for each connection.

## Android (`io.github.chenyilong:cyl-curl-networking-local-proxy:0.3.0`)

```kotlin
val proxy = CYLLocalProxy()            // one instance for the process, for example in Application
proxy.setHostMappings(mapOf("api.example.com" to "203.0.113.10"))
proxy.resolver = { host -> null }      // optional HTTPDNS cache lookup; runs on a proxy thread
proxy.start()
if (!CYLLocalProxyWebView.apply(proxy)) {
    // This WebView has no proxy override: fall back to WebViewClient.shouldInterceptRequest with cylcronet for GET requests
}
```

- Call `apply` on the main thread. It uses `androidx.webkit.ProxyController` and affects every WebView in the process; loopback addresses stay direct. `CYLLocalProxyWebView.clear()` removes it.

## Status

Verified with WebView on an iOS 27.2 simulator and an Android 15 emulator. Not yet verified on devices: WebSocket, POST with a body, cookies, background and foreground switches, mapping updates. Include these in the app's own testing.
