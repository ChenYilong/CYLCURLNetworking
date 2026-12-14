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
    /// The running engine was started by a request, with default options: `start(options:)` may still replace it.
    private static var startedByDefault = false
    /// Engines of requests that carry their own mapping, by their rules; the last one is the most recently used.
    private static var overrides: [(rules: String, engine: CYLEngine)] = []
    private static let overrideLimit = 8

    /// Starts Cronet. Call once, before any request. Later calls do nothing.
    @objc(startWithOptions:)
    public static func start(options: CYLCronetOptions) {
        lock.lock()
        defer { lock.unlock() }
        guard engine == nil || startedByDefault else { return }
        guard let new = CYLEngine(options: options, rules: hostResolverRules(for: options.hostMappings)) else { return }
        self.options = options
        startedByDefault = false
        replaceEngine(with: new)
    }

    /// Replaces the host-to-IP mapping (for example when HTTPDNS answers). Ignored before `start(options:)` and for
    /// an invalid mapping.
    @objc(setHostMappings:)
    public static func setHostMappings(_ hostMappings: [String: String]) {
        guard let rules = hostResolverRules(for: hostMappings) else { return }
        lock.lock()
        defer { lock.unlock() }
        guard engine != nil, let new = CYLEngine(options: options, rules: rules) else { return }
        self.options.hostMappings = hostMappings
        replaceEngine(with: new)
    }

    /// The version of the running engine, or an empty string before `start(options:)`.
    @objc public static var engineVersion: String {
        lock.lock()
        defer { lock.unlock() }
        return engine?.version ?? ""
    }

    /// Sends one request through Cronet. Redirects are followed. `completion` runs on a background queue. A body
    /// without a `Content-Type` header is sent as `application/octet-stream`. No cookies or cache are kept.
    /// The headers `resolve` and `connectTo` map this request only (see `CYLSNI`) and are not sent.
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
        var head: CYLHead?
        var received = Data()
        let done = { (response: CYLCronetResponse?, error: Error?) in
            DispatchQueue.global().async { completion(response, error) }
        }
        let events = CYLExchangeEvents(
            redirect: { _, _ in true },
            response: { head = $0 },
            data: { received.append($0) },
            finish: { error in
                if let error = error {
                    done(nil, error)
                } else if let head = head {
                    done(CYLCronetResponse(url: head.url, status: head.status, headers: head.headers, body: received), nil)
                }
            })
        do {
            let exchange = try makeExchange(url: url, headers: headers ?? [:], idleTimeout: 60, needsStart: true,
                                            events: events)
            exchange.exchange.start(method: method.isEmpty ? "GET" : method, headers: exchange.headers, body: body)
            return CYLCronetTask(exchange.exchange)
        } catch {
            done(nil, error)
            return nil
        }
    }

    /// The exchange for a request and the headers to send with it, on the engine its `resolve` / `connectTo` ask for.
    /// With `needsStart`, a Cronet that only `stream` started counts as not started, as `request` documents.
    static func makeExchange(url: String, headers: [String: String], idleTimeout: TimeInterval,
                             needsStart: Bool = false, events: CYLExchangeEvents) throws -> (exchange: CYLExchange, headers: [String: String]) {
        let (sent, rules) = try CYLSNI.extract(from: headers)
        lock.lock()
        defer { lock.unlock() }
        guard let base = engine, !(needsStart && startedByDefault) else {
            throw NSError(domain: errorDomain, code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "CYLCronet.start(options:) has not been called"])
        }
        let chosen = rules.isEmpty ? base : try override(rules)
        chosen.acquire()
        return (CYLExchange(engine: chosen, url: url, idleTimeout: idleTimeout, events: events), sent)
    }

    /// The engine whose rules are the request's own, then the global ones: the first matching rule wins. Locked.
    private static func override(_ rules: [String]) throws -> CYLEngine {
        let global = hostResolverRules(for: options.hostMappings) ?? ""
        let all = (rules + [global]).filter { !$0.isEmpty }.joined(separator: ", ")
        if let index = overrides.firstIndex(where: { $0.rules == all }) {
            let found = overrides.remove(at: index)
            overrides.append(found)
            return found.engine
        }
        guard let new = CYLEngine(options: options, rules: all) else {
            throw NSError(domain: errorDomain, code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Cronet did not start with these mapping rules"])
        }
        overrides.append((all, new))
        if overrides.count > overrideLimit { overrides.removeFirst().engine.retire() }
        return new
    }

    /// Retires the engines in use, so that new requests go to `new`. Locked.
    private static func replaceEngine(with new: CYLEngine) {
        engine?.retire()
        engine = new
        overrides.forEach { $0.engine.retire() }
        overrides = []
    }

    /// One streaming request, for the CYLCURLNetworking module. Starts Cronet with default options if needed.
    /// Events arrive on Cronet's callback queue. `resolve` / `connectTo` headers are applied and removed.
    @_spi(CYLCURLNetworking)
    public static func stream(url: String, method: String, headers: [String: String], body: Data?,
                              idleTimeout: TimeInterval, events: CYLExchangeEvents) throws -> CYLCronetTask {
        lock.lock()
        if engine == nil, let new = CYLEngine(options: options, rules: nil) {
            engine = new
            startedByDefault = true
        }
        lock.unlock()
        let made = try makeExchange(url: url, headers: headers, idleTimeout: idleTimeout, events: events)
        made.exchange.start(method: method, headers: made.headers, body: body)
        return CYLCronetTask(made.exchange)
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
