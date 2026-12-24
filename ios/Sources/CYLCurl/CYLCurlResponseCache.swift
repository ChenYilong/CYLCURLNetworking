// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlResponseCache.swift
//  CYLCurl
//
//  Created by xuyecan on 2025/5/12.
//

import Foundation

private func immutableData(_ data: Data?) -> Data {
    return data ?? Data()
}

private func immutableResponse(_ response: URLResponse, _ userInfo: [AnyHashable: Any]?) -> URLResponse {
    guard let httpResponse = response as? HTTPURLResponse, let url = httpResponse.url else {
        return response
    }
    let httpVersion = userInfo?[kCYLUserInfoKeyOriginalHTTPVersion] as? String ?? "HTTP/1.1"
    return HTTPURLResponse(url: url,
                           statusCode: httpResponse.statusCode,
                           httpVersion: httpVersion,
                           headerFields: cylImmutableHTTPHeaderFields(httpResponse.allHeaderFields)) ?? response
}

final class CYLCurlResponseCache: @unchecked Sendable {

    private let urlCache = URLCache.shared
    private let cacheQueue = DispatchQueue(label: "com.alicloud.cylcurl.cacheQueue")

    /// 缓存HTTP响应。先检查响应是否适合缓存。
    /// - Parameter httpVersion: 原始响应的HTTP版本 (例如 "HTTP/1.1", "HTTP/2")
    func cache(response: HTTPURLResponse, data: Data, for request: URLRequest, httpVersion: String?) {
        cacheQueue.sync {
            autoreleasepool {
                // request.url 用于CachedURLResponse初始化，因为response.url可能因重定向而与原始请求URL不同
                let cached = CachedURLResponse.cylCachedResponse(httpResponse: response,
                                                                  data: data,
                                                                  httpVersion: httpVersion,
                                                                  originalRequest: request)

                if let cached {
                    let sanitized = sanitizedResponseForStorage(cached, stage: "cacheResponse.beforeStore", request: request)
                    cylLogDebug("EC-Cache", "Storing response in cache for URL: \(request.url?.absoluteString ?? "(null)")")
                    urlCache.storeCachedResponse(sanitized, for: request)
                } else {
                    cylLogDebug("EC-Cache", "Response not cacheable for URL: \(request.url?.absoluteString ?? "(null)")")
                }
            }
        }
    }

    /// 获取请求对应的缓存响应：仍然新鲜，或已过期但包含验证器 (ETag/Last-Modified)，可用于条件GET。
    /// 已过期且没有验证器的响应会从缓存中移除并返回nil。
    func cachedResponse(for request: URLRequest) -> CachedURLResponse? {
        return cacheQueue.sync {
            autoreleasepool { () -> CachedURLResponse? in
                guard let cached = urlCache.cachedResponse(for: request) else {
                    cylLogDebug("EC-Cache", "No cached response found for URL: \(request.url?.absoluteString ?? "(null)")")
                    return nil
                }

                // 检查是否是 HTTPURLResponse，扩展方法依赖这个
                if !(cached.response is HTTPURLResponse) {
                    urlCache.removeCachedResponse(for: request)
                    return nil
                }

                // Entries that this version does not store (older versions left some): a 206, and a response with Vary: Cookie.
                if let http = cached.response as? HTTPURLResponse,
                   http.statusCode == 206 || cylVaryNamesCookie(http.value(forHTTPHeaderField: kCYLHTTPHeaderVary)) {
                    urlCache.removeCachedResponse(for: request)
                    return nil
                }

                // 验证Vary头匹配
                if !cached.cylMatchesVaryHeaders(for: request) {
                    // Vary头不匹配，视为缓存未命中（不移除，可能有其他变体适用）
                    cylLogDebug("EC-Cache", "Vary header mismatch for URL: \(request.url?.absoluteString ?? "(null)")")
                    return nil
                }

                // cylIsResponseStillFresh 也会检查请求的 no-cache 等指令
                let isFresh = cached.cylIsResponseStillFresh(for: request)
                let requiresRevalidation = cached.cylRequiresRevalidation() // 例如 Cache-Control: no-cache

                if isFresh && !requiresRevalidation {
                    return cached // 响应是新鲜的且不需要重新验证
                }

                // 响应要么是陈旧的，要么需要重新验证；有验证器则可以用于条件请求
                if cached.cylETag() != nil || cached.cylLastModified() != nil {
                    return cached
                }

                // 陈旧/需要验证，但没有验证器，则此缓存无用
                urlCache.removeCachedResponse(for: request)
                return nil
            }
        }
    }

    /// 当收到304 Not Modified响应时，使用新的HTTP响应头更新缓存的响应。
    func updateCachedResponse(headers newResponseHeaders: [String: String], for request: URLRequest) -> CachedURLResponse? {
        return cacheQueue.sync {
            autoreleasepool { () -> CachedURLResponse? in
                guard let old = urlCache.cachedResponse(for: request) else {
                    return nil
                }

                if !(old.response is HTTPURLResponse) {
                    cylLogInfo("EC-Cache", "Invalid cached response type during 304 update for URL: \(request.url?.absoluteString ?? "(null)")")
                    urlCache.removeCachedResponse(for: request)
                    return nil
                }

                guard let updated = old.cylUpdatedResponse(headersFrom304: newResponseHeaders) else {
                    // 移除旧的，因为它可能已损坏或无法正确更新
                    urlCache.removeCachedResponse(for: request)
                    return nil
                }
                let sanitized = sanitizedResponseForStorage(updated, stage: "updateCachedResponse.beforeStore", request: request)
                urlCache.storeCachedResponse(sanitized, for: request)
                return sanitized
            }
        }
    }

    private func sanitizedResponseForStorage(_ cached: CachedURLResponse, stage: String,
                                             request: URLRequest) -> CachedURLResponse {
        let userInfo = cached.userInfo
        var sanitizedUserInfo: [AnyHashable: Any]?

        if let userInfo {
            var failure = "(unknown)"
            sanitizedUserInfo = cylImmutablePropertyListDictionary(userInfo, failure: &failure)
            if sanitizedUserInfo == nil {
                cylLogInfo("EC-Cache", "[\(stage)] dropping invalid cachedResponse.userInfo before store. url=\(request.url?.absoluteString ?? "(null)") error=\(failure)")
            }
        }

        return CachedURLResponse(response: immutableResponse(cached.response, sanitizedUserInfo ?? userInfo),
                                 data: immutableData(cached.data),
                                 userInfo: sanitizedUserInfo,
                                 storagePolicy: cached.storagePolicy)
    }
}
