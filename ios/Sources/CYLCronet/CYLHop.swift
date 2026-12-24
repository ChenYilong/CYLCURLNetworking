import Foundation

/// What Cronet does not do around a request: cookies and redirects. Shared by
/// `CYLCronet.request` and the CYLCURLNetworking module.
@_spi(CYLCURLNetworking) public enum CYLHop {
    public static let redirectLimit = 20

    /// The headers to send: the request's own, and the stored cookies unless it has a `Cookie` header.
    public static func headers(of request: URLRequest, cookies storage: HTTPCookieStorage?) -> [String: String] {
        var headers = request.allHTTPHeaderFields ?? [:]
        // Cronet sets these itself, and only decodes what it asked for.
        for name in headers.keys where ["accept-encoding", "content-length"].contains(name.lowercased()) {
            headers[name] = nil
        }
        if request.httpShouldHandleCookies, request.value(forHTTPHeaderField: "Cookie") == nil, let url = request.url,
           let cookies = storage?.cookies(for: url), !cookies.isEmpty {
            headers.merge(HTTPCookie.requestHeaderFields(with: cookies)) { _, new in new }
        }
        return headers
    }

    /// The response of one hop, after its cookies are stored.
    public static func response(_ head: CYLHead, to request: URLRequest,
                                cookies storage: HTTPCookieStorage?) -> HTTPURLResponse {
        let url = URL(string: head.url) ?? request.url!
        if request.httpShouldHandleCookies, let storage = storage,
           // HTTP/2 names are in lower case, and the parser only knows `Set-Cookie`.
           let lines = head.headers.first(where: { $0.key.lowercased() == "set-cookie" })?.value {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": lines], for: url)
            storage.setCookies(cookies, for: url, mainDocumentURL: request.mainDocumentURL)
        }
        return HTTPURLResponse(url: url, statusCode: head.status, httpVersion: "HTTP/1.1", headerFields: head.headers)!
    }

    /// The request that follows a redirect to `location`, or nil when the location is not a URL.
    public static func redirected(_ request: URLRequest, after response: HTTPURLResponse,
                                  to location: String) -> URLRequest? {
        guard let target = URL(string: location, relativeTo: response.url)?.absoluteURL else { return nil }
        var next = request
        next.url = target
        let method = request.httpMethod ?? "GET"
        let status = response.statusCode
        if status == 303 && method != "HEAD" || (status == 301 || status == 302) && method == "POST" {
            next.httpMethod = "GET"
            next.httpBody = nil
            next.httpBodyStream = nil
            next.setValue(nil, forHTTPHeaderField: "Content-Type")
        }
        // Credentials stay behind unless the redirect keeps host, port and scheme (an upgrade from http to https on the
        // default ports is allowed); a Host header of the caller is for the first host only.
        if !keepsCredentials(from: response.url, to: target) {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
            next.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        if !sameOrigin(response.url, target) {
            next.setValue(nil, forHTTPHeaderField: "Host")
        }
        return next
    }

    private static func sameOrigin(_ source: URL?, _ target: URL) -> Bool {
        func origin(_ url: URL?) -> [String]? {
            guard let url, let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
            return [scheme, host, String(url.port ?? (scheme == "https" ? 443 : 80))]
        }
        return origin(source) == origin(target)
    }

    /// Whether Authorization and Cookie of the caller may go to `target`: same host, same effective port, same scheme.
    /// The one exception is http to https on the default ports.
    static func keepsCredentials(from source: URL?, to target: URL) -> Bool {
        guard let source, let sourceHost = source.host?.lowercased(), let targetHost = target.host?.lowercased(),
              sourceHost == targetHost else { return false }
        func port(_ url: URL) -> Int { url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80) }
        let from = source.scheme?.lowercased()
        let to = target.scheme?.lowercased()
        if from == to { return port(source) == port(target) }
        return from == "http" && to == "https" && port(source) == 80 && port(target) == 443
    }
}
