# CYLCURLNetworking (Swift, iOS 15+)

用 Alamofire 的接口名写的网络库，底层直接调用 Cronet，不使用 `URLSession`，也不依赖 Alamofire。
An HTTP library with Alamofire's names that calls Cronet directly: no `URLSession`, no Alamofire dependency.

仓库根目录曾有同名的旧 Objective-C 目录 `CYLCURLNetworking/`（libcurl），已于 2026-12-15 删除，可在 [0.2.0 标签](https://github.com/ChenYilong/CYLCURLNetworking/tree/0.2.0/CYLCURLNetworking) 读到，与本库无关。
The repository root once had an unrelated Objective-C directory of the same name (libcurl); it was removed on 2026-12-15 and is readable at [tag 0.2.0](https://github.com/ChenYilong/CYLCURLNetworking/tree/0.2.0/CYLCURLNetworking).

## 接入 / Install

```swift
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", from: "1.101.2")
// target dependency
.product(name: "CYLCURLNetworking", package: "CYLCURLNetworking")
```

```swift
import CYLCURLNetworking

let options = CYLCronetOptions()                       // 可选 / optional
options.hostMappings = ["api.example.com": "203.0.113.10"]   // 全局 IP 直连 / engine-wide
CYLCronet.start(options: options)

AF.request("https://api.example.com/user", parameters: ["id": 1])
    .validate()
    .responseDecodable(of: User.self) { response in print(response.result) }

let user = try await AF.request("https://api.example.com/user").serializingDecodable(User.self).value
```

不调用 `start` 时，第一个请求用默认配置启动 Cronet；之后再调用 `start(options:)` 仍然生效。
Without `start`, the first request starts Cronet with defaults; a later `start(options:)` still applies.

## SNI / IP 直连（单个请求） / Per-request IP direct connection

写法与 [zhtut/SSURLSession](https://github.com/zhtut/SSURLSession) 的请求头相同（curl 风格）：
The same request headers as SSURLSession's readme (curl style):

```swift
AF.request("https://api.example.com/", headers: ["resolve": "api.example.com:443:203.0.113.10"])
AF.request("https://api.example.com/", headers: ["connectTo": "api.example.com:443:203.0.113.10:8443"])

// 类型安全写法 / typed
AF.request(url, headers: [.resolve(host: "api.example.com", ip: "203.0.113.10")])
AF.request(url, headers: [.connectTo(host: "api.example.com", ip: "2001:db8::1", ipPort: 8443)])
```

- SNI 与证书校验仍用 URL 里的域名；目标 IP 上的服务器必须持有该域名的证书。
  SNI and the certificate check keep the URL's host; the server at the IP needs a certificate for it.
- 这两个头不会发给服务器；格式错误时请求以 `NSURLErrorBadURL` 结束。
  Neither header is sent; an invalid value fails the request with `NSURLErrorBadURL`.
- 端口要与 URL 的端口一致。IPv6 用方括号。多条用逗号分隔。请求的条目优先于全局映射。
  The port must be the URL's. IPv6 in brackets. Commas separate entries. A request's entry wins over the global map.
- 每组不同的规则对应一个 Cronet 引擎（最多缓存 8 组），首个请求要新建连接。IP 频繁变化时开销较大。
  Each distinct rule set has its own engine (8 cached) and new connections, so fast-changing IPs cost more.

## 与 Alamofire 的对照 / Map to Alamofire

“一致”指名称和用法相同，改 `import` 即可。表中测试项在 iOS 模拟器上跑过（`scripts/verify-ios`）。
"Same" means same name and use. Tested items ran on an iOS simulator (`scripts/verify-ios`).

| 接口 / API | 状态 / State | 说明 / Notes |
|:---|:---|:---|
| `AF`, `Session`, `request`（字典参数、`Encodable`、`URLRequestConvertible`） | 一致，已测 / same, tested | 含直接传 `URLRequest` / including a ready `URLRequest` |
| `HTTPMethod`, `HTTPHeaders`, `URLEncoding`, `JSONEncoding`, `JSONParameterEncoder`, `URLEncodedFormParameterEncoder` | 一致 / same | 表单编码只支持默认的数组与布尔写法 / default array and bool style only |
| `upload`（`Data`、文件、multipart） | 一致，已测 / same, tested | 请求体整体在内存；文件用内存映射 / body in memory, files mapped |
| `download(to:)` | 一致，已测 / same, tested | 不支持断点续传 / no resume data |
| `responseData` / `String` / `Decodable`, `serializing…` | 一致，已测 / same, tested | 没有 `responseStream`、`responseJSON` |
| `validate`, `AFError` | 常用部分一致 / common cases | 枚举分支比 Alamofire 少 / fewer cases |
| `uploadProgress`, `downloadProgress`, `cancel` | 一致，已测 / same, tested | 压缩响应没有总长度 / no total for compressed bodies |
| `RequestInterceptor`, `RetryPolicy`, `Redirector` | 一致，已测 / same, tested | `Interceptor` 不含闭包式适配器 / no closure adapters |
| Cookie | 使用 `HTTPCookieStorage`，已测 / tested | |
| `Session(configuration:)` | **类型不同** / different type | `SessionConfiguration`：超时、附加头、Cookie、`engine` / timeout, extra headers, cookies, `engine` |
| `ServerTrustManager`（证书锁定） | **不支持 / unsupported** | 证书按系统信任库校验，不能锁定 / system trust only, no pinning |
| HTTP 缓存、`cacheResponse` | 不支持 / unsupported | |
| `URLCredential` 认证挑战 | 不支持 / unsupported | 只有 Basic：`authenticate(username:password:)` |
| 流式请求、WebSocket、后台下载、`metrics`, `EventMonitor`, `NetworkReachabilityManager` | 不支持 / unsupported | |
| `cURLDescription`, `suspend` / `resume`, `request.task` | 不支持 / unsupported | |

**Engine (`SessionConfiguration.engine`) / 引擎：** `.cronet` is the default and nothing changes for existing apps; `.libcurl` is opt-in per `Session` (`var configuration = SessionConfiguration(); configuration.engine = .libcurl`). `.libcurl` sends through CYLCurl, so it needs the package trait `libcurl` (on by default; without it a request fails with `NSURLErrorUnsupportedURL`), and it follows what the app set with `CYLNetworkEngine.configure(_:)` (host mapping, CA file, pinning, proxy), also when it is called after the first request. Redirects, cookies, retries, validation and progress stay in `Request`, so they behave the same on both engines. Differences: per-request `resolve` / `connectTo` headers are Cronet-only (with libcurl such a request fails with `NSURLErrorUnsupportedURL`; use the engine-wide mapping), `URLError.chromiumErrorCode` is nil, there is no HTTP/3 with libcurl on iOS (Secure Transport has no QUIC). `.libcurl` also sends an `x-cylcurl-version: <version>` header on every request and, when the request has no `User-Agent`, `User-Agent: CYLCurl/<version>` (`CYLCurlProtocol+RequestSetup.swift` lines 137-152; the version is `kCYLCurlSDKVersion`, 1.5.7 now; with Cronet the `User-Agent` is Cronet's, set by `CYLCronetOptions.userAgent`); and for an `http://` URL it offers an upgrade to h2c (`Connection: Upgrade, HTTP2-Settings`, `Upgrade: h2c`, `HTTP2-Settings`), which Cronet does not. The h2c offer is libcurl's behaviour for `CURL_HTTP_VERSION_2_0` on a cleartext URL: a local socket showed it for the system `curl --http2`, not for CYLCurl itself. Cookies are read from and written to the session's `httpCookieStorage` only, as with Cronet (`HTTPCookieStorage.shared` is not touched unless the session uses it). The libcurl library is linked into `CYLCURLNetworking` while the trait is on. Decision: the owner chose option A on PR 29 (default stays Cronet, libcurl opt-in). / 默认 `.cronet`，现有 App 不受影响；`.libcurl` 按 `Session` 主动选择，经 CYLCurl 发送，需要 `libcurl` trait（默认开启），并沿用 `CYLNetworkEngine.configure(_:)` 的设置。重定向、Cookie、重试、校验与进度仍由 `Request` 处理。差异：单请求的 `resolve` / `connectTo` 头只对 Cronet 有效；iOS 上 libcurl 没有 HTTP/3；`.libcurl` 还会在每个请求上发送 `x-cylcurl-version` 头，请求没有 `User-Agent` 时发送 `User-Agent: CYLCurl/<版本>`（Cronet 用自己的 `User-Agent`，由 `CYLCronetOptions.userAgent` 设置），对 `http://` 地址还会提出升级到 h2c（`Upgrade: h2c`），Cronet 不会。所有者在 PR 29 选择方案 A。

## 错误 / Errors

网络失败是 `AFError.sessionTaskFailed(URLError)`；`URLError.chromiumErrorCode` 给出 Chromium 错误码
（`-105` 域名解析失败，`-200` 证书域名不符）。
A network failure is `AFError.sessionTaskFailed(URLError)`; `URLError.chromiumErrorCode` is Chromium's code.

## 响应头 / Response headers

重复的响应头用 `, ` 连接。两个 `Set-Cookie`（其中一个的 `Expires` 带逗号）经重定向保存，已测。
Repeated headers are joined with `, `. Two `Set-Cookie` headers, one with a comma in `Expires`, are kept (tested).
