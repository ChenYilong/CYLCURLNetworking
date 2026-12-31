// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocolSupport.swift
//  CYLCurl
//
//  File-level constants, helpers and shared state of CYLCurlProtocol.
//

import Foundation
import CYLCurlShim

let kCYLHTTPMethodGet = "GET"
let kCYLHTTPMethodPut = "PUT"
let kCYLHTTPMethodPost = "POST"
let kCYLHTTPMethodHead = "HEAD"
private let kCYLHTTPMethodDelete = "DELETE"
private let kCYLHTTPMethodPatch = "PATCH"

let kCYLCurlUploadProgressUpdateBlockKey = "kCYLCurlUploadProgressUpdateBlockKey"
let kCYLCurlMetricsObserverBlockKey = "kCYLCurlMetricsObserverBlockKey"
let kCYLCurlTimeoutMarkKey = "kCYLCurlTimeoutMarkKey"
let kCYLCurlActivityBlockKey = "kCYLCurlActivityBlockKey"

let kCYLCurlConnectTimeoutIntervalKey = "kCYLCurlConnectTimeoutIntervalKey"
// 内部 APM 监控去重依赖该标记，谨慎修改！
let kCYLCurlHandledKey = "kCYLCurlHandledKey"
let kCYLCurlRequestInterceptEnabledKey = "kCYLCurlRequestInterceptEnabledKey"

// Multi-instance configuration support
let kCYLCurlConfigurationIDKey = "kCYLCurlConfigurationIDKey"
let kCYLCurlConfigurationHeaderKey = "X-CYLCurl-Config-ID"
let kCYLCurlIdleTimeoutKey = "kCYLCurlIdleTimeoutKey"

let kCYLCurlMaxConnectionIdleAgeSeconds = 30

// 下发给 libcurl 的空闲超时上限。libcurl 8.24.0 用 16 位保存 CURLOPT_LOW_SPEED_TIME，更大的值会被它截到 65535。
let kCYLCurlMaxIdleTimeoutSeconds = 65535

// RFC 7234 可能可缓存的状态码（实际可缓存性由 cylCachedResponse 决定）
func isPotentiallyCacheableStatusCode(_ statusCode: Int) -> Bool {
    switch statusCode {
    case 200, 203, 204, 300, 301, 404, 405, 410, 414, 501:  // not 206: a part of a representation is never stored
        return true
    default:
        return false
    }
}

// How many redirects one request follows inside the protocol (built-in redirection with a host mapping or a custom method).
let kCYLCurlMaxFollowedRedirects = 20

// With built-in redirection off the redirect is handed to the URL loading system, which gives no signal when the app
// refuses it. If no `stopLoading` (the app follows) arrives within this time after the hand-over, the app refused: the
// redirect response, its body and its ending are then delivered in one go, as the response of the request (until then they
// are held). A timer that runs late, because the loader thread was busy, waits one more period.
let kCYLCurlRedirectDecisionGrace: TimeInterval = 0.5

// The body of a redirect response that waits for that decision: more than this ends the request with
// NSURLErrorDataLengthExceedsMaximum (the response arrives with it).
let kCYLCurlMaxHeldRedirectBodyBytes = 8 * 1024 * 1024

// A request property that numbers the hops a request was handed on, so `task.currentRequest` shows whether the app followed.
let kCYLCurlHopMarkKey = "kCYLCurlHopMarkKey"

// Request bodies are kept while they are read, up to this size, so libcurl can send them again after a 307/308 redirect or a
// retry on a new connection. A body that is larger cannot be sent again (the request then fails with
// NSURLErrorRequestBodyStreamExhausted).
let kCYLCurlMaxReplayBodyBytes = 8 * 1024 * 1024

func isRedirectionStatusCode(_ statusCode: Int) -> Bool {
    switch statusCode {
    case 300, 301, 302, 303, 307, 308:
        return true
    default:
        return false
    }
}

func isInformationalStatusCode(_ statusCode: Int) -> Bool {
    return statusCode >= 100 && statusCode < 200
}

func isConnectEstablishedStatusCode(_ statusCode: Int, _ reasonPhrase: String?) -> Bool {
    guard statusCode == 200 else { return false }
    return (reasonPhrase ?? "").caseInsensitiveCompare("connection established") == .orderedSame
}

/// [EN] `domain` matches the host itself and its subdomains; a leading dot matches subdomains only.
/// [CN] `domain` 匹配该主机及其子域名；以点开头时只匹配子域名。
func cylHostMatches(_ host: String, _ domain: String) -> Bool {
    let host = host.lowercased()
    let domain = domain.lowercased()
    if domain.hasPrefix(".") { return host.hasSuffix(domain) }
    return host == domain || host.hasSuffix("." + domain)
}

/// 检查请求路径是否匹配黑名单模式
func cylPathMatchesPattern(_ requestPath: String, _ pattern: String) -> Bool {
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
func saturatingInt(_ value: Double) -> Int {
    if value.isNaN { return 0 }
    if value >= Double(Int.max) { return Int.max }
    if value <= Double(Int.min) { return Int.min }
    return Int(value)
}

/// 线程安全的布尔标记
final class CYLCurlAtomicFlag: @unchecked Sendable {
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
final class CYLCurlBox<Value>: NSObject {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}

final class CurlHTTPResponse {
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
enum CYLCurlGlobal {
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

var defaultConfig: CYLCurlConfiguration {
    return CYLCurlConfigurationManager.shared.defaultConfiguration
}
