// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol.swift
//  CYLCurl
//
//  Created by xin yu on 2024/10/29.
//

import Foundation
import CYLCurlShim

private let kCYLHTTPMethodGet = "GET"
private let kCYLHTTPMethodPut = "PUT"
private let kCYLHTTPMethodPost = "POST"
private let kCYLHTTPMethodHead = "HEAD"
private let kCYLHTTPMethodDelete = "DELETE"
private let kCYLHTTPMethodPatch = "PATCH"

private let kCYLCurlUploadProgressUpdateBlockKey = "kCYLCurlUploadProgressUpdateBlockKey"
private let kCYLCurlMetricsObserverBlockKey = "kCYLCurlMetricsObserverBlockKey"

private let kCYLCurlConnectTimeoutIntervalKey = "kCYLCurlConnectTimeoutIntervalKey"
// 内部 APM 监控去重依赖该标记，谨慎修改！
private let kCYLCurlHandledKey = "kCYLCurlHandledKey"
private let kCYLCurlRequestInterceptEnabledKey = "kCYLCurlRequestInterceptEnabledKey"

// Multi-instance configuration support
private let kCYLCurlConfigurationIDKey = "kCYLCurlConfigurationIDKey"
private let kCYLCurlConfigurationHeaderKey = "X-CYLCurl-Config-ID"

private let kCYLCurlMaxConnectionIdleAgeSeconds = 30

// 下发给 libcurl 的空闲超时上限。libcurl 判定低速超时时会计算 low_speed_time * 1000
// 换算成毫秒，秒数过大会让该乘法溢出成负值，导致任意等待时长都满足超时条件。
private let kCYLCurlMaxIdleTimeoutSeconds = 86400

// RFC 7234 可能可缓存的状态码（实际可缓存性由 cylCachedResponse 决定）
private func isPotentiallyCacheableStatusCode(_ statusCode: Int) -> Bool {
    switch statusCode {
    case 200, 203, 204, 206, 300, 301, 404, 405, 410, 414, 501:
        return true
    default:
        return false
    }
}

private func isRedirectionStatusCode(_ statusCode: Int) -> Bool {
    switch statusCode {
    case 300, 301, 302, 303, 307, 308:
        return true
    default:
        return false
    }
}

private func isInformationalStatusCode(_ statusCode: Int) -> Bool {
    return statusCode >= 100 && statusCode < 200
}

private func isConnectEstablishedStatusCode(_ statusCode: Int, _ reasonPhrase: String?) -> Bool {
    guard statusCode == 200 else { return false }
    return (reasonPhrase ?? "").caseInsensitiveCompare("connection established") == .orderedSame
}

/// [EN] `domain` matches the host itself and its subdomains; a leading dot matches subdomains only.
/// [CN] `domain` 匹配该主机及其子域名；以点开头时只匹配子域名。
private func cylHostMatches(_ host: String, _ domain: String) -> Bool {
    let host = host.lowercased()
    let domain = domain.lowercased()
    if domain.hasPrefix(".") { return host.hasSuffix(domain) }
    return host == domain || host.hasSuffix("." + domain)
}

/// 检查请求路径是否匹配黑名单模式
private func cylPathMatchesPattern(_ requestPath: String, _ pattern: String) -> Bool {
    let path = requestPath as NSString
    let pattern = pattern as NSString

    // 多级通配符: "/sample/**"
    if pattern.hasSuffix("/**") {
        let prefix = pattern.substring(to: pattern.length - 3)
        // 匹配前缀本身或前缀加任意后续路径
        return path.isEqual(to: prefix) || path.hasPrefix(prefix + "/")
    }

    // 单级通配符: "/sample/*"
    if pattern.hasSuffix("/*") {
        let prefix = pattern.substring(to: pattern.length - 2)
        // 匹配前缀本身（无尾斜杠）
        if path.isEqual(to: prefix) {
            return true
        }
        // 匹配 prefix/ 开头，且之后不能再有 /
        if path.hasPrefix(prefix + "/") {
            let remaining = path.substring(from: (prefix as NSString).length + 1)
            return !remaining.contains("/")
        }
        return false
    }

    // 完全匹配
    return path.isEqual(to: pattern as String)
}

// Objective-C 的 (long) 强转在 arm64 上饱和、NaN 得 0；Swift 的 Int() 会崩溃，这里保持原语义
private func saturatingInt(_ value: Double) -> Int {
    if value.isNaN { return 0 }
    if value >= Double(Int.max) { return Int.max }
    if value <= Double(Int.min) { return Int.min }
    return Int(value)
}

/// 线程安全的布尔标记
private final class CYLCurlAtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Bool

    init(_ value: Bool) {
        storage = value
    }

    var value: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storage = newValue
        }
    }

    /// 置为 true；仅第一次调用返回 true
    func setIfNeeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if storage {
            return false
        }
        storage = true
        return true
    }
}

/// 把闭包包成对象，用于 performSelector 参数和 NSURLProtocol property
private final class CYLCurlBox<Value>: NSObject {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}

private final class CurlHTTPResponse {
    var statusCode = 0
    var httpVersion: String?
    var reasonPhrase: String?
    var headers: [String: String] = [:]
    var isFinalResponse = false

    func reset() {
        statusCode = 0
        httpVersion = nil
        reasonPhrase = nil
        headers = [:]
        isFinalResponse = false
    }
}

// 全局状态
private enum CYLCurlGlobal {
    // 一次性初始化（原 +initialize）
    static let setup: Void = {
        curl_global_init(Int(CURL_GLOBAL_DEFAULT))
        // 确保尽早建立系统代理监听
        CYLCurlProxySetting.activate()
    }()

    // runtime 的libcurl xcframework是否支持HTTP2 / HTTP3
    static let features: Int32 = {
        _ = setup
        return cylcurl_version_info_now().pointee.features
    }()
    static var supportsHTTP2: Bool { features & CURL_VERSION_HTTP2 != 0 }
    static var supportsHTTP3: Bool { features & CURL_VERSION_HTTP3 != 0 }

    // 全局缓存相关
    static let responseCache = CYLCurlResponseCache()

    private static let lock = NSLock()
    // 以下状态只在 lock 内访问
    nonisolated(unsafe) private static var _requestInterceptEnabled = true
    nonisolated(unsafe) private static var _metricsObserver: CYLCurlTransactionMetricsObserverBlock?
    nonisolated(unsafe) private static var _builtInCookieStorageEnabled = true

    // 全局内置Cookie存储开关
    static var builtInCookieStorageEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _builtInCookieStorageEnabled }
        set { lock.lock(); defer { lock.unlock() }; _builtInCookieStorageEnabled = newValue }
    }

    // 全局请求拦截开关
    static var requestInterceptEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _requestInterceptEnabled }
        set { lock.lock(); defer { lock.unlock() }; _requestInterceptEnabled = newValue }
    }

    // 全局综合性能指标观察回调
    static var metricsObserver: CYLCurlTransactionMetricsObserverBlock? {
        get { lock.lock(); defer { lock.unlock() }; return _metricsObserver }
        set { lock.lock(); defer { lock.unlock() }; _metricsObserver = newValue }
    }
}

private var defaultConfig: CYLCurlConfiguration {
    return CYLCurlConfigurationManager.shared.defaultConfiguration
}

@objc(CYLCurlProtocol)
open class CYLCurlProtocol: URLProtocol, @unchecked Sendable {

    private var easyHandle: UnsafeMutableRawPointer?
    private var inputStream: InputStream?
    private var requestHeaderFields: UnsafeMutablePointer<curl_slist>?
    private var resolveList: UnsafeMutablePointer<curl_slist>?
    private var mappedResolveList: UnsafeMutablePointer<curl_slist>?
    private var totalBytesSent: Int64 = 0
    private var totalBytesExpected: Int64 = 0
    private let currentResponse = CurlHTTPResponse()
    private let shouldCancel = CYLCurlAtomicFlag(false)
    private var uploadProgressUpdateBlock: CYLCurlUploadProgressUpdateBlock?
    private var metricsObserverBlock: CYLCurlMetricsObserverBlock?
    private var resolveDomainTimeInterval: Double = -1
    private var usedCustomDNSResolverResult = false
    private var receivedResponseData: Data? = Data()
    private var resolvedConfiguration: CYLCurlConfiguration!
    // 请求快照，用于隔离外部对原始 request 的修改
    private var frozenRequest: URLRequest!
    // 缓存缓冲控制
    private var shouldBufferBodyForCache = false
    private var bufferedCacheBytes: UInt = 0
    // 时间记录
    private let fetchStartDate = Date()
    // 客户端回调线程/RunLoop信息
    private var clientThread: Thread?
    private var clientRunLoopModes: [String] = []
    // 生命周期与幂等控制
    private let clientNotified = CYLCurlAtomicFlag(false) // 保证只通知一次客户端
    private let cancelled = CYLCurlAtomicFlag(false)      // 是否已触发取消
    private let cleanedUp = CYLCurlAtomicFlag(false)      // 资源是否已清理
    private var transactionMetricsResponse: HTTPURLResponse?

    // MARK: - user API

    // 拦截使用自定义`NSURLSessionConfiguration`创建的session发起的requst
    @objc(installIntoSessionConfiguration:)
    open class func install(into sessionConfiguration: URLSessionConfiguration) {
        _ = CYLCurlGlobal.setup
        var protocols: [AnyClass] = sessionConfiguration.protocolClasses ?? []
        protocols.insert(self, at: 0)
        sessionConfiguration.protocolClasses = protocols
    }

    // 拦截`sharedSession`发起的request
    @objc(registerCurlProtocol)
    open class func register() {
        _ = CYLCurlGlobal.setup
        URLProtocol.registerClass(self)
    }

    // 注销对`sharedSession`的拦截
    @objc(unregisterCurlProtocol)
    open class func unregisterCurlProtocol() {
        URLProtocol.unregisterClass(self)
    }

    // 设置支持的HTTP版本，默认HTTP2。HTTP3需要特殊的编译方式支持
    @objc(setHTTPVersion:)
    open class func setHTTPVersion(_ version: HTTPVersion) {
        defaultConfig.httpVersion = version
    }

