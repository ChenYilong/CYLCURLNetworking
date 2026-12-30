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
private let kCYLCurlTimeoutMarkKey = "kCYLCurlTimeoutMarkKey"
private let kCYLCurlActivityBlockKey = "kCYLCurlActivityBlockKey"

private let kCYLCurlConnectTimeoutIntervalKey = "kCYLCurlConnectTimeoutIntervalKey"
// 内部 APM 监控去重依赖该标记，谨慎修改！
private let kCYLCurlHandledKey = "kCYLCurlHandledKey"
private let kCYLCurlRequestInterceptEnabledKey = "kCYLCurlRequestInterceptEnabledKey"

// Multi-instance configuration support
private let kCYLCurlConfigurationIDKey = "kCYLCurlConfigurationIDKey"
private let kCYLCurlConfigurationHeaderKey = "X-CYLCurl-Config-ID"
private let kCYLCurlIdleTimeoutKey = "kCYLCurlIdleTimeoutKey"

private let kCYLCurlMaxConnectionIdleAgeSeconds = 30

// 下发给 libcurl 的空闲超时上限。libcurl 8.24.0 用 16 位保存 CURLOPT_LOW_SPEED_TIME，更大的值会被它截到 65535。
private let kCYLCurlMaxIdleTimeoutSeconds = 65535

// RFC 7234 可能可缓存的状态码（实际可缓存性由 cylCachedResponse 决定）
private func isPotentiallyCacheableStatusCode(_ statusCode: Int) -> Bool {
    switch statusCode {
    case 200, 203, 204, 300, 301, 404, 405, 410, 414, 501:  // not 206: a part of a representation is never stored
        return true
    default:
        return false
    }
}

// How many redirects one request follows inside the protocol (built-in redirection with a host mapping or a custom method).
private let kCYLCurlMaxFollowedRedirects = 20

// With built-in redirection off the redirect is handed to the URL loading system, which gives no signal when the app
// refuses it. If no `stopLoading` (the app follows) arrives within this time after the hand-over, the app refused: the
// redirect response, its body and its ending are then delivered in one go, as the response of the request (until then they
// are held). A timer that runs late, because the loader thread was busy, waits one more period.
private let kCYLCurlRedirectDecisionGrace: TimeInterval = 0.5

// The body of a redirect response that waits for that decision: more than this ends the request with
// NSURLErrorDataLengthExceedsMaximum (the response arrives with it).
private let kCYLCurlMaxHeldRedirectBodyBytes = 8 * 1024 * 1024

// A request property that numbers the hops a request was handed on, so `task.currentRequest` shows whether the app followed.
private let kCYLCurlHopMarkKey = "kCYLCurlHopMarkKey"

