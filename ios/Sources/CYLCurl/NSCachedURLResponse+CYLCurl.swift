// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  NSCachedURLResponse+CYLCurl.swift
//  CYLCurl
//
//  Created by xuyecan on 2025/5/12.
//

import Foundation

private let kCYLMissingVaryHeaderSentinel = "__CYLCURL_MISSING_VARY_HEADER__"

func cylImmutableHTTPHeaderFields(_ headers: [AnyHashable: Any]) -> [String: String] {
    var immutable: [String: String] = [:]
    for (key, value) in headers {
        if let key = key as? String, let value = value as? String {
            immutable[key] = value
        }
    }
    return immutable
}

func cylImmutablePropertyListDictionary(_ dictionary: [AnyHashable: Any],
                                        failure: inout String) -> [AnyHashable: Any]? {
    // 无效对象会让序列化抛出 Swift 捕获不到的 Objective-C 异常，先检查
    guard PropertyListSerialization.propertyList(dictionary, isValidFor: .binary) else {
        failure = "not a property list"
        return nil
    }
    do {
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .binary, options: 0)
        return try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [AnyHashable: Any]
    } catch {
        failure = error.localizedDescription
        return nil
    }
}

private func cylImmutablePropertyListDictionary(_ dictionary: [AnyHashable: Any]) -> [AnyHashable: Any]? {
    var failure = ""
    return cylImmutablePropertyListDictionary(dictionary, failure: &failure)
}

// 响应头名按 HTTP 语义不区分大小写（HTTP/2 下发的是小写），因此一律用 value(forHTTPHeaderField:) 读取
extension CachedURLResponse {

    private var cylHttpResponse: HTTPURLResponse? {
        return response as? HTTPURLResponse
    }

    // 从响应头中解析Cache-Control指令
    private func cylCacheControlDirectives() -> [String: String] {
        guard let http = cylHttpResponse else { return [:] }
        return cylParseCacheControlDirectives(http.value(forHTTPHeaderField: kCYLHTTPHeaderCacheControl))
    }

    // 计算响应的当前生命周期 (current_age)
    private func cylCurrentAge() -> TimeInterval {
        var apparentAge: TimeInterval = 0

        // 响应的Date头
        let dateHeaderDate = cylDate(fromRFC1123: userInfo?[kCYLUserInfoKeyOriginalDateHeader] as? String)

        // 响应被缓存的时间
        let responseTime = (userInfo?[kCYLUserInfoKeyStorageTimestamp] as? NSNumber)?.doubleValue ?? 0

        if let dateHeaderDate {
            // apparent_age = max(0, response_time - date_value)
            apparentAge = max(0, responseTime - dateHeaderDate.timeIntervalSince1970)
        }

        // resident_time = now - response_time
        let residentTime = Date().timeIntervalSince1970 - responseTime

        // Age头的值 (如果有)
        var ageHeaderValue: TimeInterval = 0
        if let age = cylHttpResponse?.value(forHTTPHeaderField: kCYLHTTPHeaderAge), !age.isEmpty {
            ageHeaderValue = (age as NSString).doubleValue
        }

        // current_age = age_value_at_receipt + (now - time_of_receipt)
        // age_value_at_receipt = MAX(age_header_value, apparent_age)
        return max(ageHeaderValue, apparentAge) + residentTime
    }

    // 计算响应的保鲜期 (freshness_lifetime)
    private func cylFreshnessLifetime() -> TimeInterval {
        let directives = cylCacheControlDirectives()

        // 使用 max-age
        if let maxAgeValue = directives[kCYLCacheControlMaxAge], !maxAgeValue.isEmpty {
            let maxAge = (maxAgeValue as NSString).doubleValue
            return maxAge > 0 ? maxAge : 0 // max-age=0 表示立即过时
        }

        // 回退到 Expires 头
        if let expiresDate = cylDate(fromRFC1123: userInfo?[kCYLUserInfoKeyOriginalExpiresHeader] as? String),
           let dateHeaderDate = cylDate(fromRFC1123: userInfo?[kCYLUserInfoKeyOriginalDateHeader] as? String) {
            // freshness_lifetime = expires_date - date_date
            let lifetime = expiresDate.timeIntervalSince(dateHeaderDate)
            return lifetime > 0 ? lifetime : 0
        }

        // 没有明确的保鲜信息，认为不新鲜
        return 0
    }

