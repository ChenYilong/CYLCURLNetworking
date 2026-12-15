import Cronet
import Foundation

/// Engine options. The same fields exist on every platform wrapper (Android, Flutter, React Native, HarmonyOS).
@objc(CYLCronetOptions)
public final class CYLCronetOptions: NSObject {
    @objc public var enableQuic = true
    @objc public var enableHttp2 = true
    @objc public var enableBrotli = true
    @objc public var userAgent: String?
    /// Host name to IP address, for example from HTTPDNS. TLS still uses the host name for SNI and certificate checks.
    @objc public var hostMappings: [String: String] = [:]
}

/// A finished response.
@objc(CYLCronetResponse)
public final class CYLCronetResponse: NSObject {
    @objc public let url: String
    @objc public let status: Int
    @objc public let headers: [String: String]
    @objc public let body: Data

    init(url: String, status: Int, headers: [String: String], body: Data) {
        self.url = url
        self.status = status
        self.headers = headers
        self.body = body
    }
}

/// A small wrapper around Cronet (Chromium's network stack) with IP direct connection.
@objc(CYLCronet)
public final class CYLCronet: NSObject {
    /// The domain of the errors this wrapper raises itself. Code 1: `start(options:)` has not been called.
    @objc public static let errorDomain = "CYLCronet"

    private static let lock = NSLock()
    private static var session: URLSession?

    /// Starts Cronet. Call once, on the main thread, before any request. Later calls do nothing.
    @objc(startWithOptions:)
    public static func start(options: CYLCronetOptions) {
        lock.lock()
        defer { lock.unlock() }
        guard session == nil else { return }
        Cronet.setQuicEnabled(options.enableQuic)
        Cronet.setHttp2Enabled(options.enableHttp2)
        Cronet.setBrotliEnabled(options.enableBrotli)
        if let userAgent = options.userAgent, !userAgent.isEmpty {
            Cronet.setUserAgent(userAgent, partial: false)
        }
        Cronet.start()
        // Set after the start: on iOS, Cronet 107 ignores the "HostResolverRules" experimental option.
        if let rules = hostResolverRules(for: options.hostMappings), !rules.isEmpty {
            Cronet.setHostResolverRulesForTesting(rules)
        }
        let configuration = URLSessionConfiguration.default
        Cronet.install(into: configuration)
        session = URLSession(configuration: configuration)
    }

    /// Replaces the host-to-IP mapping of the running engine (for example when HTTPDNS answers). It applies to new
    /// connections. Ignored before `start(options:)` and for an invalid mapping.
    /// Uses Cronet's `+setHostResolverRulesForTesting:`, which exists in Cronet 107 and is not a stable API.
    @objc(setHostMappings:)
    public static func setHostMappings(_ hostMappings: [String: String]) {
        guard let rules = hostResolverRules(for: hostMappings) else { return }
        lock.lock()
        defer { lock.unlock() }
        if session != nil {
            Cronet.setHostResolverRulesForTesting(rules)
        }
    }

    /// Installs Cronet into a session configuration, for apps that use URLSession directly (for example
    /// CYLWebViewController's `sessionConfigurationHandler`). Call after `start(options:)`.
    @objc(installIntoSessionConfiguration:)
    public static func install(into configuration: URLSessionConfiguration) {
        Cronet.install(into: configuration)
    }

    /// Sends one request through Cronet. Redirects are followed. `completion` runs on a background queue.
    /// Before `start(options:)` there is no task, and `completion` gets an error of `errorDomain`.
    @objc(requestWithURL:method:headers:body:completion:)
    @discardableResult
    public static func request(
        url: String,
        method: String,
        headers: [String: String]?,
        body: Data?,
        completion: @escaping (CYLCronetResponse?, Error?) -> Void
    ) -> URLSessionDataTask? {
        lock.lock()
        let session = self.session
        lock.unlock()
        guard let session = session else {
            fail(completion, errorDomain, 1, "CYLCronet.start(options:) has not been called")
            return nil
        }
        guard let target = URL(string: url) else {
            fail(completion, NSURLErrorDomain, NSURLErrorBadURL, "invalid URL")
            return nil
        }
        var request = URLRequest(url: target)
        request.httpMethod = method.isEmpty ? "GET" : method
        headers?.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.httpBody = body
        let task = session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(nil, error)
                return
            }
            let http = response as? HTTPURLResponse
            var fields: [String: String] = [:]
            http?.allHeaderFields.forEach { fields["\($0.key)"] = "\($0.value)" }
            completion(CYLCronetResponse(url: response?.url?.absoluteString ?? url, status: http?.statusCode ?? 0,
                                         headers: fields, body: data ?? Data()), nil)
        }
        task.resume()
        return task
    }

    /// `MAP host ip, MAP host ip` in Chromium's host mapping rule syntax, sorted by host. Nil for an invalid entry.
    @objc(hostResolverRulesForMappings:)
    public static func hostResolverRules(for hostMappings: [String: String]) -> String? {
        let hostCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-*"))
        let ipCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".:[]"))
        var rules: [String] = []
        for (host, ip) in hostMappings.sorted(by: { $0.key < $1.key }) {
            guard !host.isEmpty, !ip.isEmpty,
                  host.unicodeScalars.allSatisfy(hostCharacters.contains),
                  ip.unicodeScalars.allSatisfy(ipCharacters.contains) else { return nil }
            // An IPv6 literal must be in brackets in a mapping rule.
            let target = ip.contains(":") && !ip.hasPrefix("[") ? "[\(ip)]" : ip
            rules.append("MAP \(host) \(target)")
        }
        return rules.joined(separator: ", ")
    }

    private static func fail(_ completion: @escaping (CYLCronetResponse?, Error?) -> Void,
                             _ domain: String, _ code: Int, _ message: String) {
        let error = NSError(domain: domain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        DispatchQueue.global().async { completion(nil, error) }
    }
}
