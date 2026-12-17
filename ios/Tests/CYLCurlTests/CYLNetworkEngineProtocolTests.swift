// [EN] One test or more per row of docs/Network-Engine-Protocols.md, through the wrapper protocols only.
// The tests marked "network" send real requests (example.com, httpbin.org).
// [CN] 按 docs/Network-Engine-Protocols.md 的每一行测试，只经封装层协议调用。标注 network 的测试需要网络。
import XCTest
@testable import CYLNetworkEngine
#if libcurl && !Cronet
import CYLCurl

final class CYLNetworkEngineProtocolTests: XCTestCase {
    let engine: any CYLNetworkEngineProtocol.Type = CYLNetworkEngine.current

    final class Resolver: CYLNetworkDNSResolving, @unchecked Sendable {
        let lock = NSLock()
        var asked: [String] = []
        let answer: [String]?
        init(answer: [String]?) { self.answer = answer }
        func resolve(domain: String) -> [String]? { lock.lock(); asked.append(domain); lock.unlock(); return answer }
    }

    final class Log: @unchecked Sendable {
        let lock = NSLock()
        var items: [String] = []
        func add(_ item: String) { lock.lock(); items.append(item); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return items }
    }

    /// [EN] The network tests reach public hosts; the 2.5 s default connect timeout is too short on a slow link.
    /// [CN] 网络测试访问公网，链路慢时默认 2.5 秒连接超时不够。
    func patientConfiguration() -> any CYLNetworkEngineConfiguration {
        let c = engine.makeConfiguration()
        c.connectTimeoutInterval = 20
        return c
    }

    override func setUp() {
        super.setUp()
        try? engine.configure(patientConfiguration())
    }

    override func tearDown() {
        try? engine.configure(engine.makeConfiguration())
        try? engine.setInterceptEnabled(true)
        try? engine.setBuiltInCookieStorageEnabled(true)
        try? engine.setLogHandler(nil)
        try? engine.setLogLevel(.error)
        super.tearDown()
    }

    func send(_ request: URLRequest, session: URLSession? = nil) -> (Data?, Int, Error?) {
        let done = expectation(description: request.url?.absoluteString ?? "")
        nonisolated(unsafe) var out: (Data?, Int, Error?) = (nil, 0, nil)
        if let session {
            session.dataTask(with: request) { data, response, error in
                out = (data, (response as? HTTPURLResponse)?.statusCode ?? 0, error); done.fulfill()
            }.resume()
        } else {
            engine.data(for: request) { data, status, error in out = (data, status, error); done.fulfill() }
        }
        wait(for: [done], timeout: 45)
        return out
    }

    func testCurrentEngine() {
        XCTAssertEqual(engine.name, "libcurl")
        XCTAssertTrue(engine == CYLCurlEngine.self)
    }

    /// Rows 3, 4, 7, 9, 11, 14-21: every configuration property reaches `CYLCurlConfiguration`.
    func testConfigurationMapping() throws {
        let c = engine.makeConfiguration()
        XCTAssertEqual(c.httpVersion, .http2)
        XCTAssertEqual(c.connectTimeoutInterval, 2.5)
        c.httpVersion = .http1
        c.connectTimeoutInterval = 4
        c.isBuiltInGzipEnabled = false
        c.isBuiltInRedirectionEnabled = false
        c.dnsResolver = Resolver(answer: ["203.0.113.7", "2001:db8::7"])
        c.proxyServer = "socks5://127.0.0.1:1080"
        c.isDisabledWhenUsingSystemProxy = true
        c.caFilePath = "/ca.pem"
        c.publicKeyPinningKeyPath = "/key.pem"
        c.isCertificateValidationEnabled = false
        c.isDomainNameVerificationEnabled = false
        c.domainAllowList = ["a.example"]
        c.domainBlockList = ["b.example"]
        c.urlPathBlockList = ["/x/**"]
        c.isCacheEnabled = false
        let observed = Log()
        c.transactionMetricsObserver = { request, success, _, metrics in
            observed.add("\(request.url?.host ?? "") \(success) \(metrics.remotePort)")
        }

        let curl = CYLCurlEngine.curlConfiguration(from: c)
        XCTAssertEqual(curl.httpVersion, .HTTP1)
        XCTAssertEqual(curl.connectTimeoutInterval, 4)
        XCTAssertFalse(curl.enableBuiltInGzip)
        XCTAssertFalse(curl.enableBuiltInRedirection)
        XCTAssertEqual(curl.dnsResolveHandler?("a.example"), "203.0.113.7,2001:db8::7")
        XCTAssertEqual(curl.proxyServer, "socks5://127.0.0.1:1080")
        XCTAssertTrue(curl.disabledWhenUsingSystemProxy)
        XCTAssertEqual(curl.caFilePath, "/ca.pem")
        XCTAssertEqual(curl.publicKeyPinningKeyPath, "/key.pem")
        XCTAssertFalse(curl.certificateValidationEnabled)
        XCTAssertFalse(curl.domainNameVerificationEnabled)
        XCTAssertEqual(curl.domainWhiteList, ["a.example"])
        XCTAssertEqual(curl.domainBlackList, ["b.example"])
        XCTAssertEqual(curl.urlPathBlackList, ["/x/**"])
        XCTAssertFalse(curl.cacheEnabled)
        let metrics = CYLCurlTransactionMetrics()
        metrics.remotePort = 443
        curl.transactionMetricsObserver?(URLRequest(url: URL(string: "https://a.example")!), true, nil, metrics)
        XCTAssertEqual(observed.all, ["a.example true 443"])

        c.httpVersion = .http3
        c.connectTimeoutInterval = nil
        c.dnsResolver = Resolver(answer: [])
        let other = CYLCurlEngine.curlConfiguration(from: c)
        XCTAssertEqual(other.httpVersion, .HTTP3)
        XCTAssertEqual(other.connectTimeoutInterval, 2.5, "nil keeps the engine default")
        XCTAssertNil(other.dnsResolveHandler?("a.example"), "an empty answer falls back to the system DNS")
    }

