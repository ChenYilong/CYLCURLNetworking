// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlConfiguration.swift
//  CYLCurl
//
//  Created by CYLCurl on 2025/01/02.
//

import Foundation

/// 提供一个便捷易用的DNS Hook机制，类似OKHTTP中的DNS配置
@objc(CYLCurlProtocolDNSResolver)
public protocol CYLCurlProtocolDNSResolver: NSObjectProtocol {
    /// 实现这个方法时，解析域名得到的多个IP通过','拼接，如 10.10.10.10,11.11.11.11,12.12.12.12。
    /// 如果涉及IPv4和IPv6协议，无需特别区分，直接将IPv6的IP和IPv4的IP拼接到一起返回，CYLCurl会自行决策如何请求
    ///
    /// - Returns: 解析后的IP地址；返回nil时，CYLCurl会使用默认的DNS解析
    @objc(resolveDomain:)
    static func resolveDomain(_ domain: String) -> String?
}

/// 由于`NSURLProtocol`并未提供合适的机制来提供上传进度的跟踪，我们提供一个额外的上传进度处理方式
/// (request, bytesSent, totalBytesSent, totalBytesExpectedToSend)
public typealias CYLCurlUploadProgressUpdateBlock = (URLRequest, Int64, Int64, Int64) -> Void

/// 网络请求性能指标回调，时间单位均为毫秒
/// (request, success, error, nameLookUp, connect, appConnect, preTransfer, startTransfer, total)
public typealias CYLCurlMetricsObserverBlock = (URLRequest, Bool, Error?, Double, Double, Double, Double, Double, Double) -> Void

/// 综合性能指标数据结构（类似于URLSessionTaskTransactionMetrics）
@objc(CYLCurlTransactionMetrics)
open class CYLCurlTransactionMetrics: NSObject {
    // 请求与响应信息
    @objc open var request: URLRequest?
    @NSCopying @objc open var response: URLResponse?

    // 时间戳信息
    @objc open var fetchStartDate: Date?
    @objc open var domainLookupStartDate: Date?
    @objc open var domainLookupEndDate: Date?
    @objc open var connectStartDate: Date?
    @objc open var secureConnectionStartDate: Date?
    @objc open var secureConnectionEndDate: Date?
    @objc open var connectEndDate: Date?
    @objc open var requestStartDate: Date?
    @objc open var requestEndDate: Date?
    @objc open var responseStartDate: Date?
    @objc open var responseEndDate: Date?

    // 网络信息
    @objc open var networkProtocolName: String?
    @objc open var proxyConnection: Bool = false
    @objc open var reusedConnection: Bool = false
    @objc open var requestHeaderBytesSent: Int = 0
    @objc open var requestBodyBytesSent: Int = 0
    @objc open var responseHeaderBytesReceived: Int = 0
    @objc open var responseBodyBytesReceived: Int = 0
    @objc open var localAddress: String?
    @objc open var localPort: Int = 0
    @objc open var remoteAddress: String?
    @objc open var remotePort: Int = 0

    // SSL/TLS信息 (暂不支持，留空)
    @objc open var tlsProtocolVersion: String?
    @objc open var tlsCipherSuite: String?

    // 自定义DNS信息
    @objc open var usedCustomDNSResolverResult: Bool = false
}

/// 综合性能指标回调（等价于URLSessionTaskTransactionMetrics）
public typealias CYLCurlTransactionMetricsObserverBlock = (URLRequest, Bool, Error?, CYLCurlTransactionMetrics) -> Void

// HTTP版本，高版本一定包含支持低版本
@objc(HTTPVersion)
public enum HTTPVersion: Int {
    @objc(HTTP1) case HTTP1 = 0
    @objc(HTTP2) case HTTP2 = 1
    @objc(HTTP3) case HTTP3 = 2
}

/// CYLCurl配置对象，封装所有网络设置
/// 每个NSURLSession可以拥有自己的配置实例
@objc(CYLCurlConfiguration)
open class CYLCurlConfiguration: NSObject, NSCopying {

    // MARK: - 核心网络设置

