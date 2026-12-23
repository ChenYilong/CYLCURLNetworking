# Wrapper protocols over the engines / 引擎封装层协议

[EN] The iOS wrapper layer (`CYLNetworkEngine`) covers every CYLCurl interface in CYLWebViewController's
[`docs/nativevsweb.md`](https://github.com/ChenYilong/CYLWebViewController/blob/feat/dual-network-schemes/docs/nativevsweb.md)
("使用CYLCurl" section) through protocols. The app writes against the protocols only; the trait (`libcurl` or `Cronet`) picks
the conforming type. Requirement: the review of [pull request 19](https://github.com/ChenYilong/CYLCURLNetworking/pull/19#pullrequestreview-6385113611).
[CN] iOS 封装层（`CYLNetworkEngine`）以协议完整覆盖 CYLWebViewController `docs/nativevsweb.md`「使用CYLCurl」一节的全部 CYLCurl
接口。App 只依赖协议，由 trait（`libcurl` 或 `Cronet`）决定遵循协议的具体类型。需求来自 PR 19 的 review。

Code / 代码: `ios/Sources/CYLNetworkEngine/` (`CYLNetworkEngineProtocol.swift`, `CYLCurlEngine.swift`, `CYLCronetEngine.swift`,
`CYLSendOnlyNetworkEngine.swift`);
tests / 测试: `ios/Tests/CYLCurlTests/CYLNetworkEngineProtocolTests.swift`.

## Protocols / 协议

| Protocol / 协议 | Rows / 行 | What it holds / 内容 |
|:---|:---|:---|
| `CYLNetworkEngineProtocol` | 1, 2, 5, 6, 8, 10 | `name`, `makeConfiguration()`, `configure(_:)`, `install(into:configuration:)`, `registerSharedSession()` / `unregisterSharedSession()`, intercept switches (global and per request), built-in cookie storage, upload progress, `data(for:completion:)` |
| `CYLNetworkEngineConfiguration` (+ class `CYLNetworkConfiguration`) | 3, 4, 7, 9, 11, 14-21 | every `CYLCurlConfiguration` setting |
| `CYLNetworkDNSResolving` | 3 | `resolve(domain:) -> [String]?` (HTTPDNS) |
| `CYLNetworkTransactionMetrics` | 11 | the fields of `CYLCurlTransactionMetrics` (`URLSessionTaskTransactionMetrics`) |
| `CYLNetworkLogging` | 12, 13 | `logLevel`, `setLogLevel(_:)`, `setLogHandler(_:)` (level, component, message) |

[EN] `CYLNetworkEngine.current` (or the typealias `CYLNetworkEngineCurrent`) is `CYLCurlEngine` with the `libcurl` trait and
`CYLCronetEngine` with `Cronet`. A requirement an engine cannot meet throws `CYLNetworkEngineError.unsupported(engine:features:)`;
`configure(_:)` lists every configuration property the engine cannot honour. Start from `makeConfiguration()`: it holds the
engine's defaults, which pass `configure(_:)`. The protocols are Swift only (static requirements are not visible to Objective-C).
[CN] `CYLNetworkEngine.current`（或 `CYLNetworkEngineCurrent`）在 `libcurl` trait 下为 `CYLCurlEngine`，在 `Cronet` 下为 `CYLCronetEngine`。
引擎无法支持的要求抛出 `CYLNetworkEngineError.unsupported(engine:features:)`，`configure(_:)` 列出所有无法实现的配置属性。
请从 `makeConfiguration()` 开始：其中是该引擎的默认值，可直接通过 `configure(_:)`。协议仅限 Swift（静态要求在 Objective-C 中不可见）。

## Coverage table / 覆盖表

| # | Note interface / 笔记接口 | Wrapper / 封装层 | libcurl | Cronet |
|:---|:---|:---|:---|:---|
| 1 | `installIntoSessionConfiguration:withConfiguration:` | `install(into:configuration:)` | yes | unsupported (no `URLProtocol`) |
| 2 | `registerCurlProtocol` / `unregisterCurlProtocol` | `registerSharedSession()` / `unregisterSharedSession()` | yes | unsupported |
| 3 | `CYLCurlProtocolDNSResolver`, `dnsResolver` | `dnsResolver: CYLNetworkDNSResolving?` | yes (new `CYLCurlConfiguration.dnsResolveHandler`) | yes: a `resolve` header per request (`CYLSNI`) |
| 4 | `httpVersion` | `httpVersion: CYLNetworkHTTPVersion` | yes | yes: `http1` turns HTTP/2 and QUIC off, `http2` QUIC off, `http3` both on |
| 5 | `setRequestInterceptEnabled:` / `isRequestInterceptEnabled` | `setInterceptEnabled(_:)`, `isInterceptEnabled` | yes | unsupported |
| 6 | `setRequestInterceptEnabled:forRequest:` / `isRequestInterceptEnabledForRequest:` | `setInterceptEnabled(_:for:)`, `isInterceptEnabled(for:)` | yes | unsupported |
| 7 | `caFilePath` | `caFilePath` | yes | unsupported |
| 8 | `setBuiltInCookieStorageEnabled:` | `setBuiltInCookieStorageEnabled(_:)`, `isBuiltInCookieStorageEnabled` | yes (new in CYLCurl) | always on; `false` unsupported |
| 9 | `connectTimeoutInterval` | `connectTimeoutInterval: TimeInterval?` (nil = engine default) | yes (nil: libcurl's own 2.5 s; the `.libcurl` session of `CYLCURLNetworking` uses 30 s unless a value is assigned) | unsupported unless nil |
| 10 | `setUploadProgressUpdateBlockForRequest:` | `setUploadProgress(_:for:)` | yes | unsupported |
| 11 | `transactionMetricsObserver`, `CYLCurlTransactionMetrics` | `transactionMetricsObserver`, `CYLNetworkTransactionMetrics` | yes | unsupported |
| 12 | `setLogLevel:` / `currentLogLevel` | `setLogLevel(_:)`, `logLevel` | yes | `.off` only |
| 13 | `setLogHandler:` | `setLogHandler(_:)` | yes | `nil` only |
| 14 | `domainWhiteList` / `domainBlackList` | `domainAllowList` / `domainBlockList` | yes | unsupported |
| 15 | `urlPathBlackList` | `urlPathBlockList` | yes | unsupported |
| 16 | `enableBuiltInGzip` | `isBuiltInGzipEnabled` | yes | always on; `false` unsupported |
| 17 | `enableBuiltInRedirection` | `isBuiltInRedirectionEnabled` | yes | always on; `false` unsupported |
| 18 | `publicKeyPinningKeyPath` | `publicKeyPinningKeyPath` | yes | unsupported |
| 19 | `certificateValidationEnabled` / `domainNameVerificationEnabled` | `isCertificateValidationEnabled` / `isDomainNameVerificationEnabled` | yes | always on; `false` unsupported |
| 20 | `proxyServer` / `disabledWhenUsingSystemProxy` | `proxyServer` / `isDisabledWhenUsingSystemProxy` | yes | unsupported |
| 21 | `cacheEnabled` | `isCacheEnabled` | yes | no cache; `true` unsupported (default `false`) |

[EN] Cronet takes its options once: `CYLCronetEngine.configure(_:)` throws `alreadyStarted` after Cronet has started.
[CN] Cronet 只接受一次选项：启动后再调用 `CYLCronetEngine.configure(_:)` 会抛出 `alreadyStarted`。

## Changes in CYLCurl / CYLCurl 的改动

- `CYLCurlProtocol.setBuiltInCookieStorageEnabled(_:)` / `isBuiltInCookieStorageEnabled()` (row 8; global, on by default). / 内置 Cookie 存储开关。
- `CYLCurlConfiguration.dnsResolveHandler`: a closure resolver, used when `dnsResolver` is nil, so the wrapper can pass an instance. / 闭包形式的 DNS 解析器。
- `CYLCurlProtocol.setDefaultConfiguration(_:)`: the configuration of `sharedSession` interception. / 替换默认配置。

## Verification / 验证

- [x] The wrapper type-checks with Swift 6.1.2 on Linux for no trait, `libcurl`, `Cronet` and both, and the tests type-check for `libcurl` and `Cronet`, against stub `CYLCurl` / `CYLCronet` modules with the real signatures (2026-12-17). / 已在 Linux 上用桩模块完成类型检查。
- [x] Built for iOS (Xcode 27.2), tests included, and `CYLNetworkEngineProtocolTests` passed 10 of 10 with `libcurl` on an iOS 26.1 simulator at the default timeouts (2026-12-17, commit 86ed6ca; the later refactor does not touch the libcurl engine). / 已在 iOS 模拟器上编译并通过 libcurl 测试。
- [x] With the `Cronet` trait the `CYLCronetEngine` tests passed, and one request with a `dnsResolver` returned 200 from a local TLS server, with the right SNI and no `resolve` header on the wire. The package's own trait default was switched in a scratch copy to run its tests. / Cronet 测试通过，带 `dnsResolver` 的本地请求返回 200。
- [x] With no trait the package builds for iOS. / 不选 trait 时可编译。
- Row 14, libcurl: a domain entry matches that host and its subdomains (`a.example` does not match `nota.example`); `.a.example` matches subdomains only. / 域名条目匹配该主机及其子域名（`a.example` 不匹配 `nota.example`）；`.a.example` 只匹配子域名。
- Network tests use a local server by default: run `scripts/verify-ios/unit.sh <simulator UDID>`. `CYL_TEST_LIVE=1` uses example.com and httpbin.org instead and adds the pinning and expired-certificate cases (20 s connect timeout). / 网络测试默认请求本机服务器（`scripts/verify-ios/unit.sh <模拟器 UDID>`）；`CYL_TEST_LIVE=1` 改用 example.com 与 httpbin.org，并运行 pinning 与过期证书用例。