    // 设置是否开启内部Gzip压缩（默认开启）
    @objc(setBuiltInGzipEnabled:)
    open class func setBuiltInGzipEnabled(_ enabled: Bool) {
        defaultConfig.enableBuiltInGzip = enabled
    }

    // 设置CA证书文件路径，在使用自签名证书做测试时使用
    @objc(setSelfSignedCAFilePath:)
    open class func setSelfSignedCAFilePath(_ selfSignedCAFilePath: String) {
        defaultConfig.caFilePath = selfSignedCAFilePath
    }

    // 是否开启内部重定向支持
    @objc(setBuiltInRedirectionEnabled:)
    open class func setBuiltInRedirectionEnabled(_ enabled: Bool) {
        defaultConfig.enableBuiltInRedirection = enabled
    }

    // 设置是否开启调试日志 (保持向后兼容性)
    @objc(setDebugLogEnabled:)
    open class func setDebugLogEnabled(_ debugLogEnabled: Bool) {
        CYLCurlLogger.setLogLevel(debugLogEnabled ? .debug : .off)
    }

    // 设置DNS解析器
    @objc(setDNSResolver:)
    open class func setDNSResolver(_ dnsResolver: CYLCurlProtocolDNSResolver.Type) {
        defaultConfig.dnsResolver = dnsResolver
    }

    // 设置上传进度回调
    @objc(setUploadProgressUpdateBlockForRequest:uploadProgressUpdateBlock:)
    open class func setUploadProgressUpdateBlockFor(_ request: NSMutableURLRequest,
                                                    uploadProgressUpdate uploadProgressUpdateBlock: @escaping CYLCurlUploadProgressUpdateBlock) {
        URLProtocol.setProperty(CYLCurlBox(uploadProgressUpdateBlock), forKey: kCYLCurlUploadProgressUpdateBlockKey, in: request)
    }

    /// 设置全局综合性能指标观察回调（推荐使用），传入nil清除回调
    @objc(setGlobalTransactionMetricsObserverBlock:)
    open class func setGlobalTransactionMetricsObserverBlock(_ transactionMetricsObserverBlock: CYLCurlTransactionMetricsObserverBlock?) {
        CYLCurlGlobal.metricsObserver = transactionMetricsObserverBlock
    }

    /// 获取当前全局综合性能指标观察回调
    @objc(globalTransactionMetricsObserverBlock)
    open class func globalTransactionMetricsObserverBlock() -> CYLCurlTransactionMetricsObserverBlock? {
        return CYLCurlGlobal.metricsObserver
    }

    /// 为指定请求设置性能指标观察回调（已废弃，请使用全局回调）
    @available(iOS, introduced: 10.0, deprecated: 18.0, message: "请使用 setGlobalMetricsObserverBlock: 替代")
    @objc(setMetricsObserverBlockForRequest:metricsObserverBlock:)
    open class func setMetricsObserverBlockFor(_ request: NSMutableURLRequest,
                                               metricsObserverBlock: @escaping CYLCurlMetricsObserverBlock) {
        URLProtocol.setProperty(CYLCurlBox(metricsObserverBlock), forKey: kCYLCurlMetricsObserverBlockKey, in: request)
    }

    // 设置连接超时，单位秒
    @objc(setConnectTimeoutIntervalForRequest:connectTimeoutInterval:)
    open class func setConnectTimeoutIntervalFor(_ request: NSMutableURLRequest,
                                                 connectTimeoutInterval connectTimeoutInSeconds: TimeInterval) {
        URLProtocol.setProperty(NSNumber(value: connectTimeoutInSeconds), forKey: kCYLCurlConnectTimeoutIntervalKey, in: request)
    }

    // 设置单个请求是否被CYLCurl拦截，不设置时默认拦截
    @objc(setRequestInterceptEnabled:forRequest:)
    open class func setRequestInterceptEnabled(_ enabled: Bool, for request: NSMutableURLRequest) {
        URLProtocol.setProperty(NSNumber(value: enabled), forKey: kCYLCurlRequestInterceptEnabledKey, in: request)
    }

    // 获取单个请求的拦截设置，未设置时返回YES（默认拦截）
    @objc(isRequestInterceptEnabledForRequest:)
    open class func isRequestInterceptEnabled(for request: URLRequest) -> Bool {
        let value = URLProtocol.property(forKey: kCYLCurlRequestInterceptEnabledKey, in: request) as? NSNumber
        return value?.boolValue ?? true
    }

    // 设置连接超时，单位秒，默认2.5秒
    @objc(setConnectTimeoutInterval:)
    open class func setConnectTimeoutInterval(_ timeoutInterval: TimeInterval) {
        defaultConfig.connectTimeoutInterval = timeoutInterval
        cylLogInfo("EC-Config", String(format: "Connect timeout set to %.1f seconds", timeoutInterval))
    }

    // 拦截域名白名单，传入nil时清除
    @objc(setHijackDomainWhiteList:)
    open class func setHijackDomainWhiteList(_ domainWhiteList: [String]?) {
        defaultConfig.domainWhiteList = domainWhiteList
    }

    // 拦截域名黑名单，传入nil时清除
    @objc(setHijackDomainBlackList:)
    open class func setHijackDomainBlackList(_ domainBlackList: [String]?) {
        defaultConfig.domainBlackList = domainBlackList
    }

    // 拦截URL路径黑名单，支持完全匹配、"/*"、"/**"，传入nil时清除
    @objc(setHijackUrlPathBlackList:)
    open class func setHijackUrlPathBlackList(_ urlPathBlackList: [String]?) {
        defaultConfig.urlPathBlackList = urlPathBlackList
    }

    // 公钥固定(Public Key Pinning)使用的 PEM 公钥文件路径，传入nil时清除。
    // 从证书提取公钥: openssl x509 -in your-cert.pem -pubkey -noout -out publickey.pem
    @objc(setPublicKeyPinningKeyPath:)
    open class func setPublicKeyPinningKeyPath(_ publicKeyPath: String?) {
        defaultConfig.publicKeyPinningKeyPath = publicKeyPath
    }

    // 设置是否开启证书校验，默认开启
    @objc(setCertificateValidationEnabled:)
    open class func setCertificateValidationEnabled(_ enabled: Bool) {
        defaultConfig.certificateValidationEnabled = enabled
    }

    // 设置是否开启域名校验，默认开启
    @objc(setDomainNameVerificationEnabled:)
    open class func setDomainNameVerificationEnabled(_ enabled: Bool) {
        defaultConfig.domainNameVerificationEnabled = enabled
    }

    // 设置手动代理服务器 [protocol://]user:password@host[:port]，传入nil时恢复系统代理设置
    @objc(setManualProxyServer:)
    open class func setManualProxyServer(_ proxyServerURL: String?) {
        _ = CYLCurlGlobal.setup
        defaultConfig.proxyServer = proxyServerURL
        CYLCurlProxySetting.setManualProxyServer(proxyServerURL)
    }

    // 设置是否启用HTTP缓存，默认启用
    @objc(setCacheEnabled:)
    open class func setCacheEnabled(_ enabled: Bool) {
        defaultConfig.cacheEnabled = enabled
    }

    // 设置单连接最大并发流数
    @objc(setMaxConcurrentStreamsPerConnection:)
    open class func setMaxConcurrentStreamsPerConnection(_ maxStreams: Int) {
        CYLCurlManager.shared?.setMaxConcurrentStreamsPerConnection(maxStreams)
    }

    // 设置是否启用请求拦截，默认启用
    @objc(setRequestInterceptEnabled:)
    open class func setRequestInterceptEnabled(_ requestInterceptEnabled: Bool) {
        CYLCurlGlobal.requestInterceptEnabled = requestInterceptEnabled
        cylLogInfo("EC-Protocol", requestInterceptEnabled ? "Request intercept enabled" : "Request intercept disabled")
    }

    @objc(isRequestInterceptEnabled)
    open class func isRequestInterceptEnabled() -> Bool {
        return CYLCurlGlobal.requestInterceptEnabled
    }

    // 设置是否启用内置Cookie存储（全局，默认启用）。关闭后不再从 HTTPCookieStorage.shared 读取或写入 Cookie，
    // 请求中的 Cookie 头部由调用方自行处理。
    // [EN] Built-in cookie storage (global, on by default). Off: cookies are neither read from nor written to
    // HTTPCookieStorage.shared; the caller handles the Cookie header itself.
    @objc(setBuiltInCookieStorageEnabled:)
    open class func setBuiltInCookieStorageEnabled(_ enabled: Bool) {
        CYLCurlGlobal.builtInCookieStorageEnabled = enabled
        cylLogInfo("EC-Protocol", enabled ? "Built-in cookie storage enabled" : "Built-in cookie storage disabled")
    }

    @objc(isBuiltInCookieStorageEnabled)
    open class func isBuiltInCookieStorageEnabled() -> Bool {
        return CYLCurlGlobal.builtInCookieStorageEnabled
    }

    // MARK: - 日志相关方法

    @objc(setLogLevel:)
    open class func setLogLevel(_ logLevel: CYLCurlLogLevel) {
        CYLCurlLogger.setLogLevel(logLevel)
    }

    @objc(currentLogLevel)
    open class func currentLogLevel() -> CYLCurlLogLevel {
        return CYLCurlLogger.currentLogLevel()
    }

    // 传入 nil 可恢复默认行为（NSLog）
    @objc(setLogHandler:)
    open class func setLogHandler(_ handler: CYLCurlLogHandlerBlock?) {
        CYLCurlLogger.setLogHandler(handler)
    }

    // MARK: - NSURLProtocol overrides

    public override init(request: URLRequest, cachedResponse: CachedURLResponse?, client: URLProtocolClient?) {
        _ = CYLCurlGlobal.setup
        super.init(request: request, cachedResponse: cachedResponse, client: client)
        uploadProgressUpdateBlock = (URLProtocol.property(forKey: kCYLCurlUploadProgressUpdateBlockKey, in: request)
            as? CYLCurlBox<CYLCurlUploadProgressUpdateBlock>)?.value
        metricsObserverBlock = (URLProtocol.property(forKey: kCYLCurlMetricsObserverBlockKey, in: request)
            as? CYLCurlBox<CYLCurlMetricsObserverBlock>)?.value
    }