    // 内部辅助方法，用于实际检查响应是否可缓存
    private static func cylIsResponseCacheable(_ response: HTTPURLResponse) -> Bool {
        let directives = cylParseCacheControlDirectives(response.value(forHTTPHeaderField: kCYLHTTPHeaderCacheControl))
        let hasExpires = response.value(forHTTPHeaderField: kCYLHTTPHeaderExpires) != nil

        // 检查 Cache-Control: no-store
        if directives[kCYLCacheControlNoStore] != nil {
            return false
        }

        // 检查状态码
        switch response.statusCode {
        case 200, 203, 204:
            // 这些状态码默认可缓存，除非被Cache-Control覆盖
            break
        case 300, 301:
            // 这些需要显式的缓存头才能缓存
            if directives[kCYLCacheControlMaxAge] == nil && !hasExpires {
                return false
            }
        case 404, 405, 410:
            // 这些负面响应也可以缓存，如果服务器指示
            if directives[kCYLCacheControlMaxAge] == nil && !hasExpires && directives[kCYLCacheControlPublic] == nil {
                return false
            }
        default:
            // 其他状态码默认不可缓存，除非显式允许
            if directives[kCYLCacheControlPublic] == nil {
                return false
            }
        }

        // 如果响应包含 Vary: *，则不能缓存 (RFC 7231 Section 7.1.4)
        if response.value(forHTTPHeaderField: kCYLHTTPHeaderVary) == "*" {
            return false
        }
        // Vary: Cookie is not stored: the cookies go to libcurl, not into the request headers the entry is matched by, so the
        // entry of one user would be given to the next one.
        if cylVaryNamesCookie(response.value(forHTTPHeaderField: kCYLHTTPHeaderVary)) {
            return false
        }

        // 原实现在此检查了验证器/生命周期，但不拒绝（放宽以允许更多默认缓存）
        return true
    }

    /// 根据HTTP响应创建一个CachedURLResponse实例；不可缓存时返回nil。
    static func cylCachedResponse(httpResponse response: HTTPURLResponse,
                                   data: Data,
                                   httpVersion: String?,
                                   originalRequest: URLRequest) -> CachedURLResponse? {
        if !cylIsResponseCacheable(response) {
            return nil
        }

        var userInfo: [AnyHashable: Any] = [:]
        userInfo[kCYLUserInfoKeyStorageTimestamp] = NSNumber(value: Date().timeIntervalSince1970)

        if let date = response.value(forHTTPHeaderField: kCYLHTTPHeaderDate), !date.isEmpty {
            userInfo[kCYLUserInfoKeyOriginalDateHeader] = date
        }
        if let expires = response.value(forHTTPHeaderField: kCYLHTTPHeaderExpires), !expires.isEmpty {
            userInfo[kCYLUserInfoKeyOriginalExpiresHeader] = expires
        }
        if let httpVersion, !httpVersion.isEmpty {
            userInfo[kCYLUserInfoKeyOriginalHTTPVersion] = httpVersion
        }
        userInfo[kCYLUserInfoKeyOriginalStatusCode] = NSNumber(value: response.statusCode)

        // 存储Vary头和对应的请求头值，用于后续缓存匹配验证
        if let varyHeader = response.value(forHTTPHeaderField: kCYLHTTPHeaderVary), !varyHeader.isEmpty, varyHeader != "*" {
            userInfo[kCYLUserInfoKeyVaryHeader] = varyHeader

            // 提取并存储Vary指定的请求头值
            var varyValues: [String: String] = [:]
            for field in varyHeader.components(separatedBy: ",") {
                let trimmed = field.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    continue
                }
                varyValues[trimmed.lowercased()] = originalRequest.value(forHTTPHeaderField: trimmed)
                    ?? kCYLMissingVaryHeaderSentinel
            }
            userInfo[kCYLUserInfoKeyVaryValues] = varyValues
        }

