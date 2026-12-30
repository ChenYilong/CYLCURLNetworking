// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+EasyHandle.swift
//  CYLCurl
//
//  The options of the easy handle, request headers included.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    /// Headers, body and the other options of the easy handle; an error means the request is not sent.
    func prepareEasyHandle(_ easyHandle: UnsafeMutableRawPointer) -> NSError? {
        populateRequestHeader(easyHandle)
        populateRequestBody(easyHandle)
        // Set once the list is complete: libcurl 8.24.0 copies it here, and the body setup appends `Expect:` to it.
        cylcurl_easy_setopt_slist(easyHandle, CURLOPT_HTTPHEADER, requestHeaderFields)

        // A line break in a name or value would be sent as a header line of its own.
        let unsafeHeader = (frozenRequest.allHTTPHeaderFields ?? [:]).contains { Self.hasControlCharacter($0.key) || Self.hasControlCharacter($0.value) }
        let refusal = unsafeHeader ? NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL, userInfo: [NSLocalizedDescriptionKey: "A header name or value has a control character"]) : nil
        return refusal ?? configEasyHandle(easyHandle)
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
