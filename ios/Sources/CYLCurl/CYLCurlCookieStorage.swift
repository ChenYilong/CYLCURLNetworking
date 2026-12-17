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
}
