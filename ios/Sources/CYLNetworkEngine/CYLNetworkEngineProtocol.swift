// [EN] The protocols the app writes against. The package trait picks the conforming engine (`CYLNetworkEngineCurrent`).
// Every requirement covers one interface of CYLCurl (docs/Network-Engine-Protocols.md, rows 1-21). An engine that cannot
// meet a requirement throws `CYLNetworkEngineError.unsupported`; it never ignores a setting.
// [CN] App 只依赖这里的协议，由 package trait 决定遵循协议的引擎（`CYLNetworkEngineCurrent`）。每个要求对应 CYLCurl 的一项接口
// （docs/Network-Engine-Protocols.md 第 1-21 行）。引擎无法支持的要求抛出 `CYLNetworkEngineError.unsupported`，不会静默忽略。
import Foundation

/// [EN] HTTP version (row 4). `http2` falls back to HTTP/1.1; `http3` falls back to HTTP/2 or HTTP/1.1.
/// [CN] HTTP 版本（第 4 行）。`http2` 协商失败退回 HTTP/1.1；`http3` 退回 HTTP/2 或 HTTP/1.1。
public enum CYLNetworkHTTPVersion: Int, Sendable {
    case http1 = 0
    case http2 = 1
    case http3 = 2
}

/// [EN] Log level (row 12). / [CN] 日志级别（第 12 行）。
public enum CYLNetworkLogLevel: Int, Sendable {
    case off = 0
    case error = 1
    case info = 2
    case debug = 3
}

/// [EN] (level, component such as `EC-DNS`, message). Called on the thread that logs.
/// [CN] （级别、组件如 `EC-DNS`、消息），在产生日志的线程上调用。
public typealias CYLNetworkLogHandler = (CYLNetworkLogLevel, String, String) -> Void

/// [EN] (request, bytes sent, total bytes sent, total bytes expected to send). / [CN] 上传进度回调。
public typealias CYLNetworkUploadProgressHandler = (URLRequest, Int64, Int64, Int64) -> Void

/// [EN] (request, success, error, metrics), once per finished request. / [CN] 每个请求结束时回调一次。
public typealias CYLNetworkTransactionMetricsObserver = (URLRequest, Bool, Error?, any CYLNetworkTransactionMetrics) -> Void

/// [EN] An error of the wrapper itself. / [CN] 封装层自身的错误。
public enum CYLNetworkEngineError: Error, Equatable, CustomStringConvertible {
    /// [EN] The engine cannot do this; `features` names the requirements or configuration properties.
    /// [CN] 引擎不支持；`features` 为对应的协议要求或配置属性名。
    case unsupported(engine: String, features: [String])
    /// [EN] The engine takes its options once, at its first start (Cronet). / [CN] 引擎只在首次启动时接受选项（Cronet）。
    case alreadyStarted(engine: String)

    public var description: String {
        switch self {
        case let .unsupported(engine, features): return "\(engine) does not support: \(features.joined(separator: ", "))"
        case let .alreadyStarted(engine): return "\(engine) has already started; its options cannot change"
        }
    }
}

/// [EN] HTTPDNS (row 3): the addresses for a domain, IPv4 and IPv6 together, or nil for the system DNS.
/// Called on a network thread, so it must not block for long.
/// [CN] HTTPDNS（第 3 行）：返回域名对应的 IPv4 与 IPv6 地址，返回 nil 使用系统 DNS。在网络线程调用，不应长时间阻塞。
public protocol CYLNetworkDNSResolving: AnyObject {
    func resolve(domain: String) -> [String]?
}

