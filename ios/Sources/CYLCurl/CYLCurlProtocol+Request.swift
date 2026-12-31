// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Request.swift
//  CYLCurl
//
//  Which requests are taken, their configuration and cache policy.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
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
    func resolveConfiguration() -> CYLCurlConfiguration? {
        // 尝试从protocol property中获取配置ID
        if let configID = URLProtocol.property(forKey: kCYLCurlConfigurationIDKey, in: request) as? String {
            cylLogDebug("EC-MultiInstance", "Using configuration \(configID) for request")
            return CYLCurlConfigurationManager.shared.configuration(forID: configID)
        }

        // 请求没有指定配置时使用默认配置
        cylLogDebug("EC-MultiInstance", "Using default configuration for request")
        return defaultConfig
    }

    var frozenURLString: String {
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
    var cacheUsable: Bool {
        cacheInUse && isFrozenGET && frozenRequest.value(forHTTPHeaderField: "Range") == nil
            && frozenRequest.value(forHTTPHeaderField: "If-Range") == nil
    }

    /// `cachePolicy` of the request: the reload policies skip the stored answer and the conditional headers (the new answer is stored).
    private var ignoresCachedResponse: Bool {
        frozenRequest.cachePolicy == .reloadIgnoringLocalCacheData || frozenRequest.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData
    }

    var cacheLookupAllowed: Bool { cacheUsable && !ignoresCachedResponse }
    var answersFromCacheOnly: Bool { frozenRequest.cachePolicy == .returnCacheDataDontLoad }
}