    /// 请求使用的HTTP版本，默认值: HTTP2
    @objc open var httpVersion: HTTPVersion = .HTTP2
    /// 连接超时时间（秒），默认值: 2.5秒
    @objc open var connectTimeoutInterval: TimeInterval = 2.5 {
        didSet { connectTimeoutIsExplicit = true }
    }
    /// [EN] True once `connectTimeoutInterval` has been assigned, even to the default value. / [CN] 一旦给 `connectTimeoutInterval` 赋过值（哪怕等于默认值）即为 true。
    @objc open private(set) var connectTimeoutIsExplicit = false
    /// 是否启用内置gzip压缩，默认值: YES
    @objc open var enableBuiltInGzip: Bool = true
    /// 是否启用内置重定向处理，默认值: YES
    @objc open var enableBuiltInRedirection: Bool = true
    /// [EN] Read cookies from and write them to the built-in storage (`HTTPCookieStorage.shared`). Needs the global switch too. [CN] 是否使用内置 Cookie 存储（还需全局开关开启）。
    @objc open var useBuiltInCookieStorage: Bool = true

    // MARK: - DNS和代理配置

    /// 自定义DNS解析器类，默认值: nil (使用系统DNS)
    /// [EN] Called on the loading thread that all requests share: answer from a cache at once, or every request waits.
    /// [CN] 在所有请求共用的加载线程上调用：必须立即从缓存返回，否则所有请求都要等待。
    @objc open var dnsResolver: CYLCurlProtocolDNSResolver.Type?
    /// [EN] A resolver as a closure, for callers that hold an instance (the `CYLNetworkEngine` wrapper). Used when `dnsResolver` is nil.
    /// Same result format as `resolveDomain(_:)`: IPs joined by ','; nil uses the system DNS. Default: nil.
    /// Like `dnsResolver`, it must answer from a cache at once.
    /// [CN] 闭包形式的解析器，供持有实例的调用方（`CYLNetworkEngine` 封装层）使用；`dnsResolver` 为 nil 时生效。返回格式同 `resolveDomain(_:)`。
    @objc open var dnsResolveHandler: ((String) -> String?)?
    /// 代理服务器URL，格式: [protocol://]user:password@host[:port]，默认值: nil
    @objc open var proxyServer: String?
    /// 检测到系统代理时禁用CYLCurl，仅对系统代理生效，手动配置proxyServer时忽略此配置，默认值: NO
    @objc open var disabledWhenUsingSystemProxy: Bool = false

    // MARK: - 安全设置

    /// 自定义CA证书文件路径，用于自签名证书，默认值: nil
    @objc open var caFilePath: String?
    /// 用于公钥固定的公钥文件路径，默认值: nil
    @objc open var publicKeyPinningKeyPath: String?
    /// 启用证书验证，默认值: YES
    @objc open var certificateValidationEnabled: Bool = true
    /// 启用域名验证，默认值: YES
    @objc open var domainNameVerificationEnabled: Bool = true

    // MARK: - 域名过滤

    /// 域名白名单 - 仅拦截对这些域名的请求（匹配该域名及其子域名 / the domain and its subdomains），默认值: nil (拦截所有)
    @objc open var domainWhiteList: [String]?
    /// 域名黑名单 - 不拦截对这些域名的请求（匹配该域名及其子域名 / the domain and its subdomains），默认值: nil
    @objc open var domainBlackList: [String]?

    // MARK: - URL路径过滤

    /// URL路径黑名单 - 不拦截匹配这些路径的请求
    /// 支持完全匹配 "/a/b"、单级通配符 "/a/*"、多级通配符 "/a/**"，默认值: nil
    @objc open var urlPathBlackList: [String]?

    // MARK: - 缓存设置

    /// 启用HTTP响应缓存，默认值: YES
    @objc open var cacheEnabled: Bool = true
    /// 可缓存响应体的最大内存大小（字节）。超过该阈值时放弃在内存中累积响应体。默认值：5 MiB。
    @objc open var maximumCacheableBodyBytes: UInt = 5 * 1024 * 1024

    // MARK: - 性能监控

    /// 全局事务指标观察器，对使用此配置的每个完成的请求调用，默认值: nil
    @objc open var transactionMetricsObserver: CYLCurlTransactionMetricsObserverBlock?

    // MARK: - 初始化

    @objc public required override init() {
        super.init()
    }

    // MARK: - 工厂方法

    /// 创建具有标准设置的默认配置
    @objc(defaultConfiguration)
    open class func defaultConfiguration() -> CYLCurlConfiguration {
        return CYLCurlConfiguration()
    }

    // MARK: - NSCopying协议