/// [EN] Metrics of one request (row 11), the fields of `URLSessionTaskTransactionMetrics`. TLS fields may be nil.
/// [CN] 单个请求的性能指标（第 11 行），对应 `URLSessionTaskTransactionMetrics`。TLS 字段可能为空。
public protocol CYLNetworkTransactionMetrics: AnyObject {
    var request: URLRequest? { get }
    var response: URLResponse? { get }
    var fetchStartDate: Date? { get }
    var domainLookupStartDate: Date? { get }
    var domainLookupEndDate: Date? { get }
    var connectStartDate: Date? { get }
    var secureConnectionStartDate: Date? { get }
    var secureConnectionEndDate: Date? { get }
    var connectEndDate: Date? { get }
    var requestStartDate: Date? { get }
    var requestEndDate: Date? { get }
    var responseStartDate: Date? { get }
    var responseEndDate: Date? { get }
    var networkProtocolName: String? { get }
    var proxyConnection: Bool { get }
    var reusedConnection: Bool { get }
    var requestHeaderBytesSent: Int { get }
    var requestBodyBytesSent: Int { get }
    var responseHeaderBytesReceived: Int { get }
    var responseBodyBytesReceived: Int { get }
    var localAddress: String? { get }
    var localPort: Int { get }
    var remoteAddress: String? { get }
    var remotePort: Int { get }
    var tlsProtocolVersion: String? { get }
    var tlsCipherSuite: String? { get }
    var usedCustomDNSResolverResult: Bool { get }
}

/// [EN] The settings of `CYLCurlConfiguration` (rows 3, 4, 7, 9, 11, 14-21). Start from the engine's
/// `makeConfiguration()`: it holds that engine's defaults.
/// [CN] 对应 `CYLCurlConfiguration` 的配置（第 3、4、7、9、11、14-21 行）。请从引擎的 `makeConfiguration()` 开始，其中是该引擎的默认值。
public protocol CYLNetworkEngineConfiguration: AnyObject {
    var httpVersion: CYLNetworkHTTPVersion { get set }
    /// [EN] Seconds to connect; nil is the engine's default. / [CN] 连接超时（秒），nil 为引擎默认值。
    var connectTimeoutInterval: TimeInterval? { get set }
    var isBuiltInGzipEnabled: Bool { get set }
    var isBuiltInRedirectionEnabled: Bool { get set }
    var dnsResolver: (any CYLNetworkDNSResolving)? { get set }
    /// [EN] `[protocol://]user:password@host[:port]`; set, it is always used. / [CN] 设置后总是使用该代理。
    var proxyServer: String? { get set }
    var isDisabledWhenUsingSystemProxy: Bool { get set }
    var caFilePath: String? { get set }
    var publicKeyPinningKeyPath: String? { get set }
    var isCertificateValidationEnabled: Bool { get set }
    var isDomainNameVerificationEnabled: Bool { get set }
    /// [EN] Only these domains go through the engine. / [CN] 只拦截这些域名。
    var domainAllowList: [String]? { get set }
    /// [EN] These domains never go through the engine; checked first. / [CN] 不拦截这些域名，先于白名单检查。
    var domainBlockList: [String]? { get set }
    /// [EN] Paths never intercepted: exact, `/a/*` (one segment) or `/a/**` (any depth).
    /// [CN] 不拦截的路径：完全匹配、`/a/*`（一级）或 `/a/**`（多级）。
    var urlPathBlockList: [String]? { get set }
    var isCacheEnabled: Bool { get set }
    var transactionMetricsObserver: CYLNetworkTransactionMetricsObserver? { get set }
}

/// [EN] A configuration with libcurl's defaults. Engines change the defaults they do not share in `makeConfiguration()`.
/// [CN] 带 libcurl 默认值的配置。引擎在 `makeConfiguration()` 中调整与之不同的默认值。
public final class CYLNetworkConfiguration: CYLNetworkEngineConfiguration {
    public var httpVersion: CYLNetworkHTTPVersion = .http2
    public var connectTimeoutInterval: TimeInterval? = 2.5
    public var isBuiltInGzipEnabled = true
    public var isBuiltInRedirectionEnabled = true
    public var dnsResolver: (any CYLNetworkDNSResolving)?
    public var proxyServer: String?
    public var isDisabledWhenUsingSystemProxy = false
    public var caFilePath: String?
    public var publicKeyPinningKeyPath: String?
    public var isCertificateValidationEnabled = true
    public var isDomainNameVerificationEnabled = true
    public var domainAllowList: [String]?
    public var domainBlockList: [String]?
    public var urlPathBlockList: [String]?
    public var isCacheEnabled = true
    public var transactionMetricsObserver: CYLNetworkTransactionMetricsObserver?