        var immutable: HTTPURLResponse?
        if let url = response.url {
            let version = (httpVersion?.isEmpty == false) ? httpVersion! : "HTTP/1.1"
            immutable = HTTPURLResponse(url: url,
                                        statusCode: response.statusCode,
                                        httpVersion: version,
                                        headerFields: cylImmutableHTTPHeaderFields(response.allHeaderFields))
        }
        return CachedURLResponse(response: immutable ?? response,
                                 data: data,
                                 userInfo: cylImmutablePropertyListDictionary(userInfo),
                                 storagePolicy: .allowed)
    }

    /// 检查此缓存的响应是否仍然可用 (基于HTTP规范检查Cache-Control, Expires等)
    func cylIsResponseStillFresh(for request: URLRequest?) -> Bool {
        // 检查请求中是否有强制不使用缓存的指令
        if let request {
            let reqDirectives = cylParseCacheControlDirectives(request.value(forHTTPHeaderField: kCYLHTTPHeaderCacheControl))
            if reqDirectives[kCYLCacheControlNoCache] != nil { // 请求要求不使用缓存，直接联系服务器
                return false
            }
            if request.value(forHTTPHeaderField: kCYLHTTPHeaderPragma) == kCYLCacheControlNoCache { // HTTP/1.0
                return false
            }
            // max-age=0 in request also means revalidate
            if reqDirectives[kCYLCacheControlMaxAge] == "0" {
                return false // 必须重新验证
            }
        }

        let directives = cylCacheControlDirectives()

        // 如果响应中有 no-cache，则它从不是新鲜的，总需要验证
        if directives[kCYLCacheControlNoCache] != nil {
            return false
        }

        return cylCurrentAge() < cylFreshnessLifetime()
    }

    /// 指示此缓存条目是否包含 no-cache：可以存储，但每次使用前必须与服务器重新验证。
    func cylRequiresRevalidation() -> Bool {
        return cylCacheControlDirectives()[kCYLCacheControlNoCache] != nil
    }

    /// 指示此缓存条目是否包含 must-revalidate。
    func cylMustRevalidate() -> Bool {
        return cylCacheControlDirectives()[kCYLCacheControlMustRevalidate] != nil
    }

    /// ETag值，用于条件请求 (If-None-Match)
    func cylETag() -> String? {
        return cylHttpResponse?.value(forHTTPHeaderField: kCYLHTTPHeaderETag)
    }

    /// Last-Modified值，用于条件请求 (If-Modified-Since)
    func cylLastModified() -> String? {
        return cylHttpResponse?.value(forHTTPHeaderField: kCYLHTTPHeaderLastModified)
    }

    /// 使用304响应的新HTTP头更新此缓存响应的元数据，数据和存储策略保持不变。
    func cylUpdatedResponse(headersFrom304 received: [String: String]) -> CachedURLResponse? {
        // HTTP/2 and HTTP/3 servers send lower-case names: look every header up in lower case.
        let newHeaders = Dictionary(received.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
        guard let original = cylHttpResponse, let url = original.url else {
            return self // 无法处理
        }
        var updatedHeaders = cylImmutableHTTPHeaderFields(original.allHeaderFields)

        // 根据RFC 7232 Section 4.1, 304响应应包含这些头，如果它们在200 OK中会出现
        let headersToUpdateFrom304 = [
            kCYLHTTPHeaderCacheControl, kCYLHTTPHeaderDate, kCYLHTTPHeaderETag,
            kCYLHTTPHeaderExpires, kCYLHTTPHeaderLastModified, kCYLHTTPHeaderVary,
            "Content-Location",
        ]

        for key in headersToUpdateFrom304 {
            guard let value = newHeaders[key.lowercased()] else { continue }
            for existing in updatedHeaders.keys where existing.caseInsensitiveCompare(key) == .orderedSame {
                updatedHeaders.removeValue(forKey: existing)
            }
            updatedHeaders[key] = value
        }

        // The age counts from the answer that was just confirmed, not from the stored one.
        for existing in updatedHeaders.keys where existing.caseInsensitiveCompare("Age") == .orderedSame {
            updatedHeaders.removeValue(forKey: existing)
        }
        updatedHeaders["Age"] = newHeaders["age"]

        // HTTP 版本和状态码应来自原始缓存的响应
        let httpVersion = userInfo?[kCYLUserInfoKeyOriginalHTTPVersion] as? String ?? "HTTP/1.1"
        var statusCode = (userInfo?[kCYLUserInfoKeyOriginalStatusCode] as? NSNumber)?.intValue ?? 0
        if statusCode == 0 { statusCode = original.statusCode }
        if statusCode == 0 { statusCode = 200 } // 如果都找不到，默认200

        guard let synthesized = HTTPURLResponse(url: url, statusCode: statusCode,
                                                httpVersion: httpVersion, headerFields: updatedHeaders) else {
            return nil
        }

        // 更新userInfo中的时间戳和可能的Date/Expires头
        var updatedUserInfo = userInfo ?? [:]
        updatedUserInfo[kCYLUserInfoKeyStorageTimestamp] = NSNumber(value: Date().timeIntervalSince1970)
        if let date = newHeaders[kCYLHTTPHeaderDate.lowercased()] {
            updatedUserInfo[kCYLUserInfoKeyOriginalDateHeader] = date
        }
        if let expires = newHeaders[kCYLHTTPHeaderExpires.lowercased()] {
            updatedUserInfo[kCYLUserInfoKeyOriginalExpiresHeader] = expires
        }

        return CachedURLResponse(response: synthesized,
                                 data: data, // 304响应不包含数据，重用旧数据
                                 userInfo: cylImmutablePropertyListDictionary(updatedUserInfo),
                                 storagePolicy: storagePolicy)
    }

    /// 根据RFC 7234检查缓存响应的Vary头是否与给定请求匹配。
    func cylMatchesVaryHeaders(for request: URLRequest) -> Bool {
        guard let varyHeader = userInfo?[kCYLUserInfoKeyVaryHeader] as? String,
              let storedVaryValues = userInfo?[kCYLUserInfoKeyVaryValues] as? NSDictionary else {
            return true
        }

        for field in varyHeader.components(separatedBy: ",") {
            let trimmed = field.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                continue
            }

            guard let stored = storedVaryValues[trimmed.lowercased()] as? String else {
                return false
            }
            let requestValue = request.value(forHTTPHeaderField: trimmed)

            if stored == kCYLMissingVaryHeaderSentinel {
                if requestValue != nil {
                    return false
                }
            } else if stored != requestValue {
                return false
            }
        }
        return true
    }
}