    open override class func canInit(with request: URLRequest) -> Bool {
        _ = CYLCurlGlobal.setup

        // 全局拦截开关检查
        if !isRequestInterceptEnabled() {
            return false
        }

        // 检查单个请求的拦截设置
        if !isRequestInterceptEnabled(for: request) {
            return false
        }

        let url = request.url as NSURL?
        if url?.absoluteString == "about:blank" {
            cylLogDebug("EC-Request", "Rejected blank URL request")
            return false
        }

        // 不拦截已经处理过的请求
        if URLProtocol.property(forKey: kCYLCurlHandledKey, in: request) != nil {
            return false
        }

        // 不是http或https，则不拦截
        if let scheme = url?.scheme,
           scheme.caseInsensitiveCompare("http") != .orderedSame,
           scheme.caseInsensitiveCompare("https") != .orderedSame {
            cylLogDebug("EC-Request", "Rejected non-HTTP(S) request: \(scheme)")
            return false
        }

        // 检查请求的host是否在白名单或黑名单中
        guard let url, let host = url.host else {
            cylLogDebug("EC-Request", "Rejected request without host")
            return false
        }

        // 尝试获取请求特定的配置
        let configID = URLProtocol.property(forKey: kCYLCurlConfigurationIDKey, in: request) as? String
            ?? request.value(forHTTPHeaderField: kCYLCurlConfigurationHeaderKey)
        let config = configID.flatMap { CYLCurlConfigurationManager.shared.configuration(forID: $0) }
            ?? defaultConfig

        // 域名黑名单检查
        if let blackList = config.domainBlackList, !blackList.isEmpty,
           blackList.contains(where: { cylHostMatches(host, $0) }) {
            cylLogDebug("EC-Request", "Request rejected by domain blacklist: \(host)")
            return false
        }

        // 域名白名单检查
        if let whiteList = config.domainWhiteList, !whiteList.isEmpty {
            if whiteList.contains(where: { cylHostMatches(host, $0) }) {
                cylLogDebug("EC-Request", "Request matched domain whitelist: \(host)")
            } else {
                cylLogDebug("EC-Request", "Request rejected: not in domain whitelist: \(host)")
                return false
            }
        }

        // URL路径黑名单检查
        if let pathBlackList = config.urlPathBlackList, let urlPath = url.path, !urlPath.isEmpty {
            for pattern in pathBlackList where cylPathMatchesPattern(urlPath, pattern) {
                cylLogDebug("EC-Request", "Request rejected by path blacklist: \(urlPath) (pattern: \(pattern))")
                return false
            }
        }

        if let userAgent = request.value(forHTTPHeaderField: "User-Agent"), userAgent.contains("HttpdnsSDK") {
            // 不拦截来自Httpdns SDK的请求
            cylLogDebug("EC-Request", "Rejected HttpdnsSDK request")
            return false
        }

        // 检查是否在系统代理时禁用CYLCurl（手动配置代理时不生效）
        if config.disabledWhenUsingSystemProxy && (config.proxyServer ?? "").isEmpty,
           let systemProxy = CYLCurlProxySetting.proxyServer(for: request.url), !systemProxy.isEmpty {
            cylLogInfo("EC-Request", "Skipping CYLCurl due to system proxy detected: \(systemProxy)")
            return false
        }

        cylLogDebug("EC-Request", "Request accepted for processing: \(url.absoluteString ?? "(null)")")
        return true
    }

    open override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        let mutableRequest = (request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.setProperty(NSNumber(value: true), forKey: kCYLCurlHandledKey, in: mutableRequest)

        // 从HTTP header中提取配置ID并设置为protocol property
        if let configID = request.value(forHTTPHeaderField: kCYLCurlConfigurationHeaderKey) {
            URLProtocol.setProperty(configID, forKey: kCYLCurlConfigurationIDKey, in: mutableRequest)
        }

        return mutableRequest as URLRequest
    }

    private func resolveConfiguration() -> CYLCurlConfiguration {
        // 尝试从protocol property中获取配置ID
        if let configID = URLProtocol.property(forKey: kCYLCurlConfigurationIDKey, in: request) as? String,
           let config = CYLCurlConfigurationManager.shared.configuration(forID: configID) {
            cylLogDebug("EC-MultiInstance", "Using configuration \(configID) for request")
            return config
        }

        // 如果没有找到特定配置，使用默认配置
        cylLogDebug("EC-MultiInstance", "Using default configuration for request")
        return defaultConfig
    }

    private var frozenURLString: String {
        return frozenRequest.url?.absoluteString ?? "(null)"
    }

    /// [EN] The response cache is one for the whole process, keyed by request only. A configuration with a host mapping, its own
    /// CA or key pinning could receive (or leave) a response that came by another route, so it does not use the cache.
    /// [CN] 响应缓存是进程内唯一的，只按请求区分。设置了域名映射、自有 CA 或公钥固定的配置不使用缓存，避免拿到经由其他路径得到的响应。
    private var cacheInUse: Bool {
        let configuration = resolvedConfiguration!
        return configuration.cacheEnabled && configuration.dnsResolver == nil && configuration.dnsResolveHandler == nil
            && configuration.caFilePath == nil && configuration.publicKeyPinningKeyPath == nil
    }

    private var isFrozenGET: Bool {
        return frozenRequest.httpMethod?.uppercased() == kCYLHTTPMethodGet
    }

    open override func startLoading() {
        // 创建请求快照，隔离外部修改
        frozenRequest = request

        cylLogInfo("EC-Protocol", "Starting request for URL: \(frozenURLString)")

        // 记录客户端调度线程与常用RunLoop模式
        clientThread = Thread.current
        clientRunLoopModes = [RunLoop.Mode.default.rawValue, RunLoop.Mode.common.rawValue]

        // 解析此请求应使用的配置
        resolvedConfiguration = resolveConfiguration()

        // 检查是否启用缓存以及是否是可缓存的请求
        var hitCachedResponse: CachedURLResponse?

        if cacheInUse && isFrozenGET,
           let cachedResponse = CYLCurlGlobal.responseCache.cachedResponse(for: frozenRequest) {
            let isFresh = cachedResponse.cylIsResponseStillFresh(for: frozenRequest)
            let requiresRevalidation = cachedResponse.cylRequiresRevalidation()

            if isFresh && !requiresRevalidation {
                // 响应是新鲜的，且不需要因为 no-cache 等指令而重新验证
                hitCachedResponse = cachedResponse
                cylLogInfo("EC-Cache", "Cache hit for request: \(frozenURLString)")
            } else {
                // 陈旧或需要重新验证，条件请求头将在后续步骤中添加
                cylLogDebug("EC-Cache", "Cache validation: fresh=\(isFresh ? 1 : 0), requires_revalidation=\(requiresRevalidation ? 1 : 0)")
            }
        }

        // 如果使用了缓存，则直接返回
        if let hitCachedResponse {
            reportCacheHitMetrics(with: hitCachedResponse)
            invokeOnClientThread {
                if !self.clientNotified.setIfNeeded() {
                    return
                }
                self.client?.urlProtocol(self, didReceive: hitCachedResponse.response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: hitCachedResponse.data)
                self.client?.urlProtocolDidFinishLoading(self)
                self.cleanupIfNeeded()
            }
            return
        }

        // 原始的网络请求处理逻辑
        guard let easyHandle = curl_easy_init() else {
            let error = NSError(domain: "fail to init easy handle.", code: -1)
            cylLogError("EC-Protocol", "Failed to create easy handle for URL: \(frozenURLString)")
            fail(with: error)
            return
        }
        self.easyHandle = easyHandle

        cylLogDebug("EC-Protocol", "Easy handle created successfully for URL: \(frozenURLString)")

        populateRequestHeader(easyHandle)
        populateRequestBody(easyHandle)

        if let error = configEasyHandle(easyHandle) {
            cylLogError("EC-Protocol", "Failed to configure easy handle: \(error.localizedDescription)")
            // handle 未添加到 multi，需手动 cleanup 避免泄漏
            curl_easy_cleanup(easyHandle)
            self.easyHandle = nil
            fail(with: error)
            return
        }

        // completion 强引用 self，保证传给 libcurl 的 unretained 指针在传输期间有效
        CYLCurlManager.shared?.enqueue(easyHandle: easyHandle) { succeed, error, metrics in
            self.transferDidComplete(succeed: succeed, error: error, metrics: metrics)
        }
    }

    private func fail(with error: NSError) {
        reportEarlyFailure(error)
        invokeOnClientThread {
            if !self.clientNotified.setIfNeeded() {
                return
            }
            self.client?.urlProtocol(self, didFailWithError: error)
            self.cleanupIfNeeded()
        }
    }

    private func transferDidComplete(succeed: Bool, error: NSError?, metrics: CYLCurlMetricsData?) {
        reportNetworkMetric(with: metrics, success: succeed, error: error)

        // 从 metrics 获取重定向信息（在 Manager 中 curl_easy_cleanup 之前已提取）
        let redirectCount = metrics?.redirectCount ?? 0

        // 如果发生重定向，获取最终URL
        var effectiveURL = frozenRequest.url
        if redirectCount > 0, let string = metrics?.effectiveURL, let parsed = NSURL(string: string) {
            effectiveURL = parsed as URL
        }

        // 如果请求成功且状态码可缓存，则尝试缓存响应（仅在内存中曾经缓冲成功时）
        if succeed,
           isPotentiallyCacheableStatusCode(currentResponse.statusCode),
           cacheInUse,
           isFrozenGET,
           let data = receivedResponseData,
           let url = effectiveURL,
           let httpResponse = HTTPURLResponse(url: url,
                                              statusCode: currentResponse.statusCode,
                                              httpVersion: currentResponse.httpVersion,
                                              headerFields: currentResponse.headers) {
            var cacheKeyRequest: URLRequest = frozenRequest
            if redirectCount > 0 {
                // 重定向场景：使用最终URL作为缓存键
                cacheKeyRequest.url = url
                cylLogInfo("EC-Cache", "Response cached for redirected URL: \(url.absoluteString) (original: \(frozenURLString))")
            } else {
                cylLogInfo("EC-Cache", "Response cached for URL: \(frozenURLString)")
            }
            CYLCurlGlobal.responseCache.cache(response: httpResponse,
                                              data: data,
                                              for: cacheKeyRequest,
                                              httpVersion: currentResponse.httpVersion)
        }

        invokeOnClientThread {
            // 仅在尚未通知客户端时发送回调，但无论如何都要执行资源清理
            if self.clientNotified.setIfNeeded() {
                if self.cancelled.value {
                    cylLogInfo("EC-Protocol", "Request cancelled, notifying client")
                    self.client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
                } else if succeed {
                    cylLogDebug("EC-Protocol", "Request processing completed with status: \(self.currentResponse.statusCode)")
                    self.client?.urlProtocolDidFinishLoading(self)
                } else {
                    let failure = error ?? NSError(domain: "CYLCurlManager", code: -1)
                    let curlCode = failure.userInfo["CYLCurlErrorCodeKey"].map { "\($0)" } ?? "none"
                    cylLogError("EC-Protocol", "Request failed: \(failure.localizedDescription) (NSURLError=\(failure.code), CURLcode=\(curlCode))")
                    self.client?.urlProtocol(self, didFailWithError: failure)
                }
            }
            // 无论是否通知客户端，都必须清理资源（curl 此时已完成处理）
            self.cleanupIfNeeded()
        }
    }

