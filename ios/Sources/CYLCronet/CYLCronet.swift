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
///
/// Cronet has no call to change the host mapping of a running engine. `setHostMappings` therefore builds a new engine
/// with the new mapping, as the Android wrapper does: requests already running finish on the old engine, new ones use
/// the new one, and the new engine starts without the old one's open connections.
@objc(CYLCronet)
public final class CYLCronet: NSObject {
    /// The domain of the errors this wrapper raises itself. Code 1: `start(options:)` has not been called.
    @objc public static let errorDomain = "CYLCronet"
    /// The domain of Cronet's network errors. The code is Chromium's net error, for example -202 for a certificate
    /// that does not match or is not trusted.
    @objc public static let networkErrorDomain = "CYLCronetNetwork"

    private static let lock = NSLock()
    private static var options = CYLCronetOptions()
    private static var engine: CYLEngine?

    /// Starts Cronet. Call once, before any request. Later calls do nothing.
    @objc(startWithOptions:)
    public static func start(options: CYLCronetOptions) {
        lock.lock()
        defer { lock.unlock() }
        guard engine == nil else { return }
        self.options = options
        engine = CYLEngine(options: options, rules: hostResolverRules(for: options.hostMappings))
    }

    /// Replaces the host-to-IP mapping (for example when HTTPDNS answers). Ignored before `start(options:)` and for
    /// an invalid mapping.
    @objc(setHostMappings:)
    public static func setHostMappings(_ hostMappings: [String: String]) {
        guard let rules = hostResolverRules(for: hostMappings) else { return }
        lock.lock()
        defer { lock.unlock() }
        guard let old = engine, let new = CYLEngine(options: options, rules: rules) else { return }
        engine = new
        old.retire()
    }

    /// The version of the running engine, or an empty string before `start(options:)`.
    @objc public static var engineVersion: String {
        lock.lock()
        defer { lock.unlock() }
        return engine?.version ?? ""
    }

    /// Sends one request through Cronet. Redirects are followed. `completion` runs on a background queue. A body
    /// without a `Content-Type` header is sent as `application/octet-stream`. No cookies or cache are kept.
    /// Before `start(options:)` there is no task, and `completion` gets an error of `errorDomain`.
    @objc(requestWithURL:method:headers:body:completion:)
    @discardableResult
    public static func request(
        url: String,
        method: String,
        headers: [String: String]?,
        body: Data?,
        completion: @escaping (CYLCronetResponse?, Error?) -> Void
    ) -> CYLCronetTask? {
        lock.lock()
        let engine = self.engine
        engine?.acquire()
        lock.unlock()
        guard let current = engine else {
            let error = NSError(domain: errorDomain, code: 1,
                                userInfo: [NSLocalizedDescriptionKey: "CYLCronet.start(options:) has not been called"])
            DispatchQueue.global().async { completion(nil, error) }
            return nil
        }
        let exchange = CYLExchange(engine: current, url: url, completion: completion)
        exchange.start(method: method.isEmpty ? "GET" : method, headers: headers ?? [:], body: body)
        return CYLCronetTask(exchange)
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
}
