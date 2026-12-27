# WebView HTTPDNS with CYLLocalProxy

Full document: [cyllocalproxy.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/cyllocalproxy.md). Why a proxy and not a local web server: [webview-local-server-research.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/webview-local-server-research.md).

`CYLLocalProxy` is a local HTTP proxy on `127.0.0.1`. For `https://` and `wss://` the WebView sends `CONNECT host:443`; the proxy connects to the mapped IP and only relays bytes, so the WebView's own TLS keeps the host name for SNI and the certificate check, and no certificate is installed. Plain `http://` is forwarded with `Connection: close`. Without a mapping, and by default when every mapped IP fails, it uses the system DNS. It does not use Cronet or libcurl; if the app also uses either for its own requests, pass the same HTTPDNS answers to both.

## iOS 17+ (SPM product `CYLLocalProxy`)

The product has no engine dependency: the `libcurl` / `Cronet` trait does not change it, and it does not read a `CYLNetworkEngine` configuration ([ios.md](ios.md)). Version 1.101.2 and later need Swift tools 6.1.

```swift
import CYLLocalProxy
import WebKit

let proxy = CYLLocalProxy.shared
proxy.setHostMappings(["api.example.com": "203.0.113.10"])
proxy.hostTable.resolver = { host in nil }   // optional: synchronous lookup in the HTTPDNS SDK's cache; keep it fast, see below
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
- The resolver runs on the proxy's single serial queue for every new connection, so a slow lookup delays all new connections. Mapped values that are not IP literals are dropped.
- Other API: `setHostAddresses([host: [ip]])` (several addresses, tried in order), `fallbackToSystemDNS` (default true), `connectTimeout` (10 s per address), `start(preferredPort:completion:)` (a taken port falls back to a free one; after release 1.101.2 a start right after `stop()` waits up to 1 s for the old port, and a `stop()` before the port is reported ends the start with `(0, NWError.posix(.ECANCELED))`), `port` (0 when stopped), `remove(from:)`.
- `apply(to:)` does nothing while the port is 0, so call it after `start` has reported a port. `stop()` closes the listener only: it does not clear any data store, so call `remove(from:)` first, or the web views keep pointing at a dead port. `apply`/`remove` are available on iOS 17 and macOS 14.

## Android (`io.github.chenyilong:cyl-curl-networking-local-proxy:1.101.2`)

```kotlin
val proxy = CYLLocalProxy()            // one instance for the process, for example in Application
proxy.setHostMappings(mapOf("api.example.com" to "203.0.113.10"))
proxy.resolver = { host -> null }      // optional HTTPDNS cache lookup; runs on a proxy thread
proxy.start()
if (!CYLLocalProxyWebView.apply(proxy)) {
    // This WebView has no proxy override: fall back to WebViewClient.shouldInterceptRequest with cylcronet for GET requests
}
```

- Other API (checked in `CYLLocalProxy.kt`): `setHostAddresses(Map<String, List<String>>)` (several addresses per host, tried in order), `listener` (called per tunnel or request with the address used, or the error), `fallbackToSystemDns` (default true), `connectTimeoutMillis` (default 10 000), `headTimeoutMillis` (default 30 000; how long a client may take to send the request head), `port` (0 when stopped), `isRunning`, `start(preferredPort = 0)` (returns the port; a taken preferred port falls back to a free one; calling it while running returns the current port), `stop()` (open tunnels keep running until either side closes).
- If `resolver` throws an `Exception`, the lookup counts as failed: the system DNS is used when `fallbackToSystemDns` is true, otherwise the client gets a 502 and `listener` gets the exception. If `listener` throws an `Exception`, it is logged and the connection goes on. An `Error` from either closes the connection. 0.3.0 and earlier do neither and can crash the app; the fix ships after 0.3.0.
- `CYLLocalProxyWebView.apply(proxy)` throws `IllegalStateException("start the proxy first")` if the proxy is not running. The module needs minSdk 21.
- Call `apply` on the main thread. It uses `androidx.webkit.ProxyController` and affects every WebView in the process; loopback addresses stay direct. `CYLLocalProxyWebView.clear()` removes it.

## Status

Verified with WebView on an iOS 27.2 simulator and an Android 15 emulator. Not yet verified on devices: WebSocket, POST with a body, cookies, background and foreground switches, mapping updates. Include these in the app's own testing.
