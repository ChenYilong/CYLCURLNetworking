// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Settings.swift
//  CYLCurl
//
//  Public settings of CYLCurlProtocol.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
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
