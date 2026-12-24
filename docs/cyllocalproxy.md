# CYLLocalProxy：WebView 的本地 CONNECT 代理（HTTPDNS / IP 直连）

为什么是代理而不是本地 Web Server，见 [webview-local-server-research.md](webview-local-server-research.md)。

## 原理

```
WebView ──CONNECT api.example.com:443──▶ CYLLocalProxy (127.0.0.1:port)
                                          │ 域名 → IP：setHostMappings / resolver（HTTPDNS），否则系统 DNS
                                          ▼
                                   TCP 203.0.113.10:443，之后只转发字节
WebView ◀════════ TLS（SNI = api.example.com，证书按域名校验）════════▶ 源站
```

- `https://`、`wss://`：WebView 发 `CONNECT`，代理只做 TCP 转发，不解密、不装证书。
- `http://`：WebView 发绝对 URI 形式的请求，代理改成 origin 形式转发，并加 `Connection: close`（每个连接一个请求）。
- 映射的 IP 全部连不上时，默认再用系统 DNS 试一次（`fallbackToSystemDns` / `fallbackToSystemDNS` 可关）。
- 只监听 `127.0.0.1`。同机其他 App 也能连回环端口（任何本地 Server 都一样）；代理不会替它们做任何它们自己做不到的连接。
- 与 Cronet 无关，单独的产物，不带 Cronet 的体积。原生请求仍走 `CYLCronet` / `cylcronet`；HTTPDNS 结果两边各设置一次。

## iOS（Swift Package 产品 `CYLLocalProxy`，iOS 17+ 生效）

```swift
import CYLLocalProxy
import WebKit

let proxy = CYLLocalProxy.shared
proxy.setHostMappings(["api.example.com": "203.0.113.10"])   // HTTPDNS 结果；更新时再调用
proxy.hostTable.resolver = { host in HTTPDNS.cachedIPs(host) } // 可选：没有映射时同步查 HTTPDNS SDK 缓存
proxy.start { port, error in
    guard error == nil else { return }
    if #available(iOS 17.0, *) {
        proxy.apply(to: WKWebsiteDataStore.default())   // 用这个 data store 的所有 WKWebView 都走代理
    }
}
proxy.portDidChange = { _ in                               // 后台被回收后换了端口
    if #available(iOS 17.0, *) { proxy.apply(to: WKWebsiteDataStore.default()) }
}
```

- `apply(to:)` 设置的是 `WKWebsiteDataStore.proxyConfigurations`（Network 框架的 `ProxyConfiguration(httpCONNECTProxy:)`）。iOS 16 及以下没有这个属性，继续用 CYLWebViewController 现有的 `NSURLProtocol` 路线。
- App 进后台被挂起后监听可能失效：回到前台时自动重建，优先同一端口；端口变了会回调 `portDidChange`。
- `stop()` 之后立即 `start(preferredPort:)`（未发布版本起）：等旧监听释放端口后再启动（最多 1 秒），因此能拿到同一端口；端口报告之前调用 `stop()`，该次启动以 `completion(0, NWError.posix(.ECANCELED))` 结束。 / Since the unreleased version, a `start(preferredPort:)` right after `stop()` waits until the old listener has released its port (at most 1 s), so it gets the same port; a `stop()` before the port is reported ends that start with `completion(0, NWError.posix(.ECANCELED))`.
- `connectionLogger` 可以记录每个连接用的 IP 或失败原因。

## Android（`io.github.chenyilong:cyl-curl-networking-local-proxy:1.101.2`）

```kotlin
// settings.gradle.kts：maven("https://raw.githubusercontent.com/ChenYilong/CYLCURLNetworking/master/Binaries/android/maven")
implementation("io.github.chenyilong:cyl-curl-networking-local-proxy:1.101.2")   // 依赖 androidx.webkit（Google Maven）
```

```kotlin
val proxy = CYLLocalProxy()
proxy.setHostMappings(mapOf("api.example.com" to "203.0.113.10"))
proxy.resolver = { host -> httpDns.cachedIps(host) }   // 可选
proxy.start()
if (!CYLLocalProxyWebView.apply(proxy)) {
    // WebView 不支持 PROXY_OVERRIDE：退回 shouldInterceptRequest + cylcronet
}
```