    open override func stopLoading() {
        shouldCancel.value = true
        cancelled.value = true
        // 提醒网络线程尽快从 curl_multi_wait 唤醒，进入 progress 回调并中止
        CYLCurlManager.shared?.wakeup()

        // 非阻塞：立即返回。客户端取消通知切回调度线程且保证只发一次
        // 注意：这里不调用 cleanupIfNeeded，因为 curl 可能仍在访问 requestHeaderFields/resolveList，
        // 资源清理统一由 Manager 的 completion 回调触发，确保 curl 已完成处理
        invokeOnClientThread {
            if !self.clientNotified.setIfNeeded() {
                return
            }
            self.client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        }
    }

    // MARK: - 性能指标

    private func notifyObservers(success: Bool, error: Error?, metrics: () -> CYLCurlTransactionMetrics) {
        let global = CYLCurlGlobal.metricsObserver
        let instance = resolvedConfiguration.transactionMetricsObserver
        if global == nil && instance == nil {
            return
        }
        let value = metrics()
        global?(frozenRequest, success, error, value)
        instance?(frozenRequest, success, error, value)
    }

    // 早期错误时通知 observer，metrics 全为 0（无网络活动）
    private func reportEarlyFailure(_ error: NSError) {
        notifyObservers(success: false, error: error) {
            let metrics = CYLCurlTransactionMetrics()
            metrics.request = frozenRequest
            metrics.fetchStartDate = fetchStartDate
            return metrics
        }
        metricsObserverBlock?(frozenRequest, false, error, 0, 0, 0, 0, 0, 0)
    }

    // 缓存命中时通知 observer，所有网络时间为 0
    private func reportCacheHitMetrics(with cachedResponse: CachedURLResponse) {
        notifyObservers(success: true, error: nil) {
            let metrics = CYLCurlTransactionMetrics()
            metrics.request = frozenRequest
            metrics.response = cachedResponse.response
            metrics.fetchStartDate = fetchStartDate
            metrics.responseEndDate = Date()
            return metrics
        }
        metricsObserverBlock?(frozenRequest, true, nil, 0, 0, 0, 0, 0, 0)
    }

    // 使用 Manager 传入的 metrics 数据，避免访问已释放的 easyHandle
    private func reportNetworkMetric(with metricsData: CYLCurlMetricsData?, success: Bool, error: NSError?) {
        guard let metricsData else {
            let fallback = error ?? NSError(domain: "CYLCurlProtocol", code: -1,
                                            userInfo: [NSLocalizedDescriptionKey: "Missing metrics data from curl"])
            cylLogError("EC-Performance", "Metrics data missing, reporting early failure: \(fallback.localizedDescription)")
            reportEarlyFailure(fallback)
            return
        }

        var nameLookupTime = metricsData.nameLookupTime
        let connectTime = metricsData.connectTime
        let appConnectTime = metricsData.appConnectTime
        let preTransferTime = metricsData.preTransferTime
        let startTransferTime = metricsData.startTransferTime
        let totalTime = metricsData.totalTime

        // 如果有自定义 DNS 解析时间，使用它
        if resolveDomainTimeInterval > 0 {
            nameLookupTime = resolveDomainTimeInterval
        }

        // 记录性能指标
        cylLogInfo("EC-Performance", String(format: "Request completed in %.0fms (DNS: %.0fms, Connect: %.0fms, Transfer: %.0fms) for URL: %@ (HTTP %ld)",
                                            totalTime * 1000, nameLookupTime * 1000, connectTime * 1000, startTransferTime * 1000,
                                            frozenURLString, transactionMetricsResponse?.statusCode ?? 0))
        logConnectionReuseSuspectIfNeeded(metricsData, success: success, error: error)

        notifyObservers(success: success, error: error) {
            createTransactionMetrics(metricsData, nameLookupTime: nameLookupTime)
        }

        // 检查简单性能指标回调（向下兼容）
        metricsObserverBlock?(frozenRequest,
                              success,
                              error,
                              nameLookupTime * 1000,
                              connectTime * 1000,
                              appConnectTime * 1000,
                              preTransferTime * 1000,
                              startTransferTime * 1000,
                              totalTime * 1000)
    }

    private func logConnectionReuseSuspectIfNeeded(_ metricsData: CYLCurlMetricsData, success: Bool, error: NSError?) {
        if success {
            return
        }
        guard let error else { return }

        if metricsData.numConnects != 0 {
            return
        }

        let primaryIP = metricsData.primaryIP ?? ""
        if !(metricsData.localPort > 0 || !primaryIP.isEmpty) {
            return
        }

        if !((transactionMetricsResponse?.statusCode ?? 0) <= 0 && metricsData.downloadBytes == 0) {
            return
        }

        let curlCodeValue = (error.userInfo["CYLCurlErrorCodeKey"] as? NSNumber)?.intValue ?? NSNotFound
        let timedOut = Int(CURLE_OPERATION_TIMEDOUT.rawValue)
        let aborted = Int(CURLE_ABORTED_BY_CALLBACK.rawValue)
        let requestTimeout = frozenRequest.timeoutInterval
        let isTimeout = error.code == NSURLErrorTimedOut || error.code == timedOut || curlCodeValue == timedOut
        let isNearRequestTimeout = requestTimeout > 0 && metricsData.totalTime >= max(0, requestTimeout - 1.0)
        let isTimeoutCancel = (error.code == aborted || curlCodeValue == aborted) && isNearRequestTimeout
        if !isTimeout && !isTimeoutCancel {
            return
        }

        let host = (frozenRequest.url as NSURL?)?.host ?? "unknown"
        var path = (frozenRequest.url as NSURL?)?.path ?? ""
        if path.isEmpty { path = "/" }
        let remoteAddress = primaryIP.isEmpty ? "unknown" : primaryIP
        let localIP = metricsData.localIP ?? ""
        let localAddress = localIP.isEmpty ? "unknown" : localIP

        cylLogError("EC-Performance",
                    String(format: "Connection reuse suspect timeout: host=%@ path=%@ err=%@/%ld curl=%ld reused=YES numConnects=%ld httpVersion=%ld remote=%@:%ld local=%@:%ld total=%.0fms connect=%.0fms startTransfer=%.0fms respHeaderBytes=%ld respBodyBytes=%lld timeout=%.0fs customDNS=%@",
                           host,
                           path,
                           error.domain,
                           error.code,
                           curlCodeValue,
                           metricsData.numConnects,
                           metricsData.httpVersion,
                           remoteAddress,
                           metricsData.primaryPort,
                           localAddress,
                           metricsData.localPort,
                           metricsData.totalTime * 1000,
                           metricsData.connectTime * 1000,
                           metricsData.startTransferTime * 1000,
                           metricsData.headerSize,
                           metricsData.downloadBytes,
                           requestTimeout,
                           usedCustomDNSResolverResult ? "YES" : "NO"))
    }

    // 使用 Manager 传入的 metrics 数据创建 TransactionMetrics，避免访问已释放的 easyHandle
    private func createTransactionMetrics(_ metricsData: CYLCurlMetricsData, nameLookupTime: Double) -> CYLCurlTransactionMetrics {
        let metrics = CYLCurlTransactionMetrics()

        metrics.request = frozenRequest
        metrics.response = transactionMetricsResponse
        // curl 内部重定向后 URL 可能变化
        if metricsData.redirectCount > 0, let string = metricsData.effectiveURL, !string.isEmpty,
           let effectiveURL = NSURL(string: string), let stored = transactionMetricsResponse {
            metrics.response = HTTPURLResponse(url: effectiveURL as URL,
                                               statusCode: stored.statusCode,
                                               httpVersion: currentResponse.httpVersion,
                                               headerFields: cylImmutableHTTPHeaderFields(stored.allHeaderFields))
        }

        let connectTime = metricsData.connectTime
        let appConnectTime = metricsData.appConnectTime
        let preTransferTime = metricsData.preTransferTime
        let startTransferTime = metricsData.startTransferTime
        let totalTime = metricsData.totalTime

        // 计算时间戳（基于fetchStartDate）
        let baseTime = fetchStartDate.timeIntervalSince1970
        func date(_ offset: Double) -> Date {
            return Date(timeIntervalSince1970: baseTime + offset)
        }

        metrics.fetchStartDate = fetchStartDate

        if nameLookupTime > 0 {
            metrics.domainLookupStartDate = fetchStartDate
            metrics.domainLookupEndDate = date(nameLookupTime)
        }
        if connectTime > 0 {
            metrics.connectStartDate = date(nameLookupTime)
            metrics.connectEndDate = date(connectTime)
        }
        if appConnectTime > 0 {
            metrics.secureConnectionStartDate = date(connectTime)
            metrics.secureConnectionEndDate = date(appConnectTime)
        }
        if preTransferTime > 0 {
            metrics.requestStartDate = date(appConnectTime)
            metrics.requestEndDate = date(preTransferTime)
        }
        if startTransferTime > 0 {
            metrics.responseStartDate = date(startTransferTime)
        }
        if totalTime > 0 {
            metrics.responseEndDate = date(totalTime)
        }

        populateTransactionMetrics(metricsData, metrics: metrics)

        // 自定义DNS解析信息
        metrics.usedCustomDNSResolverResult = usedCustomDNSResolverResult

        return metrics
    }

