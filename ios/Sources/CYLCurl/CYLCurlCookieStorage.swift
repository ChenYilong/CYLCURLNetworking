// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlCookieStorage.swift
//  CYLCurl
//
//  Created by xuyecan on 2025/2/3.
//

import Foundation

final class CYLCurlCookieStorage: Sendable {

    static let shared = CYLCurlCookieStorage()

    /// 从 Set-Cookie header 值设置 cookies
    func setCookie(string cookieString: String, for url: URL?) {
        guard !cookieString.isEmpty, let url else { return }

        // 解析 Set-Cookie 字符串并设置到 NSHTTPCookieStorage
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": cookieString], for: url)
        HTTPCookieStorage.shared.setCookies(cookies, for: url, mainDocumentURL: nil)
    }

    /// 获取指定 URL 的 cookie 字符串
    func cookieString(for url: URL?) -> String? {
        guard let url else { return nil }

        let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
        return HTTPCookie.requestHeaderFields(with: cookies)["Cookie"]
    }

    /// [EN] Every unexpired stored cookie as Netscape cookie-file lines, for libcurl's own cookie engine. The engine sends a
    /// cookie only to the domain, path and scheme it belongs to, so a redirect to another host does not carry it.
    /// [CN] 所有未过期的已存 Cookie，格式为 Netscape cookie 文件行，交给 libcurl 自带的 Cookie 引擎：引擎只向 Cookie
    /// 所属的域名、路径和协议发送，重定向到其他主机时不会带上。
    func netscapeLines() -> [String] {
        let now = Date()
        return (HTTPCookieStorage.shared.cookies ?? []).filter { ($0.expiresDate ?? .distantFuture) > now }.map { cookie in
            let hostOnly = !cookie.domain.hasPrefix(".")
            let domain = (cookie.isHTTPOnly ? "#HttpOnly_" : "") + cookie.domain
            let expires = Int(cookie.expiresDate?.timeIntervalSince1970 ?? 0)
            return [domain, hostOnly ? "FALSE" : "TRUE", cookie.path, cookie.isSecure ? "TRUE" : "FALSE", String(expires),
                    cookie.name, cookie.value].joined(separator: "\t")
        }
    }
}