- `CYLLocalProxyWebView.apply` 用 `androidx.webkit.ProxyController.setProxyOverride`，对本进程所有 WebView 生效；`localhost` 等默认绕过规则保留。
- 主线程调用 `apply`；代理本身在后台线程运行（阻塞 IO，每个隧道两个线程）。
- 单个连接上的异常或错误（`Exception` 与 `Error`）只关闭该连接，并写入日志（`java.util.logging`，名称 `CYLLocalProxy`；`IOException` 属于正常断开，不记录）。0.3.0 及更早版本可能因此使应用崩溃，修复在 1.101.2 发布。
  An exception or error on one connection closes that connection only and is logged (`java.util.logging`, logger `CYLLocalProxy`; an `IOException` is a normal disconnect and is not). 0.3.0 and earlier can crash the app there; the fix ships in 1.101.2.
- `resolver` 抛出 `Exception` 按解析失败处理：`fallbackToSystemDns` 为 true 时改用系统 DNS，否则客户端收到 502，`listener` 收到该异常。`listener` 抛出 `Exception` 只记日志，连接继续。两者抛出 `Error` 时直接关闭该连接（`resolver` 的情况下没有 502，也不回调 `listener`）。
  A `resolver` that throws an `Exception` is a failed lookup: with `fallbackToSystemDns` true the system DNS is used, otherwise the client gets a 502 and `listener` gets the exception. A `listener` that throws an `Exception` is logged and the connection goes on. An `Error` from either closes the connection (from `resolver`: no 502 and no `listener` call).
- 隧道一个方向结束后，另一方向静默 60 到 120 秒即关闭两个套接字；两个方向都未结束时，空闲隧道不会被关闭。
  After one direction of a tunnel ends, both sockets are closed once the other has been silent for 60 to 120 s; an idle tunnel with both directions open is kept.

## 验证情况

| 项 | 结果 |
| --- | --- |
| Android：7 个解析测试 + 5 个端到端测试 + 17 个异常与超时测试（`gradle :cyllocalproxy:testDebugUnitTest`，JVM） | ✅ 全部通过。端到端测试在 127.0.0.1 上起真实服务，用只有代理映射才能解析的域名（`*.cyl.invalid` / `api.cyl.test`）：CONNECT 隧道、明文 HTTP 改写、未知域名返回 502、重启复用端口，以及 **HTTPS：TLS 服务端收到的 SNI 是 `api.cyl.test`，客户端开启主机名校验后握手成功** |
| Android：AAR 构建并发布到 `Binaries/android/maven` | ✅ |
| Android：WebView + `ProxyController` | ✅ Android 15 模拟器（WebView 124），2026-12-15；真机未验证 |
| iOS：请求解析与映射表（`CYLProxyRequestHead`、`CYLProxyHostTable`），8 个 XCTest | ✅ 在 Linux 的 Swift 6.1.2 上通过 |
| iOS：Network.framework 部分 | ✅ Xcode 27.2 编译；iOS 27.2 模拟器上经代理的 `WKWebView` 请求通过（`URLSession` 经代理的用例已删除，`verify-ios` 不再覆盖）。前后台重建、真机未验证。iOS 17.5 与 26.5 模拟器上经代理的 `WKWebView` 页面也通过（26.5 上偶发 WebKit 页面不 finish，有无代理都一样，故 iOS 26 的两个 WebKit 用例跳过，公网用例 `CYL_TEST_LIVE=1` 在 iOS 26 运行）；**没有在真机上测试**。 / On iOS 17.5 and 26.5 simulators a `WKWebView` page through the proxy passes too (on 26.5 WebKit sometimes never finishes a page, with and without the proxy, so the two WebKit cases are skipped on iOS 26 and the public-host case with `CYL_TEST_LIVE=1` runs there); **no real iPhone was tested**. |

复现：`scripts/verify-ios/run.sh <模拟器 UDID>`、`scripts/verify-android/run.sh <emulator serial>`。仍需真机：WebSocket、带 body 的 POST、Cookie、前后台切换、HTTPDNS 映射更新。
