// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Response.swift
//  CYLCurl
//
//  Response headers and body.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    // MARK: - libcurl callbacks

    func didReceiveHeader(_ data: Data) {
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
    func cookieURL(_ url: URL?) -> URL? {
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
    static func hopURL(_ text: String) -> URL? {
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

    func didReceiveBody(_ data: Data) {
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
}