    private func populateTransactionMetrics(_ metricsData: CYLCurlMetricsData, metrics: CYLCurlTransactionMetrics) {
        // 获取HTTP版本信息
        switch metricsData.httpVersion {
        case Int(CURL_HTTP_VERSION_1_0): metrics.networkProtocolName = "http/1.0"
        case Int(CURL_HTTP_VERSION_1_1): metrics.networkProtocolName = "http/1.1"
        case Int(CURL_HTTP_VERSION_2_0): metrics.networkProtocolName = "http/2"
        case Int(CURL_HTTP_VERSION_3): metrics.networkProtocolName = "http/3"
        default: metrics.networkProtocolName = "http/1.1"
        }

        // 获取连接信息
        metrics.reusedConnection = (metricsData.numConnects == 0)
        metrics.proxyConnection = metricsData.usedProxy

        // 获取传输字节数
        metrics.requestHeaderBytesSent = metricsData.requestSize
        metrics.responseHeaderBytesReceived = metricsData.headerSize

        // 获取实际传输的字节数
        metrics.requestBodyBytesSent = Int(metricsData.uploadBytes)
        metrics.responseBodyBytesReceived = Int(metricsData.downloadBytes)

        // 获取网络地址信息
        if let localIP = metricsData.localIP, !localIP.isEmpty {
            metrics.localAddress = localIP
        }
        metrics.localPort = metricsData.localPort

        if let primaryIP = metricsData.primaryIP, !primaryIP.isEmpty {
            metrics.remoteAddress = primaryIP
        }
        metrics.remotePort = metricsData.primaryPort
    }

    // MARK: - curl option setup

    private func appendRequestHeader(_ header: String) {
        requestHeaderFields = curl_slist_append(requestHeaderFields, header)
    }

    private func populateRequestHeader(_ easyHandle: UnsafeMutableRawPointer) {
        let request: URLRequest = frozenRequest
        let method = request.httpMethod ?? kCYLHTTPMethodGet

        // 配置HTTP METHOD
        switch method {
        case kCYLHTTPMethodGet: cylcurl_easy_setopt_long(easyHandle, CURLOPT_HTTPGET, 1)
        case kCYLHTTPMethodPost: cylcurl_easy_setopt_long(easyHandle, CURLOPT_POST, 1)
        case kCYLHTTPMethodPut: cylcurl_easy_setopt_long(easyHandle, CURLOPT_UPLOAD, 1)
        case kCYLHTTPMethodHead: cylcurl_easy_setopt_long(easyHandle, CURLOPT_NOBODY, 1)
        default: cylcurl_easy_setopt_string(easyHandle, CURLOPT_CUSTOMREQUEST, method)
        }

        // 配置URL
        cylcurl_easy_setopt_string(easyHandle, CURLOPT_URL, request.url?.absoluteString)

        // 配置 http version
        let version11 = Int(CURL_HTTP_VERSION_1_1)
        let version2 = Int(CURL_HTTP_VERSION_2_0)
        let httpVersion: Int
        switch resolvedConfiguration.httpVersion {
        case .HTTP3:
            // 仅https url能使用quic
            if CYLCurlGlobal.supportsHTTP3 && request.url?.scheme?.caseInsensitiveCompare("https") == .orderedSame {
                // Use HTTP/3, fallback to HTTP/2 or HTTP/1 if needed. For HTTPS only.
                httpVersion = Int(CURL_HTTP_VERSION_3)
            } else {
                httpVersion = CYLCurlGlobal.supportsHTTP2 ? version2 : version11
            }
        case .HTTP2:
            // libcurl falls back to HTTP 1.1 if HTTP 2 cannot be negotiated with the server.
            httpVersion = CYLCurlGlobal.supportsHTTP2 ? version2 : version11
        default:
            httpVersion = version11
        }
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_HTTP_VERSION, httpVersion)

        // 将拦截到的request的header字段进行透传
        requestHeaderFields = convertHeadersToCurlSlist(request.allHTTPHeaderFields ?? [:])