// Request bodies are kept while they are read, up to this size, so libcurl can send them again after a 307/308 redirect or a
// retry on a new connection. A body that is larger cannot be sent again (the request then fails with
// NSURLErrorRequestBodyStreamExhausted).
private let kCYLCurlMaxReplayBodyBytes = 8 * 1024 * 1024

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
    private var bodyPaused = false  // network thread only
    private var hopAnswered = false  // network thread only: a final status of the current hop has arrived
    private var idleLimit = 0                      // seconds, as given to libcurl
    private var loadingStarted = DispatchTime.now()  // set by startLoading, before the transfer is enqueued
    private var lastMoved = DispatchTime.now()     // network thread only: when body or answer bytes last moved
    private var timeoutMark: CYLCurlAtomicFlag?
    private var activityBlock: (@Sendable () -> Void)?
    private var validatedResponse: CachedURLResponse?  // the cached answer whose validators the request carries
    private var lastHeard = DispatchTime(uptimeNanoseconds: 1)  // network thread only

    private func heard() {
        lastHeard = .now()
        lastMoved = .now()
        activityBlock?()
    }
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
    // Redirect hand-over. `handedOver`: this hop has sent its last word (a redirect) and its transfer only drains.
    // `awaitingApp`: the redirect went to the URL loading system, whose answer (stopLoading when it follows) is not yet known.
    private let handedOver = CYLCurlAtomicFlag(false)
    private let awaitingApp = CYLCurlAtomicFlag(false)
    private var redirectResponse: HTTPURLResponse?     // client thread only
    private var redirectRefused = false                // client thread only: the redirect response was delivered as the response
    private var redirectGraceOver = false              // client thread only: the grace period passed
    private var redirectGraceExtended = false          // client thread only: the timer was late, one more period was given
    private var redirectHandedOverAt = Date()          // client thread only
    private var redirectBodyTooLarge = false           // client thread only
    private var redirectFailure: NSError?              // network thread only: the redirect cannot go on, the request ends with this
    private var heldRedirectBody = Data()              // client thread only: body of the redirect response, until it is decided
    private var heldEnd: (succeed: Bool, error: NSError?)?  // client thread only: the transfer ended before it was decided
    private var followedHop: CYLCurlProtocol?          // client thread only: the hop that follows this one inside the protocol
    private var redirectDepth = 0
    // network thread only: a `Location` that libcurl followed had a user or password
    private var redirectCarriedCredentials = false
    // The request body as far as it was read (network thread only), for `seekBody`.
    private var bodyReplay = Data()
    private var bodyPosition = 0
    private var bodyReplayable = true
    private var bodyReached = false  // the stream gave end of data
    // Decided once, when the request starts: who follows redirects.
    private var followsRedirects = false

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
        CYLCurlConfigurationManager.shared.updateDefault { $0.httpVersion = version }
    }

    // 设置是否开启内部Gzip压缩（默认开启）
    @objc(setBuiltInGzipEnabled:)
    open class func setBuiltInGzipEnabled(_ enabled: Bool) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.enableBuiltInGzip = enabled }
    }

    // 设置CA证书文件路径，在使用自签名证书做测试时使用
    @objc(setSelfSignedCAFilePath:)
    open class func setSelfSignedCAFilePath(_ selfSignedCAFilePath: String) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.caFilePath = selfSignedCAFilePath }
    }

    // 是否开启内部重定向支持
    @objc(setBuiltInRedirectionEnabled:)
    open class func setBuiltInRedirectionEnabled(_ enabled: Bool) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.enableBuiltInRedirection = enabled }
    }

    // 设置是否开启调试日志 (保持向后兼容性)
    @objc(setDebugLogEnabled:)
    open class func setDebugLogEnabled(_ debugLogEnabled: Bool) {
        CYLCurlLogger.setLogLevel(debugLogEnabled ? .debug : .off)
    }

    // 设置DNS解析器
    /// [EN] The resolver is called on the loading thread that all requests share, before a request starts: it must answer
    /// from a cache at once (as HTTPDNS SDKs do), or it holds up every request.
    /// [CN] 解析器在所有请求共用的加载线程上、请求开始前调用：必须立即从缓存返回（HTTPDNS SDK 即如此），否则会拖住所有请求。
    @objc(setDNSResolver:)
    open class func setDNSResolver(_ dnsResolver: CYLCurlProtocolDNSResolver.Type) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.dnsResolver = dnsResolver }
    }

    /// [EN] The idle time of the request for libcurl (no data for this long ends it with `NSURLErrorTimedOut`), taken instead of
    /// `timeoutInterval`. A caller that gives the URL loading system a long `timeoutInterval` (which cannot see an upload
    /// progress) names the real one here.
    /// [CN] 请求交给 libcurl 的空闲超时（这么久没有数据就以 `NSURLErrorTimedOut` 结束），优先于 `timeoutInterval`。调用方给 URL 加载系统
    /// 设置很长的 `timeoutInterval`（它看不到上传进度）时，在这里给出真实值。
    @_spi(CYLCURLNetworking)
    public class func setIdleTimeout(_ seconds: TimeInterval, for request: NSMutableURLRequest) {
        URLProtocol.setProperty(NSNumber(value: seconds), forKey: kCYLCurlIdleTimeoutKey, in: request)
    }

    // 设置上传进度回调
    @objc(setUploadProgressUpdateBlockForRequest:uploadProgressUpdateBlock:)
    open class func setUploadProgressUpdateBlockFor(_ request: NSMutableURLRequest,
                                                    uploadProgressUpdate uploadProgressUpdateBlock: @escaping CYLCurlUploadProgressUpdateBlock) {
        URLProtocol.setProperty(CYLCurlBox(uploadProgressUpdateBlock), forKey: kCYLCurlUploadProgressUpdateBlockKey, in: request)
    }

    /// [EN] `block` runs on the network thread each time header or body bytes arrive. The URL loading system can hold back
    /// a response and its first bytes to find their type, so an owner that times the task cannot go by its delegate.
    /// [CN] 每当收到响应头或响应体数据时在网络线程调用 `block`。URL 加载系统可能为识别类型而扣留响应与首批数据。
    @_spi(CYLCURLNetworking) public class func setActivityBlockFor(_ request: NSMutableURLRequest, activity block: @escaping @Sendable () -> Void) {
        URLProtocol.setProperty(CYLCurlBox(block), forKey: kCYLCurlActivityBlockKey, in: request)
    }

    /// [EN] For an owner of the task that keeps its own timer: call the result right before cancelling for a timeout, so
    /// that the connection of the request is not used again. A cancel without it leaves the pool alone.
    /// [CN] 给自己计时的任务持有者：因超时而取消之前调用返回的闭包，该请求的连接不再复用；不调用则取消不影响连接池。
    @_spi(CYLCURLNetworking) public class func timeoutMarkFor(_ request: NSMutableURLRequest) -> @Sendable () -> Void {
        let mark = CYLCurlAtomicFlag(false)
        URLProtocol.setProperty(CYLCurlBox(mark), forKey: kCYLCurlTimeoutMarkKey, in: request)
        return { mark.value = true }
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
        CYLCurlConfigurationManager.shared.updateDefault { $0.connectTimeoutInterval = timeoutInterval }
        cylLogInfo("EC-Config", String(format: "Connect timeout set to %.1f seconds", timeoutInterval))
    }

    // 拦截域名白名单，传入nil时清除
    @objc(setHijackDomainWhiteList:)
    open class func setHijackDomainWhiteList(_ domainWhiteList: [String]?) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.domainWhiteList = domainWhiteList }
    }

    // 拦截域名黑名单，传入nil时清除
    @objc(setHijackDomainBlackList:)
    open class func setHijackDomainBlackList(_ domainBlackList: [String]?) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.domainBlackList = domainBlackList }
    }

    // 拦截URL路径黑名单，支持完全匹配、"/*"、"/**"，传入nil时清除
    @objc(setHijackUrlPathBlackList:)
    open class func setHijackUrlPathBlackList(_ urlPathBlackList: [String]?) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.urlPathBlackList = urlPathBlackList }
    }

    // 公钥固定(Public Key Pinning)使用的 PEM 公钥文件路径，传入nil时清除。
    // 支持 RSA 2048、RSA 4096、EC P-256、EC P-384；其他密钥（如 RSA 3072）即使固定值正确也会被拒绝。
    // Supported keys: RSA 2048, RSA 4096, EC P-256, EC P-384. A correct pin for another key (RSA 3072) is refused.
    // 从证书提取公钥: openssl x509 -in your-cert.pem -pubkey -noout -out publickey.pem
    @objc(setPublicKeyPinningKeyPath:)
    open class func setPublicKeyPinningKeyPath(_ publicKeyPath: String?) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.publicKeyPinningKeyPath = publicKeyPath }
    }

    // 设置是否开启证书校验，默认开启
    @objc(setCertificateValidationEnabled:)
    open class func setCertificateValidationEnabled(_ enabled: Bool) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.certificateValidationEnabled = enabled }
    }

    // 设置是否开启域名校验，默认开启
    @objc(setDomainNameVerificationEnabled:)
    open class func setDomainNameVerificationEnabled(_ enabled: Bool) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.domainNameVerificationEnabled = enabled }
    }

    // 设置手动代理服务器 [protocol://]user:password@host[:port]，传入nil时恢复系统代理设置
    @objc(setManualProxyServer:)
    open class func setManualProxyServer(_ proxyServerURL: String?) {
        _ = CYLCurlGlobal.setup
        CYLCurlConfigurationManager.shared.updateDefault { $0.proxyServer = proxyServerURL }
        CYLCurlProxySetting.setManualProxyServer(proxyServerURL)
    }

    // 设置是否启用HTTP缓存，默认启用
    @objc(setCacheEnabled:)
    open class func setCacheEnabled(_ enabled: Bool) {
        CYLCurlConfigurationManager.shared.updateDefault { $0.cacheEnabled = enabled }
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
        timeoutMark = (URLProtocol.property(forKey: kCYLCurlTimeoutMarkKey, in: request) as? CYLCurlBox<CYLCurlAtomicFlag>)?.value
        activityBlock = (URLProtocol.property(forKey: kCYLCurlActivityBlockKey, in: request) as? CYLCurlBox<@Sendable () -> Void>)?.value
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

    /// `nil` when the request names a configuration that is gone (its session became invalid): the default one has other
    /// pins, CA and mapping, so it must not stand in.
    private func resolveConfiguration() -> CYLCurlConfiguration? {
        // 尝试从protocol property中获取配置ID
        if let configID = URLProtocol.property(forKey: kCYLCurlConfigurationIDKey, in: request) as? String {
            cylLogDebug("EC-MultiInstance", "Using configuration \(configID) for request")
            return CYLCurlConfigurationManager.shared.configuration(forID: configID)
        }

        // 请求没有指定配置时使用默认配置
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
            && configuration.certificateValidationEnabled && configuration.domainNameVerificationEnabled
            && (configuration.proxyServer ?? "").isEmpty
    }

    private var isFrozenGET: Bool {
        return frozenRequest.httpMethod?.uppercased() == kCYLHTTPMethodGet
    }

    /// [EN] The cache takes part in this request (lookup, conditional headers, store): a GET that asks for no part of the
    /// representation (`Range`, `If-Range`), as a stored 206 would be given to other ranges and to whole-file requests.
    /// [CN] 缓存参与此请求（查找、条件头、存储）：只限不要求部分内容（`Range`、`If-Range`）的 GET，否则已存的 206 会被交给其他区间或整文件请求。
    private var cacheUsable: Bool {
        cacheInUse && isFrozenGET && frozenRequest.value(forHTTPHeaderField: "Range") == nil
            && frozenRequest.value(forHTTPHeaderField: "If-Range") == nil
    }

    /// `cachePolicy` of the request: the reload policies skip the stored answer and the conditional headers (the new answer is stored).
    private var ignoresCachedResponse: Bool {
        frozenRequest.cachePolicy == .reloadIgnoringLocalCacheData || frozenRequest.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData
    }

    private var cacheLookupAllowed: Bool { cacheUsable && !ignoresCachedResponse }
    private var answersFromCacheOnly: Bool { frozenRequest.cachePolicy == .returnCacheDataDontLoad }

    open override func startLoading() {
        loadingStarted = .now()
        // 创建请求快照，隔离外部修改
        frozenRequest = request

        cylLogInfo("EC-Protocol", "Starting request for URL: \(frozenURLString)")

        // 记录客户端调度线程与常用RunLoop模式
        clientThread = Thread.current
        clientRunLoopModes = [RunLoop.Mode.default.rawValue, RunLoop.Mode.common.rawValue]

        // 解析此请求应使用的配置
        guard let configuration = resolveConfiguration() else {
            resolvedConfiguration = CYLCurlConfiguration.defaultConfiguration()  // blank: the default one did not run this
            fail(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled,
                               userInfo: [NSLocalizedDescriptionKey: "The configuration of this request is gone"]))
            return
        }
        resolvedConfiguration = configuration
        followsRedirects = decideWhoFollowsRedirects()

        // 检查是否启用缓存以及是否是可缓存的请求
        var hitCachedResponse: CachedURLResponse?

        if cacheLookupAllowed,
           let cachedResponse = CYLCurlGlobal.responseCache.cachedResponse(for: frozenRequest) {
            let isFresh = cachedResponse.cylIsResponseStillFresh(for: frozenRequest)
            let requiresRevalidation = cachedResponse.cylRequiresRevalidation()

            if (isFresh && !requiresRevalidation) || answersFromCacheOnly {
                // 响应是新鲜的，且不需要因为 no-cache 等指令而重新验证
                hitCachedResponse = cachedResponse
                cylLogInfo("EC-Cache", "Cache hit for request: \(frozenURLString)")
            } else {
                // 陈旧或需要重新验证，条件请求头将在后续步骤中添加
                cylLogDebug("EC-Cache", "Cache validation: fresh=\(isFresh ? 1 : 0), requires_revalidation=\(requiresRevalidation ? 1 : 0)")
            }
        }

        // `returnCacheDataDontLoad`: the stored answer (also a stale one) or an error, never the network.
        if answersFromCacheOnly && hitCachedResponse == nil {
            fail(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorResourceUnavailable,
                               userInfo: [NSLocalizedDescriptionKey: "The cache has no answer for this request (cachePolicy returnCacheDataDontLoad)"]))
            return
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
        // Set once the list is complete: libcurl 8.24.0 copies it here, and the body setup appends `Expect:` to it.
        cylcurl_easy_setopt_slist(easyHandle, CURLOPT_HTTPHEADER, requestHeaderFields)

        // A line break in a name or value would be sent as a header line of its own.
        let unsafeHeader = (frozenRequest.allHTTPHeaderFields ?? [:]).contains { Self.hasControlCharacter($0.key) || Self.hasControlCharacter($0.value) }
        let refusal = unsafeHeader ? NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL, userInfo: [NSLocalizedDescriptionKey: "A header name or value has a control character"]) : nil

        if let error = refusal ?? configEasyHandle(easyHandle) {
            cylLogError("EC-Protocol", "Failed to configure easy handle: \(error.localizedDescription)")
            // handle 未添加到 multi，需手动 cleanup 避免泄漏
            curl_easy_cleanup(easyHandle)
            self.easyHandle = nil
            fail(with: error)
            return
        }

        // completion 强引用 self，保证传给 libcurl 的 unretained 指针在传输期间有效
        let hooks = CYLCurlTransferHooks(isCancelled: { self.isCancelRequested },
                                         ownerTimedOut: { self.timeoutMark?.value == true },
                                         body: CYLCurlUploadBody(state: { self.bodyState }, resume: { self.bodyPaused = false },
                                                                 answered: { self.hopAnswered }, rewind: {
                                                                     self.inputStream != nil && self.seekBody(offset: 0, origin: SEEK_SET) == CURL_SEEKFUNC_OK
                                                                 }, readToEnd: { self.bodyReached }),
                                         lastHeard: { self.lastHeard },
                                         // Without the app's DNS resolver: its time says nothing about a connection.
                                         started: loadingStarted + max(0, resolveDomainTimeInterval))
        CYLCurlManager.shared?.enqueue(easyHandle: easyHandle, url: frozenURLString, loaderTimeout: frozenRequest.timeoutInterval,
                                       hooks: hooks) { succeed, error, metrics in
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
        // The redirect could not go on (limit, a body that cannot be sent again): that is how the request ends.
        let succeed = succeed && redirectFailure == nil
        let error = redirectFailure ?? error
        // A hop that was handed on has done its work: the abort that follows `stopLoading` is not a failure of it.
        let aborted = handedOver.value && cancelled.value
        reportNetworkMetric(with: metrics, success: succeed || aborted, error: aborted ? nil : error)

        // 从 metrics 获取重定向信息（在 Manager 中 curl_easy_cleanup 之前已提取）
        let redirectCount = metrics?.redirectCount ?? 0

        // 如果发生重定向，获取最终URL
        var effectiveURL = frozenRequest.url
        if redirectCount > 0 {
            effectiveURL = metrics?.effectiveURL.flatMap(Self.hopURL)
        }

        // 如果请求成功且状态码可缓存，则尝试缓存响应（仅在内存中曾经缓冲成功时）
        // libcurl leaves user and password out of the effective URL, which is the cache key after a redirect: an answer
        // that was fetched with them would be given to a request without them.
        let answersCredentials = redirectCount > 0 && (redirectCarriedCredentials || hasUserInfo(frozenRequest.url))

        if succeed,
           !answersCredentials,
           isPotentiallyCacheableStatusCode(currentResponse.statusCode),
           cacheUsable,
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
            if self.awaitingApp.value && !self.redirectRefused && !self.clientNotified.value {
                // The app has not said yet whether it follows the redirect: the ending waits for that.
                self.heldEnd = (succeed, error)
                self.settleRedirect()
            } else {
                self.notifyEnd(succeed: succeed, error: error)
            }
            // 无论是否通知客户端，都必须清理资源（curl 此时已完成处理）
            self.cleanupIfNeeded()
        }
    }

    /// 仅在尚未通知客户端时发送结束回调
    private func notifyEnd(succeed: Bool, error: NSError?) {
        guard clientNotified.setIfNeeded() else { return }
        if cancelled.value {
            cylLogInfo("EC-Protocol", "Request cancelled, notifying client")
            client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        } else if succeed {
            cylLogDebug("EC-Protocol", "Request processing completed with status: \(currentResponse.statusCode)")
            client?.urlProtocolDidFinishLoading(self)
        } else {
            let failure = error ?? NSError(domain: "CYLCurlManager", code: -1)
            let curlCode = failure.userInfo["CYLCurlErrorCodeKey"].map { "\($0)" } ?? "none"
            cylLogError("EC-Protocol", "Request failed: \(failure.localizedDescription) (NSURLError=\(failure.code), CURLcode=\(curlCode))")
            client?.urlProtocol(self, didFailWithError: failure)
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
            self.followedHop?.stopLoading()
            if self.handedOver.value {
                // After a redirect was handed on, this hop says nothing more: the app followed it (or cancelled the task).
                _ = self.clientNotified.setIfNeeded()
                return
            }
            if !self.clientNotified.setIfNeeded() {
                return
            }
            self.client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        }
    }

    /// [EN] Delivers a handed-over redirect as the response of this request, once the grace period passed, the transfer
    /// ended and the app has not followed: the redirect response, the whole held body and the ending, in one go. Nothing
    /// is sent earlier, so nothing of the body can reach a request the app follows to. Whether the app followed is read
    /// from `task.currentRequest` (its hop mark changes), as `stopLoading` may still be on its way.
    /// [CN] 交出重定向后，等待时间已过、传输已结束且应用没有跟随时，把重定向响应作为本请求的响应交付：重定向响应、完整的暂存
    /// 响应体和结束回调一次发完。在此之前不发送任何内容，因此重定向响应体不会混入应用跟随后的请求。应用是否已跟随，看
    /// `task.currentRequest`（其 hop 标记会变化），因为 `stopLoading` 可能还在路上。
    private func settleRedirect() {
        guard redirectGraceOver, !clientNotified.value, !redirectRefused, let response = redirectResponse, let end = heldEnd else { return }
        if let current = task?.currentRequest,
           (URLProtocol.property(forKey: kCYLCurlHopMarkKey, in: current) as? Int ?? 0) != hopMark { return }
        redirectRefused = true
        heldEnd = nil
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if redirectBodyTooLarge {
            notifyEnd(succeed: false, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorDataLengthExceedsMaximum))
            return
        }
        if !heldRedirectBody.isEmpty { client?.urlProtocol(self, didLoad: heldRedirectBody) }
        heldRedirectBody = Data()
        notifyEnd(succeed: end.succeed, error: end.error)
    }

    /// [EN] The grace period ended (client thread). A timer that ran late, because the loader thread was busy, may be ahead
    /// of a `stopLoading` that is already queued: it waits one more period before it decides.
    /// [CN] 等待时间结束（客户端线程）。定时器因加载线程繁忙而迟到时，可能抢在已排队的 `stopLoading` 之前：再等一个周期才决定。
    private func redirectGraceEnded() {
        if !redirectGraceExtended, Date().timeIntervalSince(redirectHandedOverAt) > kCYLCurlRedirectDecisionGrace + 0.1 {
            redirectGraceExtended = true
            scheduleRedirectGrace()
            return
        }
        redirectGraceOver = true
        settleRedirect()
    }

    private func scheduleRedirectGrace() {
        perform(#selector(CYLCurlProtocol.invokeBlockOnClientThread(_:)),
                with: CYLCurlBox({ self.redirectGraceEnded() }),
                afterDelay: kCYLCurlRedirectDecisionGrace,
                inModes: clientRunLoopModes.isEmpty ? [RunLoop.Mode.default] : clientRunLoopModes.map { RunLoop.Mode($0) })
    }

    /// The number of hand-overs this request went through (0 for the first request).
    private var hopMark: Int { frozenRequest.flatMap { URLProtocol.property(forKey: kCYLCurlHopMarkKey, in: $0) as? Int } ?? 0 }

    /// [EN] The redirect cannot go on: the request ends with `error` (the transfer is stopped; the ending reports it).
    /// [CN] 重定向无法继续：请求以 `error` 结束（传输被中止，结束回调报告该错误）。
    private func endRedirect(with error: NSError) {
        redirectFailure = error
        shouldCancel.value = true
        CYLCurlManager.shared?.wakeup()
    }

    /// [EN] Follows a redirect inside this protocol: a new hop loads the target and reports to the same client, so the URL
    /// loading system (and the app's redirect delegate) never sees the redirect.
    /// [CN] 在协议内部跟随重定向：新的一跳加载目标并向同一个 client 汇报，URL 加载系统（以及应用的重定向代理）看不到这次重定向。
    private func followRedirect(_ next: URLRequest) {
        guard redirectDepth < kCYLCurlMaxFollowedRedirects else {
            return endRedirect(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorHTTPTooManyRedirects))
        }
        handedOver.value = true  // at once: the body of the redirect response follows on this thread
        invokeOnClientThread {
            guard self.clientNotified.setIfNeeded() else { return }
            let hop = CYLCurlProtocol(request: next, cachedResponse: nil, client: CYLCurlHopClient(owner: self))
            hop.redirectDepth = self.redirectDepth + 1
            self.followedHop = hop
            hop.startLoading()
        }
    }

    /// [EN] Hands a redirect to the URL loading system, which follows it (`stopLoading`) or refuses it (no call).
    /// [CN] 把重定向交给 URL 加载系统：跟随则调用 `stopLoading`，拒绝则没有任何调用。
    private func handOverRedirect(_ next: URLRequest, response: HTTPURLResponse) {
        // At once, on this thread: the body of the redirect response follows, and must find these set.
        handedOver.value = true
        awaitingApp.value = true
        // The request the app is asked about carries the next hop mark: `task.currentRequest` shows it once the app followed.
        let marked = (next as NSURLRequest).mutableCopy() as? NSMutableURLRequest
        marked.map { URLProtocol.setProperty(hopMark + 1, forKey: kCYLCurlHopMarkKey, in: $0) }
        let handedOn = (marked as URLRequest?) ?? next
        invokeOnClientThread {
            guard !self.clientNotified.value else { return }
            self.redirectResponse = response
            self.redirectHandedOverAt = Date()
            self.client?.urlProtocol(self, wasRedirectedTo: handedOn, redirectResponse: response)
            // No `stopLoading` within the grace period: the app refused (the URL loading system says nothing then).
            self.scheduleRedirectGrace()
        }
    }

    // MARK: - 性能指标

    /// The request as the app's observers get it: without the marks of this protocol, so that sending it once more goes
    /// through CYLCurl again, with the pins, CA and mapping of its configuration.
    private var observedRequest: URLRequest {
        let request = (frozenRequest! as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.removeProperty(forKey: kCYLCurlHandledKey, in: request)
        URLProtocol.removeProperty(forKey: kCYLCurlHopMarkKey, in: request)
        return request as URLRequest
    }

    private func notifyObservers(success: Bool, error: Error?, metrics: () -> CYLCurlTransactionMetrics) {
        let global = CYLCurlGlobal.metricsObserver
        let instance = resolvedConfiguration.transactionMetricsObserver
        if global == nil && instance == nil {
            return
        }
        let value = metrics()
        let request = observedRequest
        global?(request, success, error, value)
        instance?(request, success, error, value)
    }

    // 早期错误时通知 observer，metrics 全为 0（无网络活动）
    private func reportEarlyFailure(_ error: NSError) {
        notifyObservers(success: false, error: error) {
            let metrics = CYLCurlTransactionMetrics()
            metrics.request = observedRequest
            metrics.fetchStartDate = fetchStartDate
            return metrics
        }
        metricsObserverBlock?(observedRequest, false, error, 0, 0, 0, 0, 0, 0)
    }

    // 缓存命中时通知 observer，所有网络时间为 0
    private func reportCacheHitMetrics(with cachedResponse: CachedURLResponse) {
        notifyObservers(success: true, error: nil) {
            let metrics = CYLCurlTransactionMetrics()
            metrics.request = observedRequest
            metrics.response = cachedResponse.response
            metrics.fetchStartDate = fetchStartDate
            metrics.responseEndDate = Date()
            return metrics
        }
        metricsObserverBlock?(observedRequest, true, nil, 0, 0, 0, 0, 0, 0)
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
        metricsObserverBlock?(observedRequest,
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

        metrics.request = observedRequest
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
        // libcurl 8.24.0 takes the login of each hop from that hop's URL, so an absolute Location to the same origin would
        // lose it. Given as options it goes on to the same origin, and only there. A login with `%00`, which an option cannot
        // hold, is left to the URL, which ends the request as before (other control characters are accepted for HTTP).
        if let login = urlLogin(request.url) {
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_USERNAME, login.user)
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_PASSWORD, login.password)
        }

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
        // libcurl names a POST without a body as a form; without a body there is no type to name.
        if request.httpMethod == kCYLHTTPMethodPost, request.httpBodyStream == nil, request.httpBody == nil,
           request.value(forHTTPHeaderField: "Content-Type") == nil {
            appendRequestHeader("Content-Type:")
        }

        // 检查是否手动设置了Accept-Encoding头部
        if let manualAcceptEncoding = request.value(forHTTPHeaderField: "Accept-Encoding") {
            // 用户手动设置了Accept-Encoding头部，完全尊重用户的意图
            let trimmed = manualAcceptEncoding.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.lowercased() == "identity" {
                appendRequestHeader("Accept-Encoding: identity")
            } else if trimmed.isEmpty {
                // 用户设置了空的Accept-Encoding，明确禁用压缩
                cylLogDebug("EC-Headers", "Empty Accept-Encoding header detected, compression disabled by user")
            } else if let filtered = filterSupportedEncodings(trimmed), !filtered.isEmpty {
                cylcurl_easy_setopt_string(easyHandle, CURLOPT_ACCEPT_ENCODING, filtered)
                cylLogDebug("EC-Headers", "Using filtered Accept-Encoding: \(filtered)")
            } else {
                // 如果过滤后没有支持的编码，则不设置压缩
                cylLogDebug("EC-Headers", "No supported encodings found in manual Accept-Encoding: \(trimmed)")
            }
        } else if request.value(forHTTPHeaderField: "Range") != nil {
            // A part of a compressed answer cannot be decoded (NSURLSession asks the same way).
            appendRequestHeader("Accept-Encoding: identity")
        } else if resolvedConfiguration.enableBuiltInGzip {
            // 用户没有手动设置Accept-Encoding头部，使用内置gzip设置
            cylcurl_easy_setopt_string(easyHandle, CURLOPT_ACCEPT_ENCODING, "")
            cylLogDebug("EC-Headers", "Using built-in gzip encoding")
        }

        // 只对GET请求添加缓存相关条件头
        // cachedResponse 返回的要么是nil，要么是新鲜/可验证的
        // A validator of the app is its own question, and its 304 is its answer: none of ours is added to it.
        validatedResponse = nil
        if cacheLookupAllowed, request.value(forHTTPHeaderField: "If-None-Match") == nil,
           request.value(forHTTPHeaderField: "If-Modified-Since") == nil,
           let cachedResponse = CYLCurlGlobal.responseCache.cachedResponse(for: frozenRequest) {
            let isFresh = cachedResponse.cylIsResponseStillFresh(for: frozenRequest)
            let requiresRevalidation = cachedResponse.cylRequiresRevalidation()

            // 只有当响应不是新鲜的，或者它新鲜但服务器要求重新验证(no-cache)时，才添加条件头
            if !isFresh || requiresRevalidation {
                if let etag = cachedResponse.cylETag() {
                    appendRequestHeader("If-None-Match: \(etag)")
                    validatedResponse = cachedResponse
                }
                if let lastModified = cachedResponse.cylLastModified() {
                    appendRequestHeader("If-Modified-Since: \(lastModified)")
                    validatedResponse = cachedResponse
                }
            }
        }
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
            } else if method != kCYLHTTPMethodGet && method != kCYLHTTPMethodHead,
                      (request.value(forHTTPHeaderField: "Content-Length") ?? "")
                        .trimmingCharacters(in: .whitespaces) == "0" {
                // PATCH or another method with an explicit `Content-Length: 0`: sent as an empty upload, so the length goes out
                cylcurl_easy_setopt_long(easyHandle, CURLOPT_UPLOAD, 1)
                cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_INFILESIZE_LARGE, 0)
            }
            return
        }

        inputStream = bodyStream
        bodyPaused = false
        cylcurl_easy_setopt_prereq_callback(easyHandle, CURLOPT_PREREQFUNCTION, cylCurlPrereqCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_PREREQDATA, opaqueSelf)

        // 用read_cb回调函数来读取需要传输的数据
        cylcurl_easy_setopt_read_callback(easyHandle, CURLOPT_READFUNCTION, cylCurlReadCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_READDATA, opaqueSelf)
        cylcurl_easy_setopt_seek_callback(easyHandle, CURLOPT_SEEKFUNCTION, cylCurlSeekCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_SEEKDATA, opaqueSelf)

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

        // No `Expect: 100-continue` either with a length (libcurl adds it above 1 MiB): NSURLSession does not send it, and a
        // server that answers 417 would otherwise give the app two responses.
        appendRequestHeader("Expect:")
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
        if CYLCurlGlobal.builtInCookieStorageEnabled, resolvedConfiguration.useBuiltInCookieStorage,
           frozenRequest.httpShouldHandleCookies {  // false: the app sends and keeps its cookies itself
            let hasOwnCookieHeader = frozenRequest.value(forHTTPHeaderField: "Cookie") != nil
            if hasOwnCookieHeader {
                // The caller's Cookie header is the only one: the engine of libcurl stays off (it would add a second Cookie
                // header from the cookies a redirect response sets), and no stored cookie is added.
            } else if followsRedirectsItself {
                // libcurl follows redirects itself: CURLOPT_COOKIE would go to every host on the way, so use its cookie
                // engine, which sends a cookie only to the host, path and scheme it belongs to, and which also keeps
                // the cookies a redirect response sets for the next hop. It is seeded with every stored cookie (the
                // redirect target may be another host).
                cylcurl_easy_setopt_string(easyHandle, CURLOPT_COOKIEFILE, "")
                // libcurl leaves the rest out without a word (MAX_COOKIE_SEND_AMOUNT, MAX_COOKIE_HEADER_LEN).
                if let header = CYLCurlCookieStorage.shared.cookieString(for: cookieURL(frozenRequest.url)),
                   "Cookie: ".utf8.count + header.utf8.count >= 8190 || header.components(separatedBy: "; ").count > 150 {
                    cylLogError("EC-Cookie", "Some stored cookies are not sent: libcurl sends at most 150 and under 8190 bytes of them")
                }
                for line in CYLCurlCookieStorage.shared.netscapeLines() {
                    cylcurl_easy_setopt_string(easyHandle, CURLOPT_COOKIELIST, line)
                }
            } else if let cookieString = CYLCurlCookieStorage.shared.cookieString(for: cookieURL(frozenRequest.url)) {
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
        // libcurl checks the low speed only while it transfers, not while it resolves or connects. When the idle time was
        // handed to the protocol (the URL loading system does not time that task), it limits the connect too.
        var connectLimit = connectTimeout
        if let given = (URLProtocol.property(forKey: kCYLCurlIdleTimeoutKey, in: frozenRequest) as? NSNumber)?.doubleValue, given > 0 {
            connectLimit = connectTimeout > 0 ? min(connectTimeout, given) : given
        }
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_CONNECTTIMEOUT_MS, saturatingInt(connectLimit * 1000))

        // 设置请求超时时间（空闲超时模式）：使用 LOW_SPEED_LIMIT + LOW_SPEED_TIME 模拟空闲超时
        let idleTimeout = idleTimeoutSeconds(for: (URLProtocol.property(forKey: kCYLCurlIdleTimeoutKey, in: frozenRequest) as? NSNumber)?.doubleValue
                                             ?? frozenRequest.timeoutInterval)
        idleLimit = Int(idleTimeout)
        if idleTimeout > 0 {
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_LOW_SPEED_LIMIT, 1)
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_LOW_SPEED_TIME, idleTimeout)
        }

        // 开启重定向
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_FOLLOWLOCATION, followsRedirectsItself ? 1 : 0)

        // 为了线程安全，设置NOSIGNAL
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_NOSIGNAL, 1)
        // Only http and https, for the request and for every redirect: a server must not send the client to file:, gopher:,
        // dict: or another protocol the library was built with.
        cylcurl_easy_setopt_string(easyHandle, CURLOPT_PROTOCOLS_STR, "http,https")
        cylcurl_easy_setopt_string(easyHandle, CURLOPT_REDIR_PROTOCOLS_STR, "http,https")
        // The answer of a proxy to CONNECT (a 302 for example) is not a response of the server: it stays an error.
        cylcurl_easy_setopt_long(easyHandle, CURLOPT_SUPPRESS_CONNECT_HEADERS, 1)
        return nil
    }

    /// [EN] Whether libcurl itself follows redirects. Not when the configuration turns it off, nor when the method is a custom
    /// one (libcurl keeps DELETE or PATCH after a 303 instead of switching to GET), nor when a resolver maps hosts (libcurl
    /// would resolve the next hop by the system DNS). Then, with built-in redirection on, this protocol follows every hop
    /// itself (`followRedirect`, asking the resolver each time); with it off the redirect is handed to the URL loading
    /// system (`handOverRedirect`). The method, body and credentials are corrected by `redirectRequest` either way.
    /// [CN] 是否由 libcurl 自己跟随重定向。配置关闭、自定义方法（303 后 libcurl 仍保留 DELETE/PATCH）、或设置了域名映射
    /// （libcurl 会用系统 DNS 解析下一跳）时都不是：内置重定向开启时由本协议逐跳自己跟随（`followRedirect`，每次询问解析器）；
    /// 关闭时把重定向交给 URL 加载系统（`handOverRedirect`）。方法、请求体与凭据两种情况下都由 `redirectRequest` 修正。
    private var followsRedirectsItself: Bool { followsRedirects }

    private func decideWhoFollowsRedirects() -> Bool {
        let configuration: CYLCurlConfiguration = resolvedConfiguration
        guard configuration.enableBuiltInRedirection else { return false }
        if configuration.dnsResolver != nil || configuration.dnsResolveHandler != nil { return false }
        // The system proxy is chosen per URL, and libcurl would keep the choice of the first one.
        if (configuration.proxyServer ?? "").isEmpty && CYLCurlProxySetting.hasSystemProxy { return false }
        switch (frozenRequest.httpMethod ?? kCYLHTTPMethodGet).uppercased() {
        case kCYLHTTPMethodGet, kCYLHTTPMethodHead, kCYLHTTPMethodPost, kCYLHTTPMethodPut: return true
        default: return false
        }
    }

    /// [EN] The request that follows a redirect, by the same rules as the Cronet side (`CYLHop`): the credentials stay behind
    /// when the host changes or https becomes http; a 303 (and a POST after 301 or 302) becomes a GET without a body.
    /// From http to https on the same host they go on here; a redirect that libcurl follows itself compares scheme and port
    /// and drops them there.
    /// [CN] 重定向后的请求，规则与 Cronet 一侧（`CYLHop`）一致：主机变化或 https 降为 http 时丢弃凭据；303（以及 301/302 后的
    /// POST）改为不带 body 的 GET。同一主机 http 到 https 时这里保留凭据；libcurl 自己跟随时按协议与端口比较，会丢弃。
    private func keepsCredentials(from source: URL?, to target: URL) -> Bool {
        guard let source, let sourceHost = source.host?.lowercased(), let targetHost = target.host?.lowercased(),
              sourceHost == targetHost else { return false }
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        let from = source.scheme?.lowercased()
        let to = target.scheme?.lowercased()
        if from == to { return port(source) == port(target) }
        return from == "http" && to == "https" && port(source) == 80 && port(target) == 443
    }

    private func hasUserInfo(_ url: URL?) -> Bool {
        url?.user != nil || url?.password != nil
    }

    /// The percent-decoded user and password of a URL, or nil when it has neither or one that cannot be passed on.
    private func urlLogin(_ url: URL?) -> (user: String, password: String)? {
        guard hasUserInfo(url), let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        func decoded(_ part: String?) -> String? {
            guard let text = (part ?? "").removingPercentEncoding, !text.contains("\0") else { return nil }
            return text
        }
        guard let user = decoded(parts.percentEncodedUser), let password = decoded(parts.percentEncodedPassword) else { return nil }
        return (user, password)
    }

    /// `target` with the login of `source`, when both have the same origin and `target` names none itself.
    private func keepingLogin(of source: URL?, in target: URL) -> URL {
        guard isSameOrigin(source, target), !hasUserInfo(target), hasUserInfo(source), let source,
              let from = URLComponents(url: source, resolvingAgainstBaseURL: true),
              var parts = URLComponents(url: target, resolvingAgainstBaseURL: true) else { return target }
        parts.percentEncodedUser = from.percentEncodedUser
        parts.percentEncodedPassword = from.percentEncodedPassword
        return parts.url ?? target
    }

    /// Scheme, host (as written, case aside) and effective port (80 or 443 when the URL names none). libcurl compares the
    /// same three, after it has shortened an IPv6 literal.
    private func isSameOrigin(_ first: URL?, _ second: URL?) -> Bool {
        guard let first, let second else { return false }
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        return first.scheme?.lowercased() == second.scheme?.lowercased() && first.host?.lowercased() == second.host?.lowercased()
            && port(first) == port(second)
    }

    private func redirectRequest(to target: URL, status: Int, from source: URL?) -> URLRequest? {
        let redirected = (frozenRequest! as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.removeProperty(forKey: kCYLCurlHandledKey, in: redirected)
        redirected.url = keepingLogin(of: source, in: target)
        let method = (frozenRequest.httpMethod ?? kCYLHTTPMethodGet).uppercased()
        if status == 303 && method != kCYLHTTPMethodHead || (status == 301 || status == 302) && method == kCYLHTTPMethodPost {
            redirected.httpMethod = kCYLHTTPMethodGet
            redirected.httpBody = nil
            redirected.httpBodyStream = nil
            redirected.setValue(nil, forHTTPHeaderField: "Content-Type")
            redirected.setValue(nil, forHTTPHeaderField: "Content-Length")
        }
        // Credentials stay behind unless host, port and scheme are kept (http to https on the default ports is allowed, as in
        // `CYLHop`; a redirect that libcurl follows itself drops them from http to https). A Host header of the caller belongs to the first
        // origin (scheme, host, port): it stays behind when any of the three changes. libcurl 8.24.0 differs on a chain
        // A, B, A that it follows itself: it compares with the first origin, so it sends the header again on the third hop.
        if !keepsCredentials(from: source, to: target) {
            redirected.setValue(nil, forHTTPHeaderField: "Authorization")
            redirected.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        if !isSameOrigin(source, target) {
            redirected.setValue(nil, forHTTPHeaderField: "Host")
        }
        // A request that keeps its body, given as a stream that was read (the copy shares it; a body given as `Data` gets a new
        // stream): it gets the body again from what was read, or the request fails. A read stream is never passed on; a
        // stream that was never opened (GET, HEAD, Content-Length 0) was not read, so it goes on as it is.
        if let stream = redirected.httpBodyStream, stream === frozenRequest.httpBodyStream, stream.streamStatus != .notOpen {
            guard bodyReplayable, bodyReached else {
                endRedirect(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorRequestBodyStreamExhausted))
                return nil
            }
            redirected.httpBodyStream = InputStream(data: bodyReplay)
            // The new stream holds the body: this hop's copy is not needed any more.
            bodyReplayable = false
            bodyReplay = Data()
            bodyPosition = 0
        }
        return redirected as URLRequest
    }

    /// [EN] The URL a `Location` value points to, or nil when it is not a usable http or https URL with a host, whatever
    /// else it names (file:, ftp:, gopher:; the 3xx is then the response itself).
    /// A value with characters the URL parser refuses (a space, raw non-ASCII) is percent-encoded first, as libcurl does.
    /// [CN] `Location` 指向的 URL；不是可用 URL 时为 nil（此时 3xx 本身就是响应）。含解析器拒绝的字符（空格、原始非 ASCII）时先做百分号编码，与 libcurl 一致。
    private func redirectTarget(_ location: String, relativeTo base: URL?) -> URL? {
        let encoded = location.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "%#"))
            .union(.urlPathAllowed).union(.urlHostAllowed))
        guard let url = URL(string: location, relativeTo: base)?.absoluteURL ?? encoded.flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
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
        resolveDomainTimeInterval = resolutionTime / 1000  // seconds, like the other times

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
            // entry keeps the resolver's order. No leading "+": that would make the entry expire (60 s), and a late retry on a
            // new connection would then look the generated name up in the system DNS (lib/vdns/dnscache.c, Curl_loadhostpairs).
            target = "cylmap-\(cylStableHash("\(host):\(resolvedPort):\(addresses.sorted().joined(separator: ","))")).invalid"
            mappedResolveList = curl_slist_append(mappedResolveList, "\(target):\(resolvedPort):\(addresses.joined(separator: ","))")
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
        heard()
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
                    && resolvedConfiguration.useBuiltInCookieStorage && frozenRequest.httpShouldHandleCookies {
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
            if currentResponse.statusCode >= 200 { hopAnswered = true }
            didReceiveEndOfHeaders()
        }
    }

    /// [EN] The URL whose response is being read: the redirect target once libcurl has followed one.
    /// [CN] 当前响应所属的 URL：libcurl 跟随重定向后是目标地址。
    private func currentHopURL() -> URL? {
        return cookieURL(effectiveHopURL())
    }

    /// [EN] The URL cookies are kept under: with a Host header of the caller (an IP address in the URL, the name in the header,
    /// the HTTPDNS form) the host of the header, as libcurl's cookie engine matches by it. After a redirect to another origin
    /// (scheme, host or port) the header is gone and the URL itself counts.
    /// [CN] Cookie 的归属 URL：调用方带 Host 头（URL 是 IP、头里是域名，即 HTTPDNS 的用法）时用头里的主机，libcurl 的
    /// Cookie 引擎也按它匹配；重定向到其他源（协议、主机或端口不同）后该头已去掉，直接用 URL。
    private func cookieURL(_ url: URL?) -> URL? {
        guard let url, let header = frozenRequest.value(forHTTPHeaderField: "Host"), !header.isEmpty,
              isSameOrigin(url, frozenRequest.url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let parts = header.split(separator: ":", maxSplits: 1).map(String.init)
        guard let name = parts.first, !name.isEmpty, !name.contains("[") else { return url }
        components.host = name
        return components.url ?? url
    }

    /// [EN] The parser of the URL libcurl followed to; tests put the strict one of iOS 15 and 16 here.
    /// [CN] 解析 libcurl 跟随到的 URL；测试在此换成 iOS 15、16 的严格解析。
    nonisolated(unsafe) static var parseURL: (String) -> URL? = { URL(string: $0) }

    /// [EN] A URL text of libcurl, percent-encoded when the parser refuses it as it is (`|`, `{`).
    private static func hopURL(_ text: String) -> URL? {
        let allowed = CharacterSet.urlQueryAllowed.union(.urlPathAllowed).union(.urlHostAllowed).union(CharacterSet(charactersIn: "%#:[]@"))
        if let url = parseURL(text) { return url }
        // "%" is allowed above as the start of an escape, "#" as the start of the fragment: any other one is encoded here.
        var repaired = text.replacingOccurrences(of: "%(?![0-9A-Fa-f]{2})", with: "%25", options: .regularExpression)
        if let hash = repaired.firstIndex(of: "#") {
            let fragment = repaired[repaired.index(after: hash)...].replacingOccurrences(of: "#", with: "%23")
            repaired = String(repaired[...hash]) + fragment
        }
        return repaired.addingPercentEncoding(withAllowedCharacters: allowed).flatMap(parseURL)
    }

    /// `nil` when the URL libcurl is at cannot be read: nothing may then be kept under the first URL instead.
    private func effectiveHopURL() -> URL? {
        var effective: UnsafeMutablePointer<CChar>?
        if let easyHandle, cylcurl_easy_getinfo_string(easyHandle, CURLINFO_EFFECTIVE_URL, &effective) == CURLE_OK,
           let effective {
            return Self.hopURL(String(cString: effective))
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

        // The URL of the response is the one that answered: after a redirect libcurl followed, not the first request's.
        guard let url = frozenRequest.url,
              let httpResponse = HTTPURLResponse(url: followsRedirectsItself ? (effectiveHopURL() ?? url) : url,
                                                 statusCode: statusCode,
                                                 httpVersion: currentResponse.httpVersion,
                                                 headerFields: currentResponse.headers) else {
            return
        }

        transactionMetricsResponse = httpResponse

        // 处理304 Not Modified响应
        // 更新缓存并获取更新后的响应
        // After a redirect that libcurl followed, the validators of the first URL's entry went to another resource: its 304
        // says nothing about that entry. The target is asked again, with its own.
        var redirects = 0
        if let easyHandle { cylcurl_easy_getinfo_long(easyHandle, CURLINFO_REDIRECT_COUNT, &redirects) }
        // Without a target that can be asked again the request fails: the app sent no validators, so a 304 means nothing to it.
        if statusCode == 304 && validatedResponse != nil && redirects > 0 {
            if let target = effectiveHopURL() {
                if let again = redirectRequest(to: target, status: 302, from: frozenRequest.url) { followRedirect(again) }
            } else {
                endRedirect(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse))
            }
            currentResponse.reset()
            return
        }
        // Into the answer whose validators were sent: the cache may hold another one by now, or none.
        if statusCode == 304, let sent = validatedResponse {
            let updated = CYLCurlGlobal.responseCache.revalidatedResponse(sent, headers: currentResponse.headers, for: frozenRequest)
            invokeOnClientThread {
                if !self.clientNotified.value {
                    self.client?.urlProtocol(self, didReceive: updated.response, cacheStoragePolicy: .notAllowed)
                    self.client?.urlProtocol(self, didLoad: updated.data)
                }
            }
            return
        }

        let location = currentResponse.headers.first {
            $0.key.caseInsensitiveCompare("Location") == .orderedSame
        }?.value.trimmingCharacters(in: .whitespaces)
        // libcurl follows any 3xx that has a Location with a value; an empty one is no Location, and the 3xx is the response.
        if let location, !location.isEmpty, followsRedirectsItself, (300..<400).contains(statusCode) {
            // Only a login that the Location names itself: a relative one inherits the URL's, which libcurl keeps anyway.
            var base = URLComponents(url: url, resolvingAgainstBaseURL: true)
            base?.user = nil
            base?.password = nil
            if hasUserInfo(redirectTarget(location, relativeTo: base?.url)) {
                redirectCarriedCredentials = true
                // The options would win over the login of this Location; without them libcurl reads it from the URL.
                if let easyHandle {
                    cylcurl_easy_setopt_string(easyHandle, CURLOPT_USERNAME, nil)
                    cylcurl_easy_setopt_string(easyHandle, CURLOPT_PASSWORD, nil)
                }
            }
            currentResponse.reset()
            return
        }
        if isRedirectionStatusCode(statusCode), let location, !location.isEmpty,
           let target = redirectTarget(location, relativeTo: url) {
            cylLogDebug("EC-Response", "Handling redirect to: \(location)")
            if let redirectedRequest = redirectRequest(to: target, status: statusCode, from: url) {
                if resolvedConfiguration.enableBuiltInRedirection {
                    followRedirect(redirectedRequest)
                } else {
                    handOverRedirect(redirectedRequest, response: httpResponse)
                }
            }
            currentResponse.reset()
            return
        }

        invokeOnClientThread {
            if !self.clientNotified.value {
                self.client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
            }
        }
        currentResponse.isFinalResponse = true
        // The final response started: no redirect can send the body again. The copy may still be on its way out (libcurl
        // rewound and sends it while the target already answers): it is freed now only if nothing is left to send from it,
        // otherwise `readBody` frees it when it has been sent.
        bodyReplayable = false
        if bodyPosition >= bodyReplay.count {
            bodyReplay = Data()
            bodyPosition = 0
        }

        // 仅在最终响应首包前决定是否在内存中缓冲以用于缓存。
        // 若无上限，巨大GET响应会导致缓冲区反复扩容。
        if cacheUsable && isPotentiallyCacheableStatusCode(statusCode) {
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
        heard()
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

        // The body of a redirect response that went to the URL loading system: it is the app's if the app refuses the redirect.
        if awaitingApp.value && !currentResponse.isFinalResponse {
            invokeOnClientThread {
                guard !self.clientNotified.value, !self.redirectBodyTooLarge else { return }
                self.heldRedirectBody.append(data)
                if self.heldRedirectBody.count > kCYLCurlMaxHeldRedirectBodyBytes {
                    // A body that large is not held: the transfer stops, and the request ends with the response and an error.
                    self.redirectBodyTooLarge = true
                    self.heldRedirectBody = Data()
                    self.shouldCancel.value = true
                    CYLCurlManager.shared?.wakeup()
                }
            }
            return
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

    /// libcurl is about to send a request: the first one, a redirect target or a retry. A pause of the body it sent
    /// before is over, as after a 303 the body is never asked for again.
    fileprivate func willSendRequest() {
        bodyPaused = false
        hopAnswered = false
    }

    fileprivate func readBody(into buffer: UnsafeMutableRawPointer, maxLength: Int) -> Int {
        bodyPaused = false
        guard let inputStream, !shouldCancel.value else {
            return Int(CURL_READFUNC_ABORT)
        }

        // After a rewind (`seekBody`) the bytes that were read already come from the copy.
        if bodyPosition < bodyReplay.count {
            let count = min(maxLength, bodyReplay.count - bodyPosition)
            bodyReplay.copyBytes(to: buffer.assumingMemoryBound(to: UInt8.self), from: bodyPosition..<(bodyPosition + count))
            bodyPosition += count
            if !bodyReplayable, bodyPosition >= bodyReplay.count {  // sent: the copy is not needed any more
                bodyReplay = Data()
                bodyPosition = 0
            }
            totalBytesSent += Int64(count)
            uploadProgressUpdateBlock?(observedRequest, Int64(count), totalBytesSent, totalBytesExpected)
            return count
        }

        if inputStream.streamStatus == .notOpen {
            inputStream.open()
        }

        // `read` would block the network thread, and with it every transfer, until the stream has something.
        if !Self.canRead(inputStream) {
            bodyPaused = true
            lastMoved = .now()
            return Int(CURL_READFUNC_PAUSE)
        }

        let bytesRead = inputStream.read(buffer.assumingMemoryBound(to: UInt8.self), maxLength: maxLength)
        if bytesRead < 0 {
            // The request ends with the error of the stream, not with the abort (-999) that stopping the transfer causes.
            redirectFailure = inputStream.streamError as NSError?
                ?? NSError(domain: NSURLErrorDomain, code: NSURLErrorRequestBodyStreamExhausted)
            return Int(CURL_READFUNC_ABORT)
        }
        if bytesRead == 0 {
            bodyReached = true
        } else if bodyReplayable {
            if bodyReplay.count + bytesRead <= kCYLCurlMaxReplayBodyBytes {
                bodyReplay.append(buffer.assumingMemoryBound(to: UInt8.self), count: bytesRead)
                bodyPosition = bodyReplay.count
                // With a declared length libcurl never asks for the end of data: the last byte is the end.
                if totalBytesExpected >= 0, bodyReplay.count >= totalBytesExpected { bodyReached = true }
            } else {
                bodyReplayable = false
                bodyReplay = Data()
                bodyPosition = 0
            }
        }

        totalBytesSent += Int64(bytesRead)

        uploadProgressUpdateBlock?(observedRequest, Int64(bytesRead), totalBytesSent, totalBytesExpected)

        return bytesRead
    }

    private static func hasControlCharacter(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value < 32 && $0 != "\t" || $0.value == 127 }
    }

    // At its end or after a failure a stream has no bytes, and `read` returns at once with that answer.
    private static func canRead(_ stream: InputStream) -> Bool {
        stream.hasBytesAvailable || [.atEnd, .closed, .error].contains(stream.streamStatus)
    }

    /// For the network thread.
    private var bodyState: CYLCurlBodyState {
        guard bodyPaused, let inputStream else { return .flowing }
        // After a rewind the bytes of the copy can be sent whatever the stream has.
        if bodyPosition < bodyReplay.count || Self.canRead(inputStream) { return .ready }
        let silent = Double(DispatchTime.now().uptimeNanoseconds - lastMoved.uptimeNanoseconds) / 1e9
        return idleLimit > 0 && silent >= Double(idleLimit) ? .expired : .waiting
    }

    /// [EN] libcurl rewinds the body (307/308 redirect, retry on a new connection): possible as far as it was kept.
    /// [CN] libcurl 需要回退请求体（307/308 重定向、在新连接上重试）：只要请求体仍保留着就可以。
    fileprivate func seekBody(offset: Int64, origin: Int32) -> Int32 {
        guard origin == SEEK_SET, bodyReplayable, offset >= 0, offset <= Int64(bodyReplay.count) else {
            return Int32(CURL_SEEKFUNC_CANTSEEK)
        }
        bodyPosition = Int(offset)
        totalBytesSent = offset
        return Int32(CURL_SEEKFUNC_OK)
    }

    fileprivate var isCancelRequested: Bool {
        return shouldCancel.value
    }

    // MARK: - 调度线程封装与清理

    @objc(_invokeBlockOnClientThread:)
    fileprivate func invokeBlockOnClientThread(_ box: Any) {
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

    /// [EN] The default configuration in force now. The library never changes a published configuration in place: the setters
    /// and `setDefaultConfiguration(_:)` replace it with a changed copy. Changing the returned object yourself is not
    /// supported (sessions already made from it do not notice); use the setters or `setDefaultConfiguration(_:)`.
    /// [CN] 当前生效的默认配置。库不会就地修改已发布的配置：setter 与 `setDefaultConfiguration(_:)` 都是换成修改后的副本。
    /// 自行修改返回的对象不受支持（已由它创建的 session 不会察觉）；请使用 setter 或 `setDefaultConfiguration(_:)`。
    @objc(defaultConfiguration)
    open class func defaultConfiguration() -> CYLCurlConfiguration {
        return CYLCurlConfigurationManager.shared.defaultConfiguration
    }

    /// How many installed configurations are kept (tests).
    @_spi(CYLCURLNetworking)
    public class var keptConfigurationCount: Int { CYLCurlConfigurationManager.shared.allConfigurationIDs().count }

    /// Removes the configuration that `install(into:with:)` stored under this ID.
    @_spi(CYLCURLNetworking)
    public class func removeConfiguration(forID configID: String) {
        CYLCurlConfigurationManager.shared.removeConfiguration(forID: configID)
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

private func cylCurlPrereqCallback(userp: UnsafeMutableRawPointer?, remoteIP _: UnsafeMutablePointer<CChar>?, localIP _: UnsafeMutablePointer<CChar>?,
                                   remotePort _: Int32, localPort _: Int32) -> Int32 {
    if let userp { cylCurlProtocol(userp).willSendRequest() }
    return CURL_PREREQFUNC_OK
}

// read回调函数，用于post等需要设置body数据的方法
private func cylCurlReadCallback(_ buffer: UnsafeMutablePointer<CChar>?, _ size: Int, _ nitems: Int,
                                 _ userp: UnsafeMutableRawPointer?) -> Int {
    guard let buffer, let userp else { return Int(CURL_READFUNC_ABORT) }
    return autoreleasepool {
        cylCurlProtocol(userp).readBody(into: UnsafeMutableRawPointer(buffer), maxLength: size * nitems)
    }
}

// seek回调：libcurl 重发请求体前回退
private func cylCurlSeekCallback(_ userp: UnsafeMutableRawPointer?, _ offset: curl_off_t, _ origin: Int32) -> Int32 {
    guard let userp else { return Int32(CURL_SEEKFUNC_FAIL) }
    return cylCurlProtocol(userp).seekBody(offset: Int64(offset), origin: origin)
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


/// [EN] The client of a hop that a `CYLCurlProtocol` follows inside itself: everything the hop reports goes to the client of the
/// request that started it, under the identity of that request.
/// [CN] 由 `CYLCurlProtocol` 在内部跟随的那一跳的 client：这一跳的所有回调都以发起请求的身份转给原来的 client。
private final class CYLCurlHopClient: NSObject, URLProtocolClient, @unchecked Sendable {
    private weak var owner: CYLCurlProtocol?
    init(owner: CYLCurlProtocol) { self.owner = owner }
    private var target: (CYLCurlProtocol, URLProtocolClient)? { owner.flatMap { owner in owner.client.map { (owner, $0) } } }

    func urlProtocol(_: URLProtocol, wasRedirectedTo request: URLRequest, redirectResponse: URLResponse) {
        target.map { $1.urlProtocol($0, wasRedirectedTo: request, redirectResponse: redirectResponse) }
    }
    func urlProtocol(_: URLProtocol, cachedResponseIsValid cachedResponse: CachedURLResponse) {
        target.map { $1.urlProtocol($0, cachedResponseIsValid: cachedResponse) }
    }
    func urlProtocol(_: URLProtocol, didReceive response: URLResponse, cacheStoragePolicy policy: URLCache.StoragePolicy) {
        target.map { $1.urlProtocol($0, didReceive: response, cacheStoragePolicy: policy) }
    }
    func urlProtocol(_: URLProtocol, didLoad data: Data) {
        target.map { $1.urlProtocol($0, didLoad: data) }
    }
    func urlProtocolDidFinishLoading(_: URLProtocol) {
        target.map { $1.urlProtocolDidFinishLoading($0) }
    }
    func urlProtocol(_: URLProtocol, didFailWithError error: Error) {
        target.map { $1.urlProtocol($0, didFailWithError: error) }
    }
    func urlProtocol(_: URLProtocol, didReceive challenge: URLAuthenticationChallenge) {
        target.map { $1.urlProtocol($0, didReceive: challenge) }
    }
    func urlProtocol(_: URLProtocol, didCancel challenge: URLAuthenticationChallenge) {
        target.map { $1.urlProtocol($0, didCancel: challenge) }
    }
}