    @objc(copyWithZone:)
    open func copy(with _: NSZone? = nil) -> Any {
        let copy = type(of: self).init()

        // 复制所有属性
        copy.httpVersion = httpVersion
        copy.connectTimeoutInterval = connectTimeoutInterval
        copy.connectTimeoutIsExplicit = connectTimeoutIsExplicit
        copy.enableBuiltInGzip = enableBuiltInGzip
        copy.enableBuiltInRedirection = enableBuiltInRedirection
        copy.useBuiltInCookieStorage = useBuiltInCookieStorage

        copy.dnsResolver = dnsResolver
        copy.dnsResolveHandler = dnsResolveHandler
        copy.proxyServer = proxyServer
        copy.disabledWhenUsingSystemProxy = disabledWhenUsingSystemProxy

        copy.caFilePath = caFilePath
        copy.publicKeyPinningKeyPath = publicKeyPinningKeyPath
        copy.certificateValidationEnabled = certificateValidationEnabled
        copy.domainNameVerificationEnabled = domainNameVerificationEnabled

        copy.domainWhiteList = domainWhiteList
        copy.domainBlackList = domainBlackList
        copy.urlPathBlackList = urlPathBlackList

        copy.cacheEnabled = cacheEnabled
        copy.maximumCacheableBodyBytes = maximumCacheableBodyBytes
        // 缓存全局管理，不属于配置

        copy.transactionMetricsObserver = transactionMetricsObserver

        return copy
    }

    /// 创建配置的深拷贝。（Objective-C 调用方使用 NSObject 的 `-copy`，它走 `copyWithZone:`。）
    @nonobjc open func copy() -> CYLCurlConfiguration {
        return copy(with: nil) as! CYLCurlConfiguration
    }

    // MARK: - 比较

    /// 与另一个配置进行比较
    @objc(isEqualToConfiguration:)
    open func isEqual(to configuration: CYLCurlConfiguration) -> Bool {
        if self === configuration { return true }

        // 比较所有属性
        if httpVersion != configuration.httpVersion { return false }
        if connectTimeoutInterval != configuration.connectTimeoutInterval { return false }
        if enableBuiltInGzip != configuration.enableBuiltInGzip { return false }
        if enableBuiltInRedirection != configuration.enableBuiltInRedirection { return false }
        if useBuiltInCookieStorage != configuration.useBuiltInCookieStorage { return false }

        if dnsResolver.map({ ObjectIdentifier($0) }) != configuration.dnsResolver.map({ ObjectIdentifier($0) }) { return false }
        if proxyServer != configuration.proxyServer { return false }
        if disabledWhenUsingSystemProxy != configuration.disabledWhenUsingSystemProxy { return false }

        if caFilePath != configuration.caFilePath { return false }
        if publicKeyPinningKeyPath != configuration.publicKeyPinningKeyPath { return false }
        if certificateValidationEnabled != configuration.certificateValidationEnabled { return false }
        if domainNameVerificationEnabled != configuration.domainNameVerificationEnabled { return false }

        if domainWhiteList != configuration.domainWhiteList { return false }
        if domainBlackList != configuration.domainBlackList { return false }
        if urlPathBlackList != configuration.urlPathBlackList { return false }

        if cacheEnabled != configuration.cacheEnabled { return false }
        if maximumCacheableBodyBytes != configuration.maximumCacheableBodyBytes { return false }

        // 注意：不比较block (transactionMetricsObserver, dnsResolveHandler)

        return true
    }

    open override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? CYLCurlConfiguration else { return false }
        return isEqual(to: other)
    }

    open override var hash: Int {
        var hash = 0
        hash ^= httpVersion.rawValue
        hash ^= NSNumber(value: connectTimeoutInterval).hash
        hash ^= enableBuiltInGzip ? 1 : 0
        hash ^= enableBuiltInRedirection ? 2 : 0
        hash ^= (proxyServer as NSString?)?.hash ?? 0
        hash ^= (caFilePath as NSString?)?.hash ?? 0
        hash ^= (publicKeyPinningKeyPath as NSString?)?.hash ?? 0
        hash ^= certificateValidationEnabled ? 8 : 0
        hash ^= domainNameVerificationEnabled ? 16 : 0
        hash ^= (domainWhiteList as NSArray?)?.hash ?? 0
        hash ^= (domainBlackList as NSArray?)?.hash ?? 0
        hash ^= (urlPathBlackList as NSArray?)?.hash ?? 0
        hash ^= cacheEnabled ? 32 : 0
        hash ^= Int(bitPattern: maximumCacheableBodyBytes)
        return hash
    }

    // MARK: - 描述

    open override var description: String {
        return String(format: "<%@: %p, httpVersion=%ld, connectTimeout=%.1f, gzip=%@, redirect=%@, proxy=%@>",
                      NSStringFromClass(type(of: self)),
                      self,
                      httpVersion.rawValue,
                      connectTimeoutInterval,
                      enableBuiltInGzip ? "YES" : "NO",
                      enableBuiltInRedirection ? "YES" : "NO",
                      proxyServer ?? "none")
    }
}
