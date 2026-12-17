// libcurl engine only; skipped when the package is built with the Cronet trait.
#if libcurl && !Cronet
import XCTest
import CYLNetworkEngine
import CYLCurl
final class Box: @unchecked Sendable { var value: (Data?, Int, Error?) = (nil, 0, nil) }
final class CYLCurlTests: XCTestCase {
    /// [EN] Public hosts on a slow link need more than the 2.5 s default. / [CN] 链路慢时默认 2.5 秒连接超时不够。
    static func patient() -> CYLCurlConfiguration {
        let configuration = CYLCurlConfiguration.default()
        configuration.connectTimeoutInterval = 20
        return configuration
    }
    override func setUp() {
        super.setUp()
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.connectTimeoutInterval = 20
        try? CYLNetworkEngine.current.configure(configuration)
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
    func req(_ s: String) -> URLRequest { URLRequest(url: URL(string: s)!) }
    func body(_ d: Data?) -> String { String(decoding: d ?? Data(), as: UTF8.self) }

    func testGet() {
        XCTAssertEqual(CYLNetworkEngine.name, "libcurl")
        XCTAssertEqual(send(req("https://example.com"), tag: "get").1, 200)
    }
    func testPost() {
        for explicitLength in [false, true] {
            var r = req("https://httpbin.org/post")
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
            var r = req("https://httpbin.org/\(m.lowercased())")
            r.httpMethod = m
            r.httpBody = Data("body-\(m)".utf8)
            r.setValue("\(r.httpBody!.count)", forHTTPHeaderField: "Content-Length")
            let o = send(r, tag: m)
            XCTAssertEqual(o.1, 200)
            XCTAssertTrue(body(o.0).contains("body-\(m)"))
        }
    }
    func testRedirect() {
        let o = send(req("https://httpbin.org/redirect-to?url=https%3A%2F%2Fexample.com%2F&status_code=302"), tag: "redirect")
        XCTAssertEqual(o.1, 200)
        XCTAssertTrue(body(o.0).contains("Example Domain"))
    }
    func testNoRedirect() {
        let configuration = Self.patient()
        configuration.enableBuiltInRedirection = false
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: configuration)
        let done = expectation(description: "noredirect")
        URLSession(configuration: s).dataTask(with: URL(string: "https://httpbin.org/redirect-to?url=https%3A%2F%2Fexample.com%2F&status_code=302")!) { data, response, error in
            print("RESULT noredirect status=\((response as? HTTPURLResponse)?.statusCode ?? 0) url=\(response?.url?.host ?? "-") error=\(String(describing: error))")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
    }
    func testHeadersGzipCookie() {
        var r = req("https://httpbin.org/gzip")
        let o = send(r, tag: "gzip")
        XCTAssertTrue(body(o.0).contains("\"gzipped\": true"))
        _ = send(req("https://httpbin.org/cookies/set/cylk/cylv"), tag: "setcookie")
        let c = send(req("https://httpbin.org/cookies"), tag: "cookies")
        XCTAssertTrue(body(c.0).contains("cylv"))
        r = req("https://httpbin.org/headers")
        r.setValue("", forHTTPHeaderField: "X-Empty")
        let h = send(r, tag: "headers")
        print("RESULT headers-echo \(body(h.0).replacingOccurrences(of: "\n", with: " "))")
    }
    func testCacheAndMetrics() {
        URLCache.shared.removeAllCachedResponses()
        let lock = NSLock()
        var seen: [String] = []
        CYLCurlProtocol.setGlobalTransactionMetricsObserverBlock { request, success, _, m in
            guard request.url?.path.hasPrefix("/cache") == true else { return }
            lock.lock(); seen.append("success=\(success) proto=\(m.networkProtocolName ?? "nil") sent=\(m.requestHeaderBytesSent > 0) status=\((m.response as? HTTPURLResponse)?.statusCode ?? 0)"); lock.unlock()
        }
        defer { CYLCurlProtocol.setGlobalTransactionMetricsObserverBlock(nil) }
        for url in ["https://httpbin.org/cache/60", "https://httpbin.org/cache"] {
            for i in 0..<2 {
                XCTAssertEqual(send(req(url), tag: "cache \(url) #\(i)").1, 200)
                Thread.sleep(forTimeInterval: 1)
            }
        }
        lock.lock(); defer { lock.unlock() }
        seen.forEach { print("RESULT metrics \($0)") }
    }
    func testErrorsAndTimeout() {
        _ = send(req("https://nonexistent.invalid/"), tag: "dns")
        _ = send(req("https://expired.badssl.com/"), tag: "badssl")
        var r = req("https://httpbin.org/delay/8"); r.timeoutInterval = 2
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
        let request = NSMutableURLRequest(url: URL(string: "https://httpbin.org/post")!)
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
        final class Bad: NSObject, CYLCurlProtocolDNSResolver { static func resolveDomain(_ domain: String) -> String? { "127.0.0.1" } }
        let configuration = Self.patient()
        configuration.dnsResolver = Bad.self
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: configuration)
        let done = expectation(description: "pin")
        URLSession(configuration: s).dataTask(with: URL(string: "https://www.iana.org/")!) { _, response, error in
            print("RESULT pinned status=\((response as? HTTPURLResponse)?.statusCode ?? 0) code=\((error as NSError?)?.code ?? 0)")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
    }
    func testCancel() {
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: Self.patient())
        let done = expectation(description: "cancel")
        let task = URLSession(configuration: s).dataTask(with: URL(string: "https://httpbin.org/delay/8")!) { _, _, error in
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
