# Android usage / Android 使用说明

安装方式见 [cross-platform-feasibility.md](cross-platform-feasibility.md) 的“使用方式”；接口对照见 [Cross-Platform-API.md](Cross-Platform-API.md)。
Installation: the "使用方式" section there. API map: [Cross-Platform-API.md](Cross-Platform-API.md).

包 / package: `com.chenyilong:cylcronet`

已发布的 0.1.0 AAR 没有声明权限，App 需要自己声明（源码构建不需要）。 / The published 0.1.0 AAR declares no
permissions; declare them in the app (a source build does not need this):

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
```

```kotlin
// Application.onCreate
CYLCronet.start(this, CYLCronetOptions(hostMappings = mapOf("api.example.com" to "203.0.113.10")))

CYLCronet.request("https://api.example.com/ping") { response, error ->
    // 后台线程 / background thread
}
CYLCronet.setHostMappings(mapOf("api.example.com" to "203.0.113.11"))
```

- `request(url, method = "GET", headers, body, callback)` 返回 `UrlRequest`，可 `cancel()`。 / Returns a
  cancellable `UrlRequest`.
- `response.headers` 是 `Map<String, List<String>>`，不合并。 / Headers keep every value of a repeated header.
- 有 body 但没有 `Content-Type` 时发 `application/octet-stream`。 / That is the default body type.
- 跟随重定向。 / Redirects are followed.
- 未 `start` 就请求抛 `IllegalStateException`；映射含非法字符抛 `IllegalArgumentException`。 / Those are thrown before
  `start` and for an invalid mapping.
- `setHostMappings` 会重建引擎，新请求没有旧连接。 / It builds a new engine without the old connections.

WebView 流量不经过 Cronet，用 [cyllocalproxy.md](cyllocalproxy.md)。 / WebView traffic needs the local proxy.