// MARK: - Helper Functions

// DateFormatter 在 iOS 7+ 上可跨线程使用
private let httpDateFormatters: [DateFormatter] = [
    "EEE, dd MMM yyyy HH:mm:ss zzz",   // RFC 1123 (首选): Sun, 06 Nov 1994 08:49:37 GMT
    "EEEE, dd-MMM-yy HH:mm:ss zzz",    // RFC 850 (过时): Sunday, 06-Nov-94 08:49:37 GMT
    "EEE MMM d HH:mm:ss yyyy",         // asctime (过时): Sun Nov  6 08:49:37 1994
].map { format in
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = format
    return formatter
}

/// 将HTTP日期字符串转换为Date
/// Whether a `Vary` value lists `Cookie` or `*` (as one of several names too): such an answer is neither stored nor served.
func cylVaryNamesCookie(_ vary: String?) -> Bool {
    vary?.split(separator: ",").contains {
        let name = $0.trimmingCharacters(in: .whitespaces)
        return name == "*" || name.caseInsensitiveCompare("Cookie") == .orderedSame
    } ?? false
}

func cylDate(fromRFC1123 string: String?) -> Date? {
    guard let string, !string.isEmpty else { return nil }
    for formatter in httpDateFormatters {
        if let date = formatter.date(from: string) {
            return date
        }
    }
    return nil
}

/// 解析Cache-Control头的值为一个字典。键是指令名(小写)，值是指令值(不存在时为空字符串)。
func cylParseCacheControlDirectives(_ cacheControlValue: String?) -> [String: String] {
    guard let cacheControlValue, !cacheControlValue.isEmpty else { return [:] }

    var directives: [String: String] = [:]
    for component in cacheControlValue.components(separatedBy: ",") {
        let trimmed = component.trimmingCharacters(in: .whitespaces) as NSString
        if trimmed.length == 0 {
            continue
        }

        let equals = trimmed.range(of: "=")
        var name = trimmed as String
        var value = ""
        if equals.location != NSNotFound {
            name = trimmed.substring(to: equals.location).trimmingCharacters(in: .whitespaces)
            var raw = trimmed.substring(from: equals.location + 1).trimmingCharacters(in: .whitespaces) as NSString
            // 去除值两端的引号 (如果存在)
            if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.length > 1 {
                raw = raw.substring(with: NSRange(location: 1, length: raw.length - 2)) as NSString
            }
            value = raw as String
        }

        if !name.isEmpty {
            directives[name.lowercased()] = value
        }
    }
    return directives
}