    /// Row 1.
    func testInstall() throws {
        let s = URLSessionConfiguration.ephemeral
        try engine.install(into: s, configuration: patientConfiguration())
        XCTAssertTrue(s.protocolClasses?.first == CYLCurlProtocol.self)
        XCTAssertNotNil(s.httpAdditionalHeaders?["X-CYLCurl-Config-ID"])
    }

    /// Rows 5, 6.
    func testInterceptSwitches() throws {
        XCTAssertTrue(engine.isInterceptEnabled)
        try engine.setInterceptEnabled(false)
        XCTAssertFalse(engine.isInterceptEnabled)
        try engine.setInterceptEnabled(true)
        XCTAssertTrue(engine.isInterceptEnabled)

        let request = NSMutableURLRequest(url: URL(string: "https://example.com")!)
        XCTAssertTrue(engine.isInterceptEnabled(for: request as URLRequest))
        try engine.setInterceptEnabled(false, for: request)
        XCTAssertFalse(engine.isInterceptEnabled(for: request as URLRequest))
    }

    /// Row 12.
    func testLogLevel() throws {
        for level in [CYLNetworkLogLevel.off, .error, .info, .debug] {
            try engine.setLogLevel(level)
            XCTAssertEqual(engine.logLevel, level)
        }
    }

    /// Rows 2, 11 (network): `URLSession.shared` goes through the engine with the configured metrics observer.
    func testSharedSessionAndMetrics() throws {
        let c = patientConfiguration()
        let observed = Log()
        c.transactionMetricsObserver = { request, success, _, metrics in
            observed.add("\(request.url?.host ?? "") \(success) \(metrics.networkProtocolName ?? "")")
        }
        try engine.configure(c)
        try engine.registerSharedSession()
        defer { engine.unregisterSharedSession() }
        XCTAssertEqual(send(URLRequest(url: URL(string: "https://example.com")!), session: .shared).1, 200)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(observed.all.contains { $0.hasPrefix("example.com true") }, "\(observed.all)")
    }

    /// Row 3 (network): `data(for:)` asks the configured resolver.
    func testDNSResolver() throws {
        let resolver = Resolver(answer: nil)
        let c = patientConfiguration()
        c.dnsResolver = resolver
        try engine.configure(c)
        XCTAssertEqual(send(URLRequest(url: URL(string: "https://example.com")!)).1, 200)
        resolver.lock.lock(); defer { resolver.lock.unlock() }
        XCTAssertEqual(resolver.asked, ["example.com"])
    }

    /// Row 8 (network): with built-in cookie storage off, a `Set-Cookie` is not stored.
    func testBuiltInCookieStorage() throws {
        let url = URL(string: "https://httpbin.org")!
        let name = "cylnocookie"
        func stored() -> Bool { HTTPCookieStorage.shared.cookies(for: url)?.contains { $0.name == name } ?? false }
        HTTPCookieStorage.shared.cookies(for: url)?.filter { $0.name == name }.forEach(HTTPCookieStorage.shared.deleteCookie)

        try engine.setBuiltInCookieStorageEnabled(false)
        XCTAssertFalse(engine.isBuiltInCookieStorageEnabled)
        _ = send(URLRequest(url: URL(string: "https://httpbin.org/cookies/set/\(name)/v")!))
        XCTAssertFalse(stored())

        try engine.setBuiltInCookieStorageEnabled(true)
        XCTAssertTrue(engine.isBuiltInCookieStorageEnabled)
        _ = send(URLRequest(url: URL(string: "https://httpbin.org/cookies/set/\(name)/v")!))
        XCTAssertTrue(stored())
        HTTPCookieStorage.shared.cookies(for: url)?.filter { $0.name == name }.forEach(HTTPCookieStorage.shared.deleteCookie)
    }