        // 检查是否手动设置了Accept-Encoding头部
        if let manualAcceptEncoding = request.value(forHTTPHeaderField: "Accept-Encoding") {
            // 用户手动设置了Accept-Encoding头部，完全尊重用户的意图
            let trimmed = manualAcceptEncoding.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.isEmpty {
                // 用户设置了空的Accept-Encoding，明确禁用压缩
                cylLogDebug("EC-Headers", "Empty Accept-Encoding header detected, compression disabled by user")
            } else if let filtered = filterSupportedEncodings(trimmed), !filtered.isEmpty {
                cylcurl_easy_setopt_string(easyHandle, CURLOPT_ACCEPT_ENCODING, filtered)
                cylLogDebug("EC-Headers", "Using filtered Accept-Encoding: \(filtered)")
            } else {
                // 如果过滤后没有支持的编码，则不设置压缩
                cylLogDebug("EC-Headers", "No supported encodings found in manual Accept-Encoding: \(trimmed)")
            }
        } else if resolvedConfiguration.enableBuiltInGzip {
            // 用户没有手动设置Accept-Encoding头部，使用内置gzip设置
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_ACCEPT_ENCODING, "")
            cylLogDebug("EC-Headers", "Using built-in gzip encoding")
        }

        // 只对GET请求添加缓存相关条件头
        // cachedResponse 返回的要么是nil，要么是新鲜/可验证的
        if cacheInUse && isFrozenGET,
           let cachedResponse = CYLCurlGlobal.responseCache.cachedResponse(for: frozenRequest) {
            let isFresh = cachedResponse.cylIsResponseStillFresh(for: frozenRequest)
            let requiresRevalidation = cachedResponse.cylRequiresRevalidation()

            // 只有当响应不是新鲜的，或者它新鲜但服务器要求重新验证(no-cache)时，才添加条件头
            if !isFresh || requiresRevalidation {
                if let etag = cachedResponse.cylETag() {
                    appendRequestHeader("If-None-Match: \(etag)")
                }
                if let lastModified = cachedResponse.cylLastModified() {
                    appendRequestHeader("If-Modified-Since: \(lastModified)")
                }
            }
        }

        cylcurl_easy_setopt_slist(easyHandle, CURLOPT_HTTPHEADER, requestHeaderFields)
    }

    private func populateRequestBody(_ easyHandle: UnsafeMutableRawPointer) {
        let request: URLRequest = frozenRequest
        let method = request.httpMethod ?? kCYLHTTPMethodGet

        // NSURLSession内部会把HTTPBody统一转换到HTTPBodyStream，因此不用单独处理HTTPBody字段
        guard let bodyStream = request.httpBodyStream else {
            if method == kCYLHTTPMethodPut {
                cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_INFILESIZE_LARGE, 0)
            } else if method == kCYLHTTPMethodPost {
                cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_POSTFIELDSIZE_LARGE, 0)
            }
            return
        }

        inputStream = bodyStream

        // 用read_cb回调函数来读取需要传输的数据
        cylcurl_easy_setopt_read_callback(easyHandle, CURLOPT_READFUNCTION, cylCurlReadCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_READDATA, opaqueSelf)

        // Every method with a body other than POST sends it as an upload; CURLOPT_CUSTOMREQUEST keeps the method name.
        let sendsAsUpload = method != kCYLHTTPMethodPost && method != kCYLHTTPMethodPut
            && method != kCYLHTTPMethodGet && method != kCYLHTTPMethodHead
        if sendsAsUpload {
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_UPLOAD, 1)
        }

        guard let contentLength = request.value(forHTTPHeaderField: "Content-Length") else {
            // chunked模式不发送Expect，保持和NSURLSession的行为一致
            appendRequestHeader("Expect:")
            // 未设置Content-Length的情况，把totalBytesExpected设置为-1
            totalBytesExpected = -1
            return
        }

        let length = (contentLength as NSString).longLongValue
        totalBytesExpected = length

        if method == kCYLHTTPMethodPut || sendsAsUpload {
            cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_INFILESIZE_LARGE, curl_off_t(length))
            return
        }

        if method == kCYLHTTPMethodGet || method == kCYLHTTPMethodHead {
            // GET/HEAD方法不需要设置body
            return
        }

        // 其他情况，都以POST的方式指定Content-Length
        cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_POSTFIELDSIZE_LARGE, curl_off_t(length))
    }

    // 把 timeoutInterval 归一化成 libcurl 可安全使用的空闲超时秒数，返回 0 表示不设置空闲超时。
    // timeoutInterval 是业务可任意赋值的 double，实践中出现过 INFINITY（用来表达"不限超时"）。
    // 直接强转成 long 会饱和成 LONG_MAX，libcurl 换算毫秒时溢出为负值，请求会被误判为超时。
    private func idleTimeoutSeconds(for timeoutInterval: TimeInterval) -> Int {
        if timeoutInterval.isNaN || timeoutInterval <= 0 {
            cylLogInfo("EC-Timeout", String(format: "Request timeout interval %.1f is unusable, idle timeout disabled for URL: %@",
                                            timeoutInterval, frozenURLString))
            return 0
        }

        // 不足 1 秒的取值向上取整，避免被截断成 0 而静默失去超时保护
        let seconds = ceil(timeoutInterval)
        if seconds > Double(kCYLCurlMaxIdleTimeoutSeconds) {
            cylLogInfo("EC-Timeout", String(format: "Request timeout interval %.1f exceeds supported maximum, clamped to %ld seconds for URL: %@",
                                            timeoutInterval, kCYLCurlMaxIdleTimeoutSeconds, frozenURLString))
            return kCYLCurlMaxIdleTimeoutSeconds
        }

        return Int(seconds)
    }

    private var opaqueSelf: UnsafeMutableRawPointer {
        return Unmanaged.passUnretained(self).toOpaque()
    }

    private func configEasyHandle(_ easyHandle: UnsafeMutableRawPointer) -> NSError? {
        let configuration: CYLCurlConfiguration = resolvedConfiguration

        // 假如是quic这个framework，由于使用的boringssl无法访问苹果native CA，需要从Bundle中读取CA
        if CYLCurlGlobal.supportsHTTP3 {
            guard let filePath = Bundle.module.path(forResource: "cacert", ofType: "pem") else {
                return NSError(domain: "fail to load CA certificate.", code: -3)
            }
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_CAINFO, filePath)
        }

        // 是否设置自定义根证书
        if let caFilePath = configuration.caFilePath {
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_CAINFO, caFilePath)
        }

        // 配置证书校验
        if !configuration.certificateValidationEnabled {
            cylLogInfo("EC-SSL", "Certificate validation disabled")
        }
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_SSL_VERIFYPEER, configuration.certificateValidationEnabled ? 1 : 0)

        // 配置域名校验: 0 不校验，2 校验域名是否存在于证书中且匹配
        if !configuration.domainNameVerificationEnabled {
            cylLogInfo("EC-SSL", "Domain name verification disabled")
        }
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_SSL_VERIFYHOST, configuration.domainNameVerificationEnabled ? 2 : 0)

        // 设置公钥固定
        if let keyPath = configuration.publicKeyPinningKeyPath {
            cylLogInfo("EC-SSL", "Using public key pinning for host: \((frozenRequest.url as NSURL?)?.host ?? "(null)")")
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_PINNEDPUBLICKEY, keyPath)
        }

        let proxyServer: String?
        if let explicit = configuration.proxyServer, !explicit.isEmpty {
            // 若显式配置了代理地址，则无条件使用该代理
            proxyServer = explicit
        } else {
            proxyServer = CYLCurlProxySetting.proxyServer(for: frozenRequest.url)
        }

        // 无代理时才需要提前解析域名
        let shouldRequestDirectly = (proxyServer ?? "").isEmpty
        if (configuration.dnsResolver != nil || configuration.dnsResolveHandler != nil) && shouldRequestDirectly {
            let startTime = Date().timeIntervalSince1970
            if preResolveDomain(easyHandle) {
                resolveDomainTimeInterval = Date().timeIntervalSince1970 - startTime
                usedCustomDNSResolverResult = true
            }
        }

        // 设置cookie
        if CYLCurlGlobal.builtInCookieStorageEnabled, resolvedConfiguration.useBuiltInCookieStorage {
            let hasOwnCookieHeader = frozenRequest.value(forHTTPHeaderField: "Cookie") != nil
            if followsRedirectsItself {
                // libcurl follows redirects itself: CURLOPT_COOKIE would go to every host on the way, so use its cookie
                // engine, which sends a cookie only to the host, path and scheme it belongs to, and which also keeps
                // the cookies a redirect response sets for the next hop. It is always on, and seeded with every stored
                // cookie (the redirect target may be another host). A request with its own Cookie header gets no stored
                // cookies, so the server never sees two Cookie headers.
                cylcurl_easy_setopt_string(easyHandle, CURLOPT_COOKIEFILE, "")
                if !hasOwnCookieHeader {
                    for line in CYLCurlCookieStorage.shared.netscapeLines() {
                        cylcurl_easy_setopt_string(easyHandle, CURLOPT_COOKIELIST, line)
                    }
                }
            } else if !hasOwnCookieHeader, let cookieString = CYLCurlCookieStorage.shared.cookieString(for: frozenRequest.url) {
                cylcurl_easy_setopt_string(easyHandle, CURLOPT_COOKIE, cookieString)
            }
        }

        if let proxyServer, !proxyServer.isEmpty {
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_PROXY, proxyServer)
            cylLogInfo("EC-Proxy", "Using proxy: \(proxyServer)")
        } else {
            cylLogDebug("EC-Proxy", "No proxy configured")
        }

        // 设置debug回调函数以输出日志（日志级别保持全局配置）
        if CYLCurlLogger.currentLogLevel().rawValue >= CYLCurlLogLevel.debug.rawValue {
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_VERBOSE, 1)
            cylcurl_easy_setopt_debug_callback(easyHandle, CURLOPT_DEBUGFUNCTION, cylCurlDebugCallback)
        }

        // 设置header回调函数处理收到的响应的header数据
        cylcurl_easy_setopt_write_callback(easyHandle, CURLOPT_HEADERFUNCTION, cylCurlHeaderCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_HEADERDATA, opaqueSelf)

        // 设置write回调函数处理收到的响应的body数据
        cylcurl_easy_setopt_write_callback(easyHandle, CURLOPT_WRITEFUNCTION, cylCurlWriteCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_WRITEDATA, opaqueSelf)

        // 设置progress_callback以响应任务取消
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_NOPROGRESS, 0)
        cylcurl_easy_setopt_xferinfo_callback(easyHandle, CURLOPT_XFERINFOFUNCTION, cylCurlProgressCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_XFERINFODATA, opaqueSelf)

        // 开启TCP keep alive
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_TCP_KEEPALIVE, 1)
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_MAXAGE_CONN, kCYLCurlMaxConnectionIdleAgeSeconds)

        // 设置连接超时时间
        let connectTimeout: TimeInterval
        if let perRequest = URLProtocol.property(forKey: kCYLCurlConnectTimeoutIntervalKey, in: request) as? NSNumber {
            connectTimeout = perRequest.doubleValue
            cylLogDebug("EC-Timeout", String(format: "Using per-request connect timeout: %.1f seconds", connectTimeout))
        } else {
            connectTimeout = configuration.connectTimeoutInterval
        }
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_CONNECTTIMEOUT_MS, saturatingInt(connectTimeout * 1000))

        // 设置请求超时时间（空闲超时模式）：使用 LOW_SPEED_LIMIT + LOW_SPEED_TIME 模拟空闲超时
        let idleTimeout = idleTimeoutSeconds(for: frozenRequest.timeoutInterval)
        if idleTimeout > 0 {
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_LOW_SPEED_LIMIT, 1)
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_LOW_SPEED_TIME, idleTimeout)
        }

        // 开启重定向
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_FOLLOWLOCATION, followsRedirectsItself ? 1 : 0)

        // 为了线程安全，设置NOSIGNAL
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_NOSIGNAL, 1)
        // libcurl's threaded resolver: curl_easy_cleanup waits for a resolver thread whose lookup is still running, which
        // would stop the single network thread (and every transfer) for as long as the lookup hangs. With QUICK_EXIT it
        // detaches that thread, which frees its own data when the lookup returns (lib/asyn-thrdd.c, async_thrdd_destroy).
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_QUICK_EXIT, 1)
        return nil
    }

    /// [EN] Whether libcurl itself follows redirects. Not when the configuration turns it off, nor when the method is a custom
    /// one (libcurl keeps DELETE or PATCH after a 303 instead of switching to GET), nor when a resolver maps hosts (libcurl
    /// would resolve the next hop by the system DNS): the redirect then goes to the URL loading system, which asks again
    /// for every hop, with the method, body and credentials corrected by `redirectRequest`.
    /// [CN] 是否由 libcurl 自己跟随重定向。配置关闭、自定义方法（303 后 libcurl 仍保留 DELETE/PATCH）、或设置了域名映射
    /// （libcurl 会用系统 DNS 解析下一跳）时都不是：此时重定向交给 URL 加载系统，每一跳重新走本协议。
    private var followsRedirectsItself: Bool {
        let configuration: CYLCurlConfiguration = resolvedConfiguration
        guard configuration.enableBuiltInRedirection else { return false }
        if configuration.dnsResolver != nil || configuration.dnsResolveHandler != nil { return false }
        switch (frozenRequest.httpMethod ?? kCYLHTTPMethodGet).uppercased() {
        case kCYLHTTPMethodGet, kCYLHTTPMethodHead, kCYLHTTPMethodPost, kCYLHTTPMethodPut: return true
        default: return false
        }
    }

    /// [EN] The request that follows a redirect, by the same rules as the Cronet side (`CYLHop`): the credentials stay behind
    /// when the host changes or https becomes http; a 303 (and a POST after 301 or 302) becomes a GET without a body.
    /// [CN] 重定向后的请求，规则与 Cronet 一侧（`CYLHop`）一致：主机变化或 https 降为 http 时丢弃凭据；303（以及 301/302 后的
    /// POST）改为不带 body 的 GET。
    private func redirectRequest(to target: URL, status: Int, from source: URL?) -> URLRequest {
        let redirected = (frozenRequest! as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.removeProperty(forKey: kCYLCurlHandledKey, in: redirected)
        redirected.url = target
        let method = (frozenRequest.httpMethod ?? kCYLHTTPMethodGet).uppercased()
        if status == 303 && method != kCYLHTTPMethodHead || (status == 301 || status == 302) && method == kCYLHTTPMethodPost {
            redirected.httpMethod = kCYLHTTPMethodGet
            redirected.httpBody = nil
            redirected.httpBodyStream = nil
            redirected.setValue(nil, forHTTPHeaderField: "Content-Type")
            redirected.setValue(nil, forHTTPHeaderField: "Content-Length")
        }
        if target.host != source?.host || (source?.scheme == "https" && target.scheme != "https") {
            redirected.setValue(nil, forHTTPHeaderField: "Authorization")
            redirected.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        return redirected as URLRequest
    }

    private func preResolveDomain(_ easyHandle: UnsafeMutableRawPointer) -> Bool {
        guard let url = frozenRequest.url as NSURL?, let host = url.host else {
            return false
        }

        let resolvedPort: Int
        if let port = url.port {
            resolvedPort = port.intValue
        } else {
            switch url.scheme?.lowercased() {
            case "https": resolvedPort = 443
            case "http": resolvedPort = 80
            default: return false
            }
        }

        // An IP literal (IPv4, or IPv6 without brackets as NSURL gives it) needs no mapping, and in an entry it would be misread.
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) { return false }

        cylLogInfo("EC-DNS", "Using custom DNS resolver for domain: \(host)")

        let startTime = CFAbsoluteTimeGetCurrent()
        let address = resolvedConfiguration.dnsResolver.map { $0.resolveDomain(host) }
            ?? resolvedConfiguration.dnsResolveHandler?(host)
        let endTime = CFAbsoluteTimeGetCurrent()

        let resolutionTime = (endTime - startTime) * 1000 // 转换为毫秒
        resolveDomainTimeInterval = resolutionTime

        guard let address else {
            cylLogError("EC-DNS", "Custom DNS resolver returned nil for domain: \(host)")
            return false
        }

        cylLogDebug("EC-DNS", "Resolved \(host) to IPs: \(address)")
        cylLogDebug("EC-DNS", String(format: "DNS resolution took %.2fms", resolutionTime))

        // CURLOPT_CONNECT_TO, not a CURLOPT_RESOLVE entry for the host itself: that entry would go into the DNS cache
        // that every handle of CYLCurlManager shares, so one client's mapping would reach all other clients and the host
        // app. A connect-to entry is part of the connection key; the host name stays in the Host header, SNI and
        // certificate check.
        let addresses = address.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
            .filter { !$0.isEmpty }
        guard let first = addresses.first else {
            cylLogError("EC-DNS", "Custom DNS resolver returned no address for domain: \(host)")
            return false
        }
        func bracketed(_ ip: String) -> String { ip.contains(":") ? "[\(ip)]" : ip }
        let target: String
        if addresses.count == 1 {
            target = bracketed(first)
        } else {
            // Several addresses: libcurl takes one connect target, but a resolve entry can hold many and libcurl then tries
            // the next when one fails. So the target is a generated name that exists only for this address list, and only
            // that name gets the resolve entry: the shared DNS cache holds nothing under the real host name.
            // The name hashes the sorted list (a resolver that rotates its answers keeps one name and its connections); the
            // entry keeps the resolver's order, and the leading "+" makes it permanent so one name costs one cache entry.
            target = "cylmap-\(cylStableHash("\(host):\(resolvedPort):\(addresses.sorted().joined(separator: ","))")).invalid"
            mappedResolveList = curl_slist_append(mappedResolveList, "+\(target):\(resolvedPort):\(addresses.joined(separator: ","))")
            guard mappedResolveList != nil else { return false }
            cylcurl_easy_setopt_slist(easyHandle, CURLOPT_RESOLVE, mappedResolveList)
        }
        // Format: {host}:{port}:{target}: (an empty last field keeps the port)
        resolveList = curl_slist_append(resolveList, "\(host):\(resolvedPort):\(target):")
        if resolveList != nil {
            cylcurl_easy_setopt_slist(easyHandle, CURLOPT_CONNECT_TO, resolveList)
            return true
        }
        return false
    }

    /// FNV-1a of the text as 16 hex digits: stable across runs, so the same address list gives the same generated name.
    private func cylStableHash(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(format: "%016llx", hash)
    }

    // 过滤Accept-Encoding头部，只保留libcurl支持的编码方法（gzip和deflate）
    private func filterSupportedEncodings(_ acceptEncoding: String) -> String? {
        if acceptEncoding.isEmpty {
            return nil
        }

        let supported: Set<String> = ["gzip", "deflate", "identity"]
        var filtered: [String] = []

        for encoding in acceptEncoding.components(separatedBy: ",") {
            // 清理每个编码值（去除空格和质量值）
            var clean = encoding.trimmingCharacters(in: .whitespaces)

            // 如果包含质量值（如 "gzip;q=0.8"），只取编码名称部分
            let semicolon = (clean as NSString).range(of: ";")
            if semicolon.location != NSNotFound {
                clean = (clean as NSString).substring(to: semicolon.location).trimmingCharacters(in: .whitespaces)
            }

            if supported.contains(clean.lowercased()) {
                filtered.append(encoding) // 保留原始格式（包括质量值）
            } else {
                cylLogDebug("EC-Headers", "Filtering out unsupported encoding: \(clean)")
            }
        }

        return filtered.isEmpty ? nil : filtered.joined(separator: ",")
    }

    // 将拦截到的request中的header字段，转换为一个curl list
    private func convertHeadersToCurlSlist(_ headers: [String: String]) -> UnsafeMutablePointer<curl_slist>? {
        var headerFields: UnsafeMutablePointer<curl_slist>?
        var userAgentPresent = false

        func isHeader(_ key: String, _ name: String) -> Bool {
            return key.caseInsensitiveCompare(name) == .orderedSame
        }

        for (key, value) in headers {
            // Content-Length 用 CURLOPT_POSTFIELDSIZE_LARGE 指定，透传会导致 POST 重定向为 GET 时出错
            if isHeader(key, "Content-Length") {
                continue
            }
            // Accept-Encoding 已在 populateRequestHeader 中单独处理
            if isHeader(key, "Accept-Encoding") {
                continue
            }
            // 跳过内部配置头，不发送给服务器
            if isHeader(key, kCYLCurlConfigurationHeaderKey) {
                continue
            }
            if isHeader(key, "User-Agent") {
                userAgentPresent = true
            }

            let header = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(key);" : "\(key): \(value)"
            headerFields = curl_slist_append(headerFields, header)
        }

        // 如果没有提供User-Agent，则添加默认的
        if !userAgentPresent {
            headerFields = curl_slist_append(headerFields, "User-Agent: CYLCurl/\(kCYLCurlSDKVersion)")
        }

        // 携带版本信息的自定义头
        headerFields = curl_slist_append(headerFields, "x-cylcurl-version: \(kCYLCurlSDKVersion)")

        return headerFields
    }

    // MARK: - libcurl callbacks

    fileprivate func didReceiveHeader(_ data: Data) {
        // Header bytes are mostly ASCII; a server that sends other bytes is read as Latin-1 instead of losing the line.
        guard var headerLine = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return }
        headerLine = headerLine.trimmingCharacters(in: .whitespacesAndNewlines)

        if (headerLine as NSString).hasPrefix("HTTP/") {
            // 头部首行，标识新的头部开始
            currentResponse.reset()

            let components = headerLine.components(separatedBy: " ")
            if components.count >= 2 {
                currentResponse.httpVersion = components[0]
                currentResponse.statusCode = (components[1] as NSString).integerValue
                currentResponse.reasonPhrase = components.dropFirst(2).joined(separator: " ")
            }

            cylLogInfo("EC-Response", "Received response: \(currentResponse.statusCode) \(currentResponse.reasonPhrase ?? "(null)")")
            cylLogDebug("EC-Response", "Processing \(currentResponse.httpVersion ?? "(null)") response")
        } else {
            let line = headerLine as NSString
            // `Name:value` is valid too, and the value is trimmed of its leading blanks.
            let delimiter = line.range(of: ":")
            if delimiter.location != NSNotFound {
                let key = line.substring(to: delimiter.location)
                let value = line.substring(from: delimiter.location + delimiter.length)
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \t"))

                // 设置cookie
                if key.caseInsensitiveCompare("set-cookie") == .orderedSame && CYLCurlGlobal.builtInCookieStorageEnabled
                    && resolvedConfiguration.useBuiltInCookieStorage {
                    CYLCurlCookieStorage.shared.setCookie(string: value, for: currentHopURL())
                    cylLogDebug("EC-Response", "Cookie set: \(value)")
                }

                if let existing = currentResponse.headers[key] {
                    currentResponse.headers[key] = "\(existing), \(value)"
                } else {
                    currentResponse.headers[key] = value
                }
            }
        }

        // 尾行，标识当前头部读取结束
        if headerLine.isEmpty {
            didReceiveEndOfHeaders()
        }
    }

    /// [EN] The URL whose response is being read: the redirect target once libcurl has followed one.
    /// [CN] 当前响应所属的 URL：libcurl 跟随重定向后是目标地址。
    private func currentHopURL() -> URL? {
        var effective: UnsafeMutablePointer<CChar>?
        if let easyHandle, cylcurl_easy_getinfo_string(easyHandle, CURLINFO_EFFECTIVE_URL, &effective) == CURLE_OK,
           let effective, let url = URL(string: String(cString: effective)) {
            return url
        }
        return frozenRequest.url
    }

    private func didReceiveEndOfHeaders() {
        let statusCode = currentResponse.statusCode
        let reasonPhrase = currentResponse.reasonPhrase

        // 1xx/CONNECT 为中间态，不保存到 metrics
        if isInformationalStatusCode(statusCode) || isConnectEstablishedStatusCode(statusCode, reasonPhrase) {
            currentResponse.reset()
            return
        }

        guard let url = frozenRequest.url,
              let httpResponse = HTTPURLResponse(url: url,
                                                 statusCode: statusCode,
                                                 httpVersion: currentResponse.httpVersion,
                                                 headerFields: currentResponse.headers) else {
            return
        }

        transactionMetricsResponse = httpResponse

        // 处理304 Not Modified响应
        // 更新缓存并获取更新后的响应
        if statusCode == 304 && cacheInUse,
           let updated = CYLCurlGlobal.responseCache.updateCachedResponse(headers: currentResponse.headers,
                                                                          for: frozenRequest) {
            invokeOnClientThread {
                if !self.clientNotified.value {
                    self.client?.urlProtocol(self, didReceive: updated.response, cacheStoragePolicy: .notAllowed)
                    self.client?.urlProtocol(self, didLoad: updated.data)
                }
            }
            return
        }

        if isRedirectionStatusCode(statusCode) {
            let location = currentResponse.headers.first {
                $0.key.caseInsensitiveCompare("Location") == .orderedSame
            }?.value
            // A 3xx without Location (304, 300) is the response itself: it is delivered, whoever follows redirects.
            if let location {
                if followsRedirectsItself {
                    // libcurl follows it: this is an intermediate response
                    currentResponse.reset()
                    return
                }
                // The redirect goes to the URL loading system, which follows it or not.
                cylLogDebug("EC-Response", "Handling redirect to: \(location)")
                let redirectedRequest = redirectRequest(to: URL(string: location, relativeTo: url)?.absoluteURL ?? url,
                                                        status: statusCode, from: url)
                // The hand-over is this request's last word to its client: `clientNotified` is set with it, so the
                // completion of the transfer (it usually ends right after a redirect response) cannot send "finished"
                // or a failure after it. Without that, the URL loading system could end the task with the redirect
                // response and an empty body instead of following the redirect.
                invokeOnClientThread {
                    if self.clientNotified.setIfNeeded() {
                        self.client?.urlProtocol(self, wasRedirectedTo: redirectedRequest, redirectResponse: httpResponse)
                    }
                }
                currentResponse.reset()
                return
            }
        }

        invokeOnClientThread {
            if !self.clientNotified.value {
                self.client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
            }
        }
        currentResponse.isFinalResponse = true

        // 仅在最终响应首包前决定是否在内存中缓冲以用于缓存。
        // 若无上限，巨大GET响应会导致缓冲区反复扩容。
        if cacheInUse && isFrozenGET && isPotentiallyCacheableStatusCode(statusCode) {
            // 检查Cache-Control: no-store，遇到则不缓冲
            let cacheControl = currentResponse.headers["Cache-Control"] ?? currentResponse.headers["cache-control"] ?? ""
            if !cacheControl.lowercased().contains("no-store") {
                shouldBufferBodyForCache = true

                // 依据Content-Length和阈值预判是否值得在内存中缓冲
                let lengthString = currentResponse.headers["Content-Length"] ?? currentResponse.headers["content-length"]
                let contentLength = UInt64(bitPattern: (lengthString as NSString?)?.longLongValue ?? 0)
                let limit = UInt64(resolvedConfiguration.maximumCacheableBodyBytes)

                if contentLength > 0 && contentLength > limit {
                    // 预判超过阈值，直接放弃缓冲
                    shouldBufferBodyForCache = false
                    receivedResponseData = nil
                    bufferedCacheBytes = 0
                } else {
                    let capacity = min(contentLength, limit)
                    if capacity > 0 {
                        receivedResponseData = Data(capacity: Int(clamping: capacity))
                    } else if receivedResponseData == nil {
                        receivedResponseData = Data()
                    }
                }
            }
        }
    }

    fileprivate func didReceiveBody(_ data: Data) {
        // 收集响应数据用于缓存（带内存上限保护）
        if shouldBufferBodyForCache {
            let count = UInt(data.count)
            if bufferedCacheBytes + count <= resolvedConfiguration.maximumCacheableBodyBytes {
                receivedResponseData?.append(data)
                bufferedCacheBytes += count
            } else {
                // 累计大小超过阈值，立即放弃内存缓存并释放已缓存数据，保证内存峰值受控
                shouldBufferBodyForCache = false
                receivedResponseData = nil
                bufferedCacheBytes = 0
            }
        }

        // 只有确认已经读取了最后一个响应，接受的数据才视为有效数据
        if currentResponse.isFinalResponse {
            // 将客户端回调切回协议调度线程
            invokeOnClientThread {
                if !self.clientNotified.value {
                    self.client?.urlProtocol(self, didLoad: data)
                }
            }
        }
    }

    fileprivate func readBody(into buffer: UnsafeMutableRawPointer, maxLength: Int) -> Int {
        guard let inputStream, !shouldCancel.value else {
            return Int(CURL_READFUNC_ABORT)
        }

        if inputStream.streamStatus == .notOpen {
            inputStream.open()
        }

        let bytesRead = inputStream.read(buffer.assumingMemoryBound(to: UInt8.self), maxLength: maxLength)
        if bytesRead < 0 {
            return Int(CURL_READFUNC_ABORT)
        }

        totalBytesSent += Int64(bytesRead)

        uploadProgressUpdateBlock?(frozenRequest, Int64(bytesRead), totalBytesSent, totalBytesExpected)

        return bytesRead
    }

    fileprivate var isCancelRequested: Bool {
        return shouldCancel.value
    }

    // MARK: - 调度线程封装与清理

    @objc(_invokeBlockOnClientThread:)
    private func invokeBlockOnClientThread(_ box: Any) {
        (box as? CYLCurlBox<() -> Void>)?.value()
    }

    private func invokeOnClientThread(_ block: @escaping () -> Void) {
        guard let clientThread else { return }
        if Thread.current === clientThread {
            block()
            return
        }
        // 必须在协议调度线程/RunLoop模式下执行所有 client 回调，避免CFNetwork内部状态被跨线程访问导致竞态
        perform(#selector(invokeBlockOnClientThread(_:)),
                on: clientThread,
                with: CYLCurlBox(block),
                waitUntilDone: false,
                modes: clientRunLoopModes.isEmpty ? [RunLoop.Mode.default.rawValue] : clientRunLoopModes)
    }

    private func cleanupIfNeeded() {
        if !cleanedUp.setIfNeeded() {
            return
        }
        // easy 句柄由 Manager 在 curl_multi_remove_handle 之后统一销毁
        if let inputStream {
            if inputStream.streamStatus == .open {
                inputStream.close()
            }
            self.inputStream = nil
        }
        if requestHeaderFields != nil {
            curl_slist_free_all(requestHeaderFields)
            requestHeaderFields = nil
        }
        if resolveList != nil {
            curl_slist_free_all(resolveList)
            resolveList = nil
        }
        if mappedResolveList != nil {
            curl_slist_free_all(mappedResolveList)
            mappedResolveList = nil
        }
        easyHandle = nil
    }

    // MARK: - 多实例配置支持

    /// 将CYLCurlProtocol安装到带有特定配置的session配置中，每个session可以拥有自己的网络设置
    @objc(installIntoSessionConfiguration:withConfiguration:)
    open class func install(into sessionConfig: URLSessionConfiguration, with curlConfig: CYLCurlConfiguration) {
        _ = CYLCurlGlobal.setup

        // 生成唯一的配置ID
        let configID = UUID().uuidString

        // 将配置存储到管理器
        CYLCurlConfigurationManager.shared.setConfiguration(curlConfig, forID: configID)

        // 将配置ID注入到session的HTTPAdditionalHeaders中
        var headers = sessionConfig.httpAdditionalHeaders ?? [:]
        headers[kCYLCurlConfigurationHeaderKey] = configID
        sessionConfig.httpAdditionalHeaders = headers

        // 安装protocol到session
        var protocols: [AnyClass] = sessionConfig.protocolClasses ?? []
        protocols.insert(self, at: 0)
        sessionConfig.protocolClasses = protocols

        cylLogInfo("EC-MultiInstance", "Installed configuration \(configID) into session")
    }

    /// 替换默认配置（`sharedSession` 拦截及未安装配置的请求使用），传入的配置会被复制
    /// [EN] Replaces the default configuration (used by `sharedSession` interception and by requests without an
    /// installed configuration). The configuration is copied.
    @objc(setDefaultConfiguration:)
    open class func setDefaultConfiguration(_ configuration: CYLCurlConfiguration) {
        _ = CYLCurlGlobal.setup
        CYLCurlConfigurationManager.shared.defaultConfiguration = configuration.copy()
    }

    /// 获取当前默认配置
    @objc(defaultConfiguration)
    open class func defaultConfiguration() -> CYLCurlConfiguration {
        return CYLCurlConfigurationManager.shared.defaultConfiguration
    }
}

