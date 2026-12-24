// [EN] The libcurl engine (trait `libcurl`, the default): every requirement maps to CYLCurl.
// [CN] libcurl 引擎（trait `libcurl`，默认）：每个协议要求都对应到 CYLCurl。
#if libcurl && !Cronet
import Foundation
@_spi(CYLCURLNetworking) import CYLCurl

extension CYLCurlTransactionMetrics: CYLNetworkTransactionMetrics {}

public enum CYLCurlEngine: CYLNetworkEngineProtocol {
    public static let name = "libcurl"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _session: URLSession?
    // The default configuration object `_session` was made from, nil after `configure(_:)`: that session is kept. A setter
    // replaces the default, so a session made from the default is renewed when the default is another object.
    nonisolated(unsafe) private static var _sessionBase: CYLCurlConfiguration?

    // [EN] The private session of `data(for:)`, made from the last `configure(_:)`. / [CN] `data(for:)` 使用的内部 session，来自最近一次 `configure(_:)`。
    private static func makeSession(_ configuration: CYLCurlConfiguration) -> URLSession {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: sessionConfiguration, with: configuration)
        let id = sessionConfiguration.httpAdditionalHeaders?["X-CYLCurl-Config-ID"] as? String
        return URLSession(configuration: sessionConfiguration, delegate: ConfigurationRemover(id: id), delegateQueue: nil)
    }

    /// The configuration a private session installed is removed when the session has ended.
    private final class ConfigurationRemover: NSObject, URLSessionDelegate, Sendable {
        let id: String?
        init(id: String?) { self.id = id }
        func urlSession(_: URLSession, didBecomeInvalidWithError _: Error?) {
            if let id { CYLCurlProtocol.removeConfiguration(forID: id) }
        }
    }

    public static func makeConfiguration() -> any CYLNetworkEngineConfiguration {
        CYLNetworkConfiguration()
    }

    /// [EN] The `CYLCurlConfiguration` for a wrapper configuration. / [CN] 由封装层配置生成 `CYLCurlConfiguration`。
    public static func curlConfiguration(from configuration: any CYLNetworkEngineConfiguration) -> CYLCurlConfiguration {
        let curl = CYLCurlConfiguration.defaultConfiguration()
        switch configuration.httpVersion {
        case .http1: curl.httpVersion = .HTTP1
        case .http2: curl.httpVersion = .HTTP2
        case .http3: curl.httpVersion = .HTTP3
        }
        if let interval = configuration.connectTimeoutInterval { curl.connectTimeoutInterval = interval }
        curl.enableBuiltInGzip = configuration.isBuiltInGzipEnabled
        curl.enableBuiltInRedirection = configuration.isBuiltInRedirectionEnabled
        if let resolver = configuration.dnsResolver {
            curl.dnsResolveHandler = { domain in
                guard let addresses = resolver.resolve(domain: domain), !addresses.isEmpty else { return nil }
                return addresses.joined(separator: ",")
            }
        }
        curl.proxyServer = configuration.proxyServer
        curl.disabledWhenUsingSystemProxy = configuration.isDisabledWhenUsingSystemProxy
        curl.caFilePath = configuration.caFilePath
        curl.publicKeyPinningKeyPath = configuration.publicKeyPinningKeyPath
        curl.certificateValidationEnabled = configuration.isCertificateValidationEnabled
        curl.domainNameVerificationEnabled = configuration.isDomainNameVerificationEnabled
        curl.domainWhiteList = configuration.domainAllowList
        curl.domainBlackList = configuration.domainBlockList
        curl.urlPathBlackList = configuration.urlPathBlockList
        curl.cacheEnabled = configuration.isCacheEnabled
        if let observer = configuration.transactionMetricsObserver {
            curl.transactionMetricsObserver = { request, success, error, metrics in observer(request, success, error, metrics) }
        }
        return curl
    }

    public static func configure(_ configuration: any CYLNetworkEngineConfiguration) throws {
        let curl = curlConfiguration(from: configuration)
        CYLCurlProtocol.setDefaultConfiguration(curl)
        let made = makeSession(curl)
        lock.lock()
        let old = _session
        _session = made
        _sessionBase = nil
        lock.unlock()
        old?.finishTasksAndInvalidate()
    }

    public static func install(into sessionConfiguration: URLSessionConfiguration,
                               configuration: any CYLNetworkEngineConfiguration) throws {
        CYLCurlProtocol.install(into: sessionConfiguration, with: curlConfiguration(from: configuration))
    }

    public static func registerSharedSession() throws { CYLCurlProtocol.register() }
    public static func unregisterSharedSession() { CYLCurlProtocol.unregisterCurlProtocol() }

    public static var isInterceptEnabled: Bool { CYLCurlProtocol.isRequestInterceptEnabled() }
    public static func setInterceptEnabled(_ enabled: Bool) throws { CYLCurlProtocol.setRequestInterceptEnabled(enabled) }

    public static func setInterceptEnabled(_ enabled: Bool, for request: NSMutableURLRequest) throws {
        CYLCurlProtocol.setRequestInterceptEnabled(enabled, for: request)
    }
    public static func isInterceptEnabled(for request: URLRequest) -> Bool {
        CYLCurlProtocol.isRequestInterceptEnabled(for: request)
    }

    public static var isBuiltInCookieStorageEnabled: Bool { CYLCurlProtocol.isBuiltInCookieStorageEnabled() }
    public static func setBuiltInCookieStorageEnabled(_ enabled: Bool) throws {
        CYLCurlProtocol.setBuiltInCookieStorageEnabled(enabled)
    }

    public static func setUploadProgress(_ handler: @escaping CYLNetworkUploadProgressHandler,
                                         for request: NSMutableURLRequest) throws {
        CYLCurlProtocol.setUploadProgressUpdateBlockFor(request, uploadProgressUpdate: handler)
    }

    public static var logLevel: CYLNetworkLogLevel {
        CYLNetworkLogLevel(rawValue: CYLCurlProtocol.currentLogLevel().rawValue) ?? .off
    }
    public static func setLogLevel(_ level: CYLNetworkLogLevel) throws {
        CYLCurlProtocol.setLogLevel(CYLCurlLogLevel(rawValue: level.rawValue) ?? .off)
    }
    public static func setLogHandler(_ handler: CYLNetworkLogHandler?) throws {
        guard let handler else { return CYLCurlProtocol.setLogHandler(nil) }
        CYLCurlProtocol.setLogHandler { level, component, message in
            handler(CYLNetworkLogLevel(rawValue: level.rawValue) ?? .debug, component, message)
        }
    }

    /// [EN] Forgets the private session of `data(for:)` (tests only). / [CN] 丢弃 `data(for:)` 的内部 session（仅供测试）。
    @_spi(CYLCURLNetworking) public static func resetPrivateSession() {
        lock.lock()
        let old = _session
        _session = nil
        _sessionBase = nil
        lock.unlock()
        old?.finishTasksAndInvalidate()
    }

    public static func data(for request: URLRequest, completion: @escaping @Sendable (Data?, Int, Error?) -> Void) {
        // The task is made and started under the lock: a `configure(_:)` in between would invalidate the session first, and
        // a task made on an invalidated session crashes.
        CYLCurlLogger.holdingLogs { send(request, completion: completion) }
    }

    private static func send(_ request: URLRequest, completion: @escaping @Sendable (Data?, Int, Error?) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        let base = CYLCurlProtocol.defaultConfiguration()
        let current: URLSession
        if let kept = _session, _sessionBase == nil || _sessionBase === base {
            current = kept
        } else {
            current = makeSession(base)
            _session?.finishTasksAndInvalidate()
            _session = current
            _sessionBase = base
        }
        // The URL loading system would time the task out after `timeoutInterval` of silence from the protocol, and an
        // upload is silent: the task gets a long limit and CYLCurl keeps the idle time (data in either direction).
        var task = request
        if let mutable = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest {
            CYLCurlProtocol.setIdleTimeout(mutable.timeoutInterval, for: mutable)
            mutable.timeoutInterval = 7 * 24 * 3600
            task = mutable as URLRequest
        }
        current.dataTask(with: task) { data, response, error in
            completion(data, (response as? HTTPURLResponse)?.statusCode ?? 0, error)
        }.resume()
    }
}
#endif