    /// Row 10 (network).
    func testUploadProgress() throws {
        let s = URLSessionConfiguration.ephemeral
        try engine.install(into: s, configuration: patientConfiguration())
        let request = NSMutableURLRequest(url: URL(string: "https://httpbin.org/post")!)
        request.httpMethod = "POST"
        request.httpBody = Data(repeating: 65, count: 100_000)
        nonisolated(unsafe) var progress: (Int64, Int64) = (0, 0)
        try engine.setUploadProgress({ _, _, total, expected in progress = (total, expected) }, for: request)
        XCTAssertEqual(send(request as URLRequest, session: URLSession(configuration: s)).1, 200)
        XCTAssertEqual(progress.0, 100_000)
    }

    /// Row 13 (network): the handler gets the component of each line.
    func testLogHandler() throws {
        let log = Log()
        try engine.setLogLevel(.debug)
        try engine.setLogHandler { level, component, _ in log.add("\(level.rawValue) \(component)") }
        XCTAssertEqual(send(URLRequest(url: URL(string: "https://example.com")!)).1, 200)
        XCTAssertTrue(log.all.contains { $0.contains("EC-") }, "\(log.all.prefix(5))")
    }
}
#endif

#if Cronet
/// The Cronet engine refuses what it cannot do (no network needed).
final class CYLCronetEngineProtocolTests: XCTestCase {
    final class Resolver: CYLNetworkDNSResolving {
        func resolve(domain: String) -> [String]? { ["203.0.113.7", "2001:db8::7"] }
    }

    func testDefaultsAreSupported() {
        XCTAssertEqual(CYLNetworkEngine.name, "Cronet")
        XCTAssertEqual(CYLCronetEngine.unsupportedFeatures(of: CYLCronetEngine.makeConfiguration()), [])
    }

    func testUnsupportedConfiguration() {
        let c = CYLCronetEngine.makeConfiguration()
        c.isBuiltInGzipEnabled = false
        c.caFilePath = "/ca.pem"
        XCTAssertThrowsError(try CYLCronetEngine.configure(c)) { error in
            XCTAssertEqual(error as? CYLNetworkEngineError,
                           .unsupported(engine: "Cronet", features: ["isBuiltInGzipEnabled", "caFilePath"]))
        }
    }

    func testUnsupportedRequirements() {
        let request = NSMutableURLRequest(url: URL(string: "https://example.com")!)
        XCTAssertThrowsError(try CYLCronetEngine.install(into: .ephemeral, configuration: CYLCronetEngine.makeConfiguration()))
        XCTAssertThrowsError(try CYLCronetEngine.registerSharedSession())
        XCTAssertThrowsError(try CYLCronetEngine.setInterceptEnabled(false))
        XCTAssertThrowsError(try CYLCronetEngine.setInterceptEnabled(false, for: request))
        XCTAssertThrowsError(try CYLCronetEngine.setBuiltInCookieStorageEnabled(false))
        XCTAssertNoThrow(try CYLCronetEngine.setBuiltInCookieStorageEnabled(true))
        XCTAssertThrowsError(try CYLCronetEngine.setUploadProgress({ _, _, _, _ in }, for: request))
        XCTAssertThrowsError(try CYLCronetEngine.setLogLevel(.debug))
        XCTAssertThrowsError(try CYLCronetEngine.setLogHandler { _, _, _ in })
    }

    func testResolverBecomesResolveHeader() {
        XCTAssertEqual(CYLCronetEngine.resolveHeader(for: URL(string: "https://a.example/x"), resolver: Resolver()),
                       "a.example:443:203.0.113.7,a.example:443:[2001:db8::7]")
        XCTAssertEqual(CYLCronetEngine.resolveHeader(for: URL(string: "http://a.example:8080"), resolver: Resolver()),
                       "a.example:8080:203.0.113.7,a.example:8080:[2001:db8::7]")
        XCTAssertNil(CYLCronetEngine.resolveHeader(for: URL(string: "https://a.example"), resolver: nil))
    }
}
#endif