    public init() {}
}

/// [EN] Logging (rows 12-13). / [CN] 日志（第 12-13 行）。
public protocol CYLNetworkLogging {
    static var logLevel: CYLNetworkLogLevel { get }
    static func setLogLevel(_ level: CYLNetworkLogLevel) throws
    /// [EN] nil restores the default output (NSLog). / [CN] 传 nil 恢复默认输出（NSLog）。
    static func setLogHandler(_ handler: CYLNetworkLogHandler?) throws
}

/// [EN] One network engine. All requirements are global, as the engines' own state is.
/// [CN] 一个网络引擎。所有要求都是全局的，与引擎自身状态一致。
public protocol CYLNetworkEngineProtocol: CYLNetworkLogging {
    static var name: String { get }

    /// [EN] A configuration with this engine's defaults. / [CN] 带本引擎默认值的配置。
    static func makeConfiguration() -> any CYLNetworkEngineConfiguration

    /// [EN] The configuration of `data(for:)` and of the `sharedSession` interception. / [CN] `data(for:)` 与 `sharedSession` 拦截使用的配置。
    static func configure(_ configuration: any CYLNetworkEngineConfiguration) throws

    /// [EN] Row 1: sessions made from `sessionConfiguration` send through the engine with `configuration`.
    /// [CN] 第 1 行：由 `sessionConfiguration` 创建的 session 经本引擎按 `configuration` 发送。
    static func install(into sessionConfiguration: URLSessionConfiguration,
                        configuration: any CYLNetworkEngineConfiguration) throws

    /// [EN] Row 2: intercept `URLSession.shared`. / [CN] 第 2 行：拦截 `URLSession.shared`。
    static func registerSharedSession() throws
    static func unregisterSharedSession()

    /// [EN] Row 5: the global intercept switch (on by default). / [CN] 第 5 行：全局拦截开关（默认开启）。
    static var isInterceptEnabled: Bool { get }
    static func setInterceptEnabled(_ enabled: Bool) throws

    /// [EN] Row 6: the switch of one request; not set means intercepted. / [CN] 第 6 行：单个请求的开关，未设置时拦截。
    static func setInterceptEnabled(_ enabled: Bool, for request: NSMutableURLRequest) throws
    static func isInterceptEnabled(for request: URLRequest) -> Bool

    /// [EN] Row 8: built-in cookie storage (`HTTPCookieStorage.shared`), global. / [CN] 第 8 行：内置 Cookie 存储，全局。
    static var isBuiltInCookieStorageEnabled: Bool { get }
    static func setBuiltInCookieStorageEnabled(_ enabled: Bool) throws

    /// [EN] Row 10: upload progress of one request. / [CN] 第 10 行：单个请求的上传进度。
    static func setUploadProgress(_ handler: @escaping CYLNetworkUploadProgressHandler,
                                  for request: NSMutableURLRequest) throws

    /// [EN] Sends one request with the configuration of `configure(_:)`; the status is 0 without a response.
    /// [CN] 按 `configure(_:)` 的配置发送一个请求；无响应时状态码为 0。
    static func data(for request: URLRequest, completion: @escaping @Sendable (Data?, Int, Error?) -> Void)
}

extension CYLNetworkEngineProtocol {
    static func unsupported(_ features: String...) -> CYLNetworkEngineError {
        .unsupported(engine: name, features: features)
    }
}
