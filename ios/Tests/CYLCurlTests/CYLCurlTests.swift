// libcurl engine only; skipped when the package is built with the Cronet trait.
#if libcurl && !Cronet
import XCTest
import CYLNetworkEngine
import CYLCurl
final class Box: @unchecked Sendable { var value: (Data?, Int, Error?) = (nil, 0, nil) }
final class CYLCurlTests: XCTestCase {
    /// [EN] Public hosts on a slow link need more than the 2.5 s default. / [CN] 链路慢时默认 2.5 秒连接超时不够。
    static func patient() -> CYLCurlConfiguration {
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.connectTimeoutInterval = 20
        return configuration
    }
    // [EN] A failed configure fails the test; tearDown restores the shared engine for the classes that run later.
    // [CN] configure 失败即测试失败；tearDown 恢复共享引擎，不影响之后的测试类。
    override func setUpWithError() throws {
        try super.setUpWithError()
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.connectTimeoutInterval = 20
        try CYLNetworkEngine.current.configure(configuration)
    }

    override func tearDownWithError() throws {
        try CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration())
        try super.tearDownWithError()
    }
    func send(_ request: URLRequest, tag: String) -> (Data?, Int, Error?) {
        let done = expectation(description: tag)
        let box = Box()
        CYLNetworkEngine.data(for: request) { data, status, error in
            box.value = (data, status, error); done.fulfill()
        }
        wait(for: [done], timeout: 45)
        let out = box.value
        print("RESULT \(tag) status=\(out.1) bytes=\(out.0?.count ?? 0) error=\((out.2 as NSError?).map { "\($0.domain)/\($0.code)" } ?? "nil")")
        return out
    }
    func req(_ url: URL) -> URLRequest { URLRequest(url: url) }
    /// Answers 302 to the example host.
    var redirecting: URL {
        var parts = URLComponents(url: Fixtures.httpbin("redirect-to"), resolvingAgainstBaseURL: true)!
        parts.queryItems = [URLQueryItem(name: "url", value: Fixtures.example.absoluteString),
                            URLQueryItem(name: "status_code", value: "302")]
        return parts.url!
    }
    func body(_ d: Data?) -> String { String(decoding: d ?? Data(), as: UTF8.self) }

    func testGet() {
        XCTAssertEqual(CYLNetworkEngine.name, "libcurl")
        XCTAssertEqual(send(req(Fixtures.example), tag: "get").1, 200)
    }
    func testPost() {
        for explicitLength in [false, true] {
            var r = req(Fixtures.httpbin("post"))
            r.httpMethod = "POST"
            r.setValue("text/plain", forHTTPHeaderField: "Content-Type")
            r.httpBody = Data("hello-cylcurl-body".utf8)
            if explicitLength { r.setValue("18", forHTTPHeaderField: "Content-Length") }
            let o = send(r, tag: "post length=\(explicitLength)")
            print("RESULT post-echo \(body(o.0).replacingOccurrences(of: "\n", with: " "))")
            XCTAssertEqual(o.1, 200)
            XCTAssertTrue(body(o.0).contains("hello-cylcurl-body"))
        }
    }
    func testPutPatchDelete() {
        for m in ["PUT", "PATCH", "DELETE"] {
            var r = req(Fixtures.httpbin(m.lowercased()))
            r.httpMethod = m
            r.httpBody = Data("body-\(m)".utf8)
            r.setValue("\(r.httpBody!.count)", forHTTPHeaderField: "Content-Length")
            let o = send(r, tag: m)
            XCTAssertEqual(o.1, 200)
            XCTAssertTrue(body(o.0).contains("body-\(m)"))
        }
    }
    func testRedirect() {
        let o = send(req(redirecting), tag: "redirect")
        XCTAssertEqual(o.1, 200)
        XCTAssertTrue(body(o.0).contains("Example Domain"))
    }
    func testNoRedirect() {
        let configuration = Self.patient()
        configuration.enableBuiltInRedirection = false
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: configuration)
        let done = expectation(description: "noredirect")
        URLSession(configuration: s).dataTask(with: redirecting) { data, response, error in
            print("RESULT noredirect status=\((response as? HTTPURLResponse)?.statusCode ?? 0) url=\(response?.url?.host ?? "-") error=\(String(describing: error))")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
    }
    func testHeadersGzipCookie() {
        var r = req(Fixtures.httpbin("gzip"))
        let o = send(r, tag: "gzip")
        XCTAssertTrue(body(o.0).contains("\"gzipped\": true"))
        _ = send(req(Fixtures.httpbin("cookies/set/cylk/cylv")), tag: "setcookie")
        let c = send(req(Fixtures.httpbin("cookies")), tag: "cookies")
        XCTAssertTrue(body(c.0).contains("cylv"))
        r = req(Fixtures.httpbin("headers"))
        r.setValue("", forHTTPHeaderField: "X-Empty")
        let h = send(r, tag: "headers")
        print("RESULT headers-echo \(body(h.0).replacingOccurrences(of: "\n", with: " "))")
    }
    func testCacheAndMetrics() {
        URLCache.shared.removeAllCachedResponses()
        let lock = NSLock()
        var seen: [String] = []
        CYLCurlProtocol.setGlobalTransactionMetricsObserverBlock { request, success, _, m in
            guard request.url?.lastPathComponent == "60" || request.url?.lastPathComponent == "cache" else { return }
            lock.lock(); seen.append("success=\(success) proto=\(m.networkProtocolName ?? "nil") sent=\(m.requestHeaderBytesSent > 0) status=\((m.response as? HTTPURLResponse)?.statusCode ?? 0)"); lock.unlock()
        }
        defer { CYLCurlProtocol.setGlobalTransactionMetricsObserverBlock(nil) }
        for url in [Fixtures.httpbin("cache/60"), Fixtures.httpbin("cache")] {
            for i in 0..<2 {
                XCTAssertEqual(send(req(url), tag: "cache \(url) #\(i)").1, 200)
                Thread.sleep(forTimeInterval: 1)
            }
        }
        lock.lock(); defer { lock.unlock() }
        seen.forEach { print("RESULT metrics \($0)") }
    }
    func testErrorsAndTimeout() {
        _ = send(req(Fixtures.unresolvable), tag: "dns")
        _ = send(req(Fixtures.expiredCertificate), tag: "badssl")
        var r = req(Fixtures.httpbin("delay/8")); r.timeoutInterval = 2
        _ = send(r, tag: "timeout")
    }
    final class Resolver: NSObject, CYLCurlProtocolDNSResolver {
        nonisolated(unsafe) static var asked: [String] = []
        static func resolveDomain(_ domain: String) -> String? { asked.append(domain); return nil }
    }
    func testPerRequestPropertiesResolverLogging() {
        let lock = NSLock(); nonisolated(unsafe) var logs: [String] = []
        CYLCurlProtocol.setLogLevel(.debug)
        CYLCurlProtocol.setLogHandler { _, component, message in lock.lock(); logs.append("\(component) \(message)"); lock.unlock() }
        defer { CYLCurlProtocol.setLogHandler(nil); CYLCurlProtocol.setLogLevel(.error) }
        let configuration = Self.patient()
        configuration.dnsResolver = Resolver.self
        nonisolated(unsafe) var observed = 0
        configuration.transactionMetricsObserver = { _, _, _, m in observed += 1; print("RESULT inst-metrics dns=\(m.usedCustomDNSResolverResult) body=\(m.requestBodyBytesSent)") }
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: configuration)
        let request = NSMutableURLRequest(url: Fixtures.httpbin("post"))
        request.httpMethod = "POST"
        request.httpBody = Data(repeating: 65, count: 100_000)
        nonisolated(unsafe) var progress: (Int64, Int64) = (0, 0)
        CYLCurlProtocol.setUploadProgressUpdateBlockFor(request) { _, _, total, expected in progress = (total, expected) }
        CYLCurlProtocol.setConnectTimeoutIntervalFor(request, connectTimeoutInterval: 7)
        let done = expectation(description: "props")
        URLSession(configuration: s).dataTask(with: request as URLRequest) { data, response, error in
            print("RESULT props status=\((response as? HTTPURLResponse)?.statusCode ?? 0) bytes=\(data?.count ?? 0) error=\(String(describing: error))")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
        Thread.sleep(forTimeInterval: 1)
        lock.lock(); defer { lock.unlock() }
        print("RESULT progress=\(progress) asked=\(Resolver.asked) observed=\(observed)")
        for needle in ["per-request connect timeout: 7.0", "DNS resolver returned nil", "HEADER_OUT: POST /post", "Using configuration", "Received response: 200"] {
            print("RESULT log '\(needle)' \(logs.contains { $0.contains(needle) })")
        }
    }
    func testResolverPinsAddress() {
        final class Bad: NSObject, CYLCurlProtocolDNSResolver { static func resolveDomain(_: String) -> String? { "127.0.0.1" } }
        let configuration = Self.patient()
        configuration.dnsResolver = Bad.self
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: configuration)
        let done = expectation(description: "pin")
        URLSession(configuration: s).dataTask(with: Fixtures.pinnable) { _, response, error in
            print("RESULT pinned status=\((response as? HTTPURLResponse)?.statusCode ?? 0) code=\((error as NSError?)?.code ?? 0)")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
    }
    func testCancel() {
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: Self.patient())
        let done = expectation(description: "cancel")
        let task = URLSession(configuration: s).dataTask(with: Fixtures.httpbin("delay/8")) { _, _, error in
            print("RESULT cancel code=\((error as NSError?)?.code ?? 0)")
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorCancelled)
            done.fulfill()
        }
        task.resume()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { task.cancel() }
        wait(for: [done], timeout: 20)
    }
}
#endif