// MARK: - libcurl C callbacks

private func cylCurlProtocol(_ userdata: UnsafeMutableRawPointer) -> CYLCurlProtocol {
    return Unmanaged<CYLCurlProtocol>.fromOpaque(userdata).takeUnretainedValue()
}

// header回调函数，用于处理收到的header
private func cylCurlHeaderCallback(_ buffer: UnsafeMutablePointer<CChar>?, _ size: Int, _ nitems: Int,
                                   _ userdata: UnsafeMutableRawPointer?) -> Int {
    let totalSize = size * nitems
    guard let buffer, let userdata else { return totalSize }
    autoreleasepool {
        cylCurlProtocol(userdata).didReceiveHeader(Data(bytes: buffer, count: totalSize))
    }
    return totalSize
}

// write回调函数，用于处理收到的body
private func cylCurlWriteCallback(_ contents: UnsafeMutablePointer<CChar>?, _ size: Int, _ nmemb: Int,
                                  _ userp: UnsafeMutableRawPointer?) -> Int {
    let totalSize = size * nmemb
    guard let contents, let userp else { return totalSize }
    autoreleasepool {
        cylCurlProtocol(userp).didReceiveBody(Data(bytes: contents, count: totalSize))
    }
    return totalSize
}

// read回调函数，用于post等需要设置body数据的方法
private func cylCurlReadCallback(_ buffer: UnsafeMutablePointer<CChar>?, _ size: Int, _ nitems: Int,
                                 _ userp: UnsafeMutableRawPointer?) -> Int {
    guard let buffer, let userp else { return Int(CURL_READFUNC_ABORT) }
    return autoreleasepool {
        cylCurlProtocol(userp).readBody(into: UnsafeMutableRawPointer(buffer), maxLength: size * nitems)
    }
}

