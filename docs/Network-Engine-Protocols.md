# Wrapper protocols over the engines / 引擎封装层协议

[EN] Review requirement for [pull request 19](https://github.com/ChenYilong/CYLCURLNetworking/pull/19): the iOS wrapper layer
(`CYLNetworkEngine`) gets protocols that cover every CYLCurl interface in CYLWebViewController's
[`docs/nativevsweb.md`](https://github.com/ChenYilong/CYLWebViewController/blob/feat/dual-network-schemes/docs/nativevsweb.md)
("使用CYLCurl" section). The app writes against the protocols only; the trait (`libcurl` or `Cronet`) picks the conforming type.
[CN] 针对 PR 19 的 review 要求：iOS 封装层（`CYLNetworkEngine`）以面向协议的方式新增接口，完整覆盖 CYLWebViewController
`docs/nativevsweb.md` 中「使用CYLCurl」一节列出的全部 CYLCurl 接口。App 只依赖协议，由 trait（`libcurl` 或 `Cronet`）决定遵循协议的具体类型。

Status / 状态: requirement only, no code on this branch. / 仅为需求，本分支无代码。

## Today / 现状

[EN] `CYLNetworkEngine` is an `enum` with `name` and `data(for:completion:)`; it installs `CYLCurlConfiguration.default()` into a
private ephemeral session. None of the note's settings can be reached through it: an app that needs HTTPDNS, timeouts, pinning or
metrics has to import `CYLCurl` or `CYLCronet` directly, which breaks switching by trait.
[CN] `CYLNetworkEngine` 是只有 `name` 与 `data(for:completion:)` 的 `enum`，内部用默认配置。笔记中的配置都无法经由它设置：
需要 HTTPDNS、超时、证书固定或性能指标的 App 只能直接 import `CYLCurl` 或 `CYLCronet`，trait 切换因此失效。

## Coverage table / 覆盖表

[EN] Column "CYLCurl (PR 19)" is the Swift API on `feat/libcurl-engine` at `f11ca6e`. Every row needs a protocol requirement; a
requirement the Cronet engine cannot meet throws or reports `unsupported`, never silently does nothing.
[CN] 「CYLCurl (PR 19)」列为 `feat/libcurl-engine` 分支 `f11ca6e` 的 Swift API。每一行都需要协议要求；Cronet 无法支持的要求须抛错或返回
`unsupported`，不得静默忽略。

| # | Note interface / 笔记接口 | CYLCurl (PR 19) | Wrapper today / 封装层现状 | Protocol requirement / 协议要求 |
|:---|:---|:---|:---|:---|
| 1 | `installIntoSessionConfiguration:withConfiguration:` | `CYLCurlProtocol.install(into:with:)` | private session only / 仅内部 session | `CYLNetworkEngineProtocol.install(into:configuration:)` |
| 2 | `registerCurlProtocol` / `unregisterCurlProtocol` | `register()` / `unregisterCurlProtocol()` | missing / 缺失 | `registerSharedSession()` / `unregisterSharedSession()` |
| 3 | `CYLCurlProtocolDNSResolver.resolveDomain:` + `config.dnsResolver` | present / 已有 | missing | `CYLNetworkDNSResolving` (Cronet: `hostMappings`) |
| 4 | `httpVersion` (HTTP1 / HTTP2 / HTTP3) | `HTTPVersion` | missing | `httpVersion` (Cronet: HTTP/2 + QUIC flags) |
| 5 | `setRequestInterceptEnabled:` / `isRequestInterceptEnabled` | present | missing | `isInterceptEnabled { get set }` |
| 6 | `setRequestInterceptEnabled:forRequest:` / `isRequestInterceptEnabledForRequest:` | present | missing | `setInterceptEnabled(_:for:)`, `isInterceptEnabled(for:)` |
| 7 | `caFilePath` | present | missing | `caFilePath` |
| 8 | `setBuiltInCookieStorageEnabled:` | **missing in CYLCurl** (cookie storage is always on) / CYLCurl 也缺失 | missing | `isBuiltInCookieStorageEnabled { get set }`, after CYLCurl adds it |
| 9 | `connectTimeoutInterval` (default 2.5 s) | present | missing | `connectTimeoutInterval` |
| 10 | `setUploadProgressUpdateBlockForRequest:` | `setUploadProgressUpdateBlockFor(_:uploadProgressUpdateBlock:)` | missing | `setUploadProgress(_:for:)` |
| 11 | `transactionMetricsObserver`, `CYLCurlTransactionMetrics` | present | missing | `CYLNetworkTransactionMetrics` protocol + observer |
| 12 | `setLogLevel:` / `currentLogLevel` | present | missing | `CYLNetworkLogging.logLevel` |
| 13 | `setLogHandler:` (level, component, message) | present | missing | `CYLNetworkLogging.setLogHandler(_:)` |
| 14 | `domainWhiteList` / `domainBlackList` | present | missing | `domainAllowList` / `domainBlockList` |
| 15 | `urlPathBlackList`, `setHijackUrlPathBlackList:` | present | missing | `urlPathBlockList` (exact, `/*`, `/**`) |
| 16 | `enableBuiltInGzip` | present | missing | `isBuiltInGzipEnabled` |
| 17 | `enableBuiltInRedirection` | present | missing | `isBuiltInRedirectionEnabled` |
| 18 | `publicKeyPinningKeyPath` | present | missing | `publicKeyPinningKeyPath` |
| 19 | `certificateValidationEnabled` / `domainNameVerificationEnabled` | present | missing | both, default `true` |
| 20 | `proxyServer` / `disabledWhenUsingSystemProxy` | present | missing | `proxyServer`, `isDisabledWhenUsingSystemProxy` |
| 21 | `cacheEnabled` | present | missing | `isCacheEnabled` |

## Protocol shape / 协议形态

[EN] A sketch for the review, not a fixed API. Names follow `code.md`: `CYL` prefix, Objective-C names kept with `@objc(...)`.
[CN] 供 review 参考的草图，非最终 API。命名遵循 `code.md`：`CYL` 前缀，用 `@objc(...)` 保留 Objective-C 名称。

```swift
public protocol CYLNetworkDNSResolving: AnyObject { func resolve(domain: String) -> [String]? }       // row 3

public protocol CYLNetworkTransactionMetrics {                                                         // row 11
    var request: URLRequest? { get }; var response: URLResponse? { get }
    var fetchStartDate: Date? { get } /* … all timestamps, addresses, ports, protocol name … */
    var usedCustomDNSResolverResult: Bool { get }
}

public protocol CYLNetworkEngineConfiguration: AnyObject {                                             // rows 3, 4, 7–9, 14–21
    var httpVersion: CYLNetworkHTTPVersion { get set }
    var connectTimeoutInterval: TimeInterval { get set }
    var dnsResolver: CYLNetworkDNSResolving? { get set }
    var transactionMetricsObserver: ((URLRequest, Bool, Error?, CYLNetworkTransactionMetrics) -> Void)? { get set }
    // … every remaining row of the table
}

public protocol CYLNetworkLogging { static var logLevel: CYLNetworkLogLevel { get set }                // rows 12–13
    static func setLogHandler(_ handler: ((CYLNetworkLogLevel, String, String) -> Void)?) }

public protocol CYLNetworkEngineProtocol: CYLNetworkLogging {                                          // rows 1, 2, 5, 6, 10
    static var name: String { get }
    static func makeConfiguration() -> CYLNetworkEngineConfiguration
    static func install(into sessionConfiguration: URLSessionConfiguration, configuration: CYLNetworkEngineConfiguration) throws
    static func registerSharedSession(); static func unregisterSharedSession()
    static var isInterceptEnabled: Bool { get set }
    static func setInterceptEnabled(_ enabled: Bool, for request: NSMutableURLRequest)
    static func isInterceptEnabled(for request: URLRequest) -> Bool
    static func setUploadProgress(_ block: @escaping (URLRequest, Int64, Int64, Int64) -> Void, for request: NSMutableURLRequest)
    static func data(for request: URLRequest, completion: @escaping @Sendable (Data?, Int, Error?) -> Void)
}

// The trait picks the conforming type; the app uses only the protocol. / 由 trait 选择具体类型，App 只用协议。
public typealias CYLNetworkEngineCurrent = /* CYLCurlEngine (libcurl) or CYLCronetEngine (Cronet) */
```

## Acceptance / 验收

- [ ] Every row of the coverage table reachable through the protocols, without `import CYLCurl` or `import CYLCronet`. / 覆盖表每一行都可只经协议调用。
- [ ] `CYLCurlEngine` and `CYLCronetEngine` both conform; Cronet gaps throw or report `unsupported`, listed in `Network-Engines.md`. / 两个引擎都遵循协议，Cronet 不支持的项有明确报错并写入文档。
- [ ] Row 8 added to CYLCurl itself (`setBuiltInCookieStorageEnabled`), then to the protocol. / 先在 CYLCurl 补齐第 8 行，再进协议。
- [ ] A test per row through the protocol (mock DNS resolver, metrics observer, intercept switches, path block list). / 每行经协议各有测试。
- [ ] `Network-Engines.md` and `README.md` show the protocol API. / 文档同步。
