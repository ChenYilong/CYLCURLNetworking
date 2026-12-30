// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+RedirectRequest.swift
//  CYLCurl
//
//  Who follows a redirect and the request that follows it.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    /// [EN] Whether libcurl itself follows redirects. Not when the configuration turns it off, nor when the method is a custom
    /// one (libcurl keeps DELETE or PATCH after a 303 instead of switching to GET), nor when a resolver maps hosts (libcurl
    /// would resolve the next hop by the system DNS). Then, with built-in redirection on, this protocol follows every hop
    /// itself (`followRedirect`, asking the resolver each time); with it off the redirect is handed to the URL loading
    /// system (`handOverRedirect`). The method, body and credentials are corrected by `redirectRequest` either way.
    /// [CN] 是否由 libcurl 自己跟随重定向。配置关闭、自定义方法（303 后 libcurl 仍保留 DELETE/PATCH）、或设置了域名映射
    /// （libcurl 会用系统 DNS 解析下一跳）时都不是：内置重定向开启时由本协议逐跳自己跟随（`followRedirect`，每次询问解析器）；
    /// 关闭时把重定向交给 URL 加载系统（`handOverRedirect`）。方法、请求体与凭据两种情况下都由 `redirectRequest` 修正。
    var followsRedirectsItself: Bool { followsRedirects }

    func decideWhoFollowsRedirects() -> Bool {
        let configuration: CYLCurlConfiguration = resolvedConfiguration
        guard configuration.enableBuiltInRedirection else { return false }
        if configuration.dnsResolver != nil || configuration.dnsResolveHandler != nil { return false }
        // The system proxy is chosen per URL, and libcurl would keep the choice of the first one.
        if (configuration.proxyServer ?? "").isEmpty && CYLCurlProxySetting.hasSystemProxy { return false }
        switch (frozenRequest.httpMethod ?? kCYLHTTPMethodGet).uppercased() {
        case kCYLHTTPMethodGet, kCYLHTTPMethodHead, kCYLHTTPMethodPost, kCYLHTTPMethodPut: return true
        default: return false
        }
    }

    /// [EN] The request that follows a redirect, by the same rules as the Cronet side (`CYLHop`): the credentials stay behind
    /// when the host changes or https becomes http; a 303 (and a POST after 301 or 302) becomes a GET without a body.
    /// From http to https on the same host they go on here; a redirect that libcurl follows itself compares scheme and port
    /// and drops them there.
    /// [CN] 重定向后的请求，规则与 Cronet 一侧（`CYLHop`）一致：主机变化或 https 降为 http 时丢弃凭据；303（以及 301/302 后的
    /// POST）改为不带 body 的 GET。同一主机 http 到 https 时这里保留凭据；libcurl 自己跟随时按协议与端口比较，会丢弃。
    private func keepsCredentials(from source: URL?, to target: URL) -> Bool {
        guard let source, let sourceHost = source.host?.lowercased(), let targetHost = target.host?.lowercased(),
              sourceHost == targetHost else { return false }
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        let from = source.scheme?.lowercased()
        let to = target.scheme?.lowercased()
        if from == to { return port(source) == port(target) }
        return from == "http" && to == "https" && port(source) == 80 && port(target) == 443
    }

    func hasUserInfo(_ url: URL?) -> Bool {
        url?.user != nil || url?.password != nil
    }

    /// The percent-decoded user and password of a URL, or nil when it has neither or one that cannot be passed on.
    func urlLogin(_ url: URL?) -> (user: String, password: String)? {
        guard hasUserInfo(url), let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        func decoded(_ part: String?) -> String? {
            guard let text = (part ?? "").removingPercentEncoding, !text.contains("\0") else { return nil }
            return text
        }
        guard let user = decoded(parts.percentEncodedUser), let password = decoded(parts.percentEncodedPassword) else { return nil }
        return (user, password)
    }

    /// `target` with the login of `source`, when both have the same origin and `target` names none itself.
    private func keepingLogin(of source: URL?, in target: URL) -> URL {
        guard isSameOrigin(source, target), !hasUserInfo(target), hasUserInfo(source), let source,
              let from = URLComponents(url: source, resolvingAgainstBaseURL: true),
              var parts = URLComponents(url: target, resolvingAgainstBaseURL: true) else { return target }
        parts.percentEncodedUser = from.percentEncodedUser
        parts.percentEncodedPassword = from.percentEncodedPassword
        return parts.url ?? target
    }

    /// Scheme, host (as written, case aside) and effective port (80 or 443 when the URL names none). libcurl compares the
    /// same three, after it has shortened an IPv6 literal.
    func isSameOrigin(_ first: URL?, _ second: URL?) -> Bool {
        guard let first, let second else { return false }
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        return first.scheme?.lowercased() == second.scheme?.lowercased() && first.host?.lowercased() == second.host?.lowercased()
            && port(first) == port(second)
    }

    func redirectRequest(to target: URL, status: Int, from source: URL?) -> URLRequest? {
        let redirected = (frozenRequest! as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.removeProperty(forKey: kCYLCurlHandledKey, in: redirected)
        redirected.url = keepingLogin(of: source, in: target)
        let method = (frozenRequest.httpMethod ?? kCYLHTTPMethodGet).uppercased()
        if status == 303 && method != kCYLHTTPMethodHead || (status == 301 || status == 302) && method == kCYLHTTPMethodPost {
            redirected.httpMethod = kCYLHTTPMethodGet
            redirected.httpBody = nil
            redirected.httpBodyStream = nil
            redirected.setValue(nil, forHTTPHeaderField: "Content-Type")
            redirected.setValue(nil, forHTTPHeaderField: "Content-Length")
        }
        // Credentials stay behind unless host, port and scheme are kept (http to https on the default ports is allowed, as in
        // `CYLHop`; a redirect that libcurl follows itself drops them from http to https). A Host header of the caller belongs to the first
        // origin (scheme, host, port): it stays behind when any of the three changes. libcurl 8.24.0 differs on a chain
        // A, B, A that it follows itself: it compares with the first origin, so it sends the header again on the third hop.
        if !keepsCredentials(from: source, to: target) {
            redirected.setValue(nil, forHTTPHeaderField: "Authorization")
            redirected.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        if !isSameOrigin(source, target) {
            redirected.setValue(nil, forHTTPHeaderField: "Host")
        }
        // A request that keeps its body, given as a stream that was read (the copy shares it; a body given as `Data` gets a new
        // stream): it gets the body again from what was read, or the request fails. A read stream is never passed on; a
        // stream that was never opened (GET, HEAD, Content-Length 0) was not read, so it goes on as it is.
        if let stream = redirected.httpBodyStream, stream === frozenRequest.httpBodyStream, stream.streamStatus != .notOpen {
            guard bodyReplayable, bodyReached else {
                endRedirect(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorRequestBodyStreamExhausted))
                return nil
            }
            redirected.httpBodyStream = InputStream(data: bodyReplay)
            // The new stream holds the body: this hop's copy is not needed any more.
            bodyReplayable = false
            bodyReplay = Data()
            bodyPosition = 0
        }
        return redirected as URLRequest
    }

    /// [EN] The URL a `Location` value points to, or nil when it is not a usable http or https URL with a host, whatever
    /// else it names (file:, ftp:, gopher:; the 3xx is then the response itself).
    /// A value with characters the URL parser refuses (a space, raw non-ASCII) is percent-encoded first, as libcurl does.
    /// [CN] `Location` 指向的 URL；不是可用 URL 时为 nil（此时 3xx 本身就是响应）。含解析器拒绝的字符（空格、原始非 ASCII）时先做百分号编码，与 libcurl 一致。
    func redirectTarget(_ location: String, relativeTo base: URL?) -> URL? {
        let encoded = location.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "%#"))
            .union(.urlPathAllowed).union(.urlHostAllowed))
        guard let url = URL(string: location, relativeTo: base)?.absoluteURL ?? encoded.flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
    }
}