// progress回调：检查是否取消传输
private func cylCurlProgressCallback(_ clientp: UnsafeMutableRawPointer?, _: curl_off_t, _: curl_off_t,
                                     _: curl_off_t, _: curl_off_t) -> Int32 {
    guard let clientp else { return 0 }
    return cylCurlProtocol(clientp).isCancelRequested ? 1 : 0
}

// debug回调函数，输出libcurl的运行日志
private func cylCurlDebugCallback(_: UnsafeMutableRawPointer?, _ type: curl_infotype,
                                  _ data: UnsafeMutablePointer<CChar>?, _ size: Int,
                                  _: UnsafeMutableRawPointer?) -> Int32 {
    // 只在Debug级别下记录libcurl详细信息
    if CYLCurlLogger.currentLogLevel().rawValue < CYLCurlLogLevel.debug.rawValue {
        return 0
    }
    guard let data,
          let raw = String(data: Data(bytes: data, count: size), encoding: .utf8) else {
        return 0
    }
    // 移除末尾的换行符
    let message = raw.trimmingCharacters(in: .newlines)

    let line: String
    switch type {
    case CURLINFO_TEXT: line = "TEXT: \(message)"
    case CURLINFO_HEADER_IN: line = "HEADER_IN: \(message)"
    case CURLINFO_HEADER_OUT: line = "HEADER_OUT: \(message)"
    case CURLINFO_DATA_IN: line = "DATA_IN: \(size) bytes"
    case CURLINFO_DATA_OUT: line = "DATA_OUT: \(size) bytes"
    case CURLINFO_SSL_DATA_IN: line = "SSL_DATA_IN: \(size) bytes"
    case CURLINFO_SSL_DATA_OUT: line = "SSL_DATA_OUT: \(size) bytes"
    case CURLINFO_END: line = "END: \(message)"
    default: return 0
    }
    cylLogDebug("EC-libcurl", line)
    return 0
}
