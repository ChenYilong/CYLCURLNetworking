// [EN] The Cronet engine (trait `Cronet`). Cronet has no `URLProtocol`, logging hook or per-request switches, so those
// requirements throw `unsupported`; so does `configure(_:)` for settings Cronet cannot honour.
// [CN] Cronet 引擎（trait `Cronet`）。Cronet 没有 `URLProtocol`、日志接口与单请求开关，这些要求抛出 `unsupported`；
// `configure(_:)` 遇到 Cronet 无法实现的配置同样抛错。
#if Cronet
import Foundation
import CYLCronet

public enum CYLCronetEngine: CYLNetworkEngineProtocol {
    public static let name = "Cronet"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _resolver: (any CYLNetworkDNSResolving)?

    /// [EN] Cronet's defaults: no connect timeout of its own, no cache. / [CN] Cronet 的默认值：无单独连接超时，无缓存。
    public static func makeConfiguration() -> any CYLNetworkEngineConfiguration {
        let configuration = CYLNetworkConfiguration()
        configuration.connectTimeoutInterval = nil
        configuration.isCacheEnabled = false
        return configuration
    }

    /// [EN] The configuration properties Cronet cannot honour, by name. / [CN] Cronet 无法实现的配置属性名。
    public static func unsupportedFeatures(of c: any CYLNetworkEngineConfiguration) -> [String] {
        var features: [String] = []
        if c.connectTimeoutInterval != nil { features.append("connectTimeoutInterval") }
        if !c.isBuiltInGzipEnabled { features.append("isBuiltInGzipEnabled") }
        if !c.isBuiltInRedirectionEnabled { features.append("isBuiltInRedirectionEnabled") }
        if c.proxyServer != nil { features.append("proxyServer") }
        if c.isDisabledWhenUsingSystemProxy { features.append("isDisabledWhenUsingSystemProxy") }
        if c.caFilePath != nil { features.append("caFilePath") }
        if c.publicKeyPinningKeyPath != nil { features.append("publicKeyPinningKeyPath") }
        if !c.isCertificateValidationEnabled { features.append("isCertificateValidationEnabled") }
        if !c.isDomainNameVerificationEnabled { features.append("isDomainNameVerificationEnabled") }
        if c.domainAllowList != nil { features.append("domainAllowList") }
        if c.domainBlockList != nil { features.append("domainBlockList") }
        if c.urlPathBlockList != nil { features.append("urlPathBlockList") }
        if c.isCacheEnabled { features.append("isCacheEnabled") }
        if c.transactionMetricsObserver != nil { features.append("transactionMetricsObserver") }
        return features
    }

    /// [EN] Starts Cronet. Only the first start takes options, so a second call throws `alreadyStarted`.
    /// `http1` turns HTTP/2 and QUIC off, `http2` turns QUIC off, `http3` keeps both on.
    /// [CN] 启动 Cronet。只有首次启动接受选项，再次调用抛出 `alreadyStarted`。
    public static func configure(_ configuration: any CYLNetworkEngineConfiguration) throws {
        let features = unsupportedFeatures(of: configuration)
        guard features.isEmpty else { throw CYLNetworkEngineError.unsupported(engine: name, features: features) }
        guard CYLCronet.engineVersion.isEmpty else { throw CYLNetworkEngineError.alreadyStarted(engine: name) }
        let options = CYLCronetOptions()
        options.enableHttp2 = configuration.httpVersion != .http1
        options.enableQuic = configuration.httpVersion == .http3
        lock.lock()
        _resolver = configuration.dnsResolver
        lock.unlock()
        CYLCronet.start(options: options)
    }

    public static func install(into sessionConfiguration: URLSessionConfiguration,
                               configuration: any CYLNetworkEngineConfiguration) throws {
        throw unsupported("install(into:configuration:)")
    }

    public static func registerSharedSession() throws { throw unsupported("registerSharedSession()") }
    /// [EN] Nothing to undo: `registerSharedSession()` never succeeds. / [CN] 无需撤销。
    public static func unregisterSharedSession() {}

    public static var isInterceptEnabled: Bool { false }
    public static func setInterceptEnabled(_ enabled: Bool) throws { throw unsupported("setInterceptEnabled(_:)") }
    public static func setInterceptEnabled(_ enabled: Bool, for request: NSMutableURLRequest) throws {
        throw unsupported("setInterceptEnabled(_:for:)")
    }
    public static func isInterceptEnabled(for request: URLRequest) -> Bool { false }

    /// [EN] Cronet always keeps cookies in `HTTPCookieStorage.shared`. / [CN] Cronet 总是使用 `HTTPCookieStorage.shared`。
    public static var isBuiltInCookieStorageEnabled: Bool { true }
    public static func setBuiltInCookieStorageEnabled(_ enabled: Bool) throws {
        if !enabled { throw unsupported("setBuiltInCookieStorageEnabled(false)") }
    }

    public static func setUploadProgress(_ handler: @escaping CYLNetworkUploadProgressHandler,
                                         for request: NSMutableURLRequest) throws {
        throw unsupported("setUploadProgress(_:for:)")
    }

    public static var logLevel: CYLNetworkLogLevel { .off }
    public static func setLogLevel(_ level: CYLNetworkLogLevel) throws {
        if level != .off { throw unsupported("setLogLevel(_:)") }
    }
    public static func setLogHandler(_ handler: CYLNetworkLogHandler?) throws {
        if handler != nil { throw unsupported("setLogHandler(_:)") }
    }

    /// [EN] The `resolve` header (see `CYLSNI`) for the resolver's answer, or nil. / [CN] 由解析结果生成 `resolve` 头部。
    static func resolveHeader(for url: URL?, resolver: (any CYLNetworkDNSResolving)?) -> String? {
        guard let resolver, let url, let host = url.host, let port = url.port ?? defaultPort(url.scheme),
              let addresses = resolver.resolve(domain: host), !addresses.isEmpty else { return nil }
        return addresses.map { address in
            let target = address.contains(":") && !address.hasPrefix("[") ? "[\(address)]" : address
            return "\(host):\(port):\(target)"
        }.joined(separator: ",")
    }

    private static func defaultPort(_ scheme: String?) -> Int? {
        switch scheme?.lowercased() {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }

    /// [EN] Needs `configure(_:)` (or `CYLCronet.start(options:)`) first. A request that already has a `resolve` header
    /// keeps it. / [CN] 需先调用 `configure(_:)`。请求已带 `resolve` 头部时保留原值。
    public static func data(for request: URLRequest, completion: @escaping @Sendable (Data?, Int, Error?) -> Void) {
        var headers = request.allHTTPHeaderFields ?? [:]
        let hasResolve = headers.keys.contains { $0.caseInsensitiveCompare(CYLSNI.resolveHeader) == .orderedSame }
        lock.lock()
        let resolver = _resolver
        lock.unlock()
        if !hasResolve, let value = resolveHeader(for: request.url, resolver: resolver) {
            headers[CYLSNI.resolveHeader] = value
        }
        CYLCronet.request(url: request.url?.absoluteString ?? "", method: request.httpMethod ?? "GET",
                          headers: headers, body: request.httpBody) { response, error in
            completion(response?.body, response?.status ?? 0, error)
        }
    }
}
#endif
