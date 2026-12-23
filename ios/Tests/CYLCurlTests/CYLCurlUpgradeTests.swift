// Behavior that changed with curl 8.24.0. Needs the servers of scripts/verify-ios/unit.sh.
#if libcurl && !Cronet
import XCTest
@testable import CYLCurl

/// Names under `.hang.test` block until `release`; `healthy.cyl.test` is this machine. Everything else is the system's.
private let hanging = DispatchSemaphore(value: 0)
/// A documentation address (RFC 5737): nothing answers it.
private let nat64Literal = "192.0.2.77"
private typealias GetAddrInfo = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<addrinfo>?,
                                                UnsafeMutablePointer<UnsafeMutablePointer<addrinfo>?>?) -> Int32

/// libcurl is linked statically into this test bundle, so its lookups come here.
@_cdecl("getaddrinfo")
func cylTestGetAddrInfo(_ node: UnsafePointer<CChar>?, _ service: UnsafePointer<CChar>?, _ hints: UnsafePointer<addrinfo>?,
                        _ result: UnsafeMutablePointer<UnsafeMutablePointer<addrinfo>?>?) -> Int32 {
    let system = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -1), "getaddrinfo"), to: GetAddrInfo.self)
    let name = node.map { String(cString: $0) } ?? ""
    if name.hasSuffix(".hang.test") {
        hanging.wait()
        return EAI_FAIL
    }
    if name == "healthy.cyl.test" { return system("127.0.0.1", service, hints, result) }
    // A NAT64 network: only an AF_UNSPEC lookup of the IPv4 literal gives an address that answers (here ::1).
    if name == nat64Literal, hints?.pointee.ai_family == AF_UNSPEC { return system("::1", service, hints, result) }
    return system(node, service, hints, result)
}

private final class ResponseWatcher: NSObject, URLSessionDataDelegate {
    let started: XCTestExpectation, done: XCTestExpectation

    init(started: XCTestExpectation, done: XCTestExpectation) {
        (self.started, self.done) = (started, done)
    }

    func urlSession(_: URLSession, dataTask _: URLSessionDataTask, didReceive _: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        started.fulfill()
        completionHandler(.allow)
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError _: Error?) {
        done.fulfill()
    }
}

final class CYLCurlUpgradeTests: XCTestCase {
    private func session(_ configure: (CYLCurlConfiguration) -> Void) -> URLSession {
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.connectTimeoutInterval = 20
        configuration.cacheEnabled = false
        configure(configuration)
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        return URLSession(configuration: session)
    }

    private func load(_ session: URLSession, _ request: URLRequest, _ done: XCTestExpectation,
                      _ result: @escaping @Sendable (Int, String) -> Void) -> URLSessionDataTask {
        let task = session.dataTask(with: request) { data, response, error in
            result((response as? HTTPURLResponse)?.statusCode ?? (error as NSError?)?.code ?? 0,
                   String(decoding: data ?? Data(), as: UTF8.self))
            done.fulfill()
        }
        task.resume()
        return task
    }

    /// A streamed upload without a length over HTTP/1.1 sends no `Expect: 100-continue`, like NSURLSession.
    func testChunkedUploadSendsNoExpect() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        var request = URLRequest(url: Fixtures.httpbin("post"))
        request.httpMethod = "POST"
        request.httpBodyStream = InputStream(data: Data("chunked-body".utf8))
        let done = expectation(description: "upload")
        nonisolated(unsafe) var answer = (0, "")
        _ = load(session { $0.httpVersion = .HTTP1 }, request, done) { answer = ($0, $1) }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(answer.0, 200)
        XCTAssertTrue(answer.1.contains("chunked-body"), answer.1)
        XCTAssertTrue(answer.1.contains("chunked\""), "not a chunked upload: \(answer.1)")
        XCTAssertFalse(answer.1.contains("100-continue"), answer.1)
    }

    /// A server that takes the TCP connection and never answers the TLS hello. `connected` runs when one has arrived.
    private func silentServer(_ connected: @escaping @Sendable () -> Void) -> (port: UInt16, stop: () -> Void) {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                XCTAssertEqual(bind(listener, $0, length), 0)
                XCTAssertEqual(listen(listener, 8), 0)
                XCTAssertEqual(getsockname(listener, $0, &length), 0)
            }
        }
        DispatchQueue.global().async {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            connected()
            Thread.sleep(forTimeInterval: 8)
            close(client)
        }
        return (UInt16(bigEndian: address.sin_port), { close(listener) })
    }

    /// Cancels the request one second after the silent server was reached, and checks what is reported. The transfer was
    /// enqueued before the server saw it, so its total time is at least that second, however slow the machine is.
    private func cancelAfterOneSecond(_ makeURL: (UInt16) -> URL) {
        nonisolated(unsafe) var task: URLSessionDataTask?
        let server = silentServer { DispatchQueue.global().asyncAfter(deadline: .now() + 1) { task?.cancel() } }
        defer { server.stop() }
        let request = NSMutableURLRequest(url: makeURL(server.port))
        let ended = expectation(description: "transfer ended")
        CYLCurlProtocol.setMetricsObserverBlockFor(request) { _, _, error, _, _, _, _, _, total in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorCancelled)
            XCTAssertGreaterThan(total, 900, "total time of a transfer cancelled after 1 s, in milliseconds")
            ended.fulfill()
        }
        let done = expectation(description: "task")
        task = session { $0.connectTimeoutInterval = 30 }.dataTask(with: request as URLRequest) { _, _, _ in done.fulfill() }
        task?.resume()
        wait(for: [ended], timeout: 20)
        waitForExpectations(timeout: 5)
    }

    /// A cancel during the TLS handshake ends the transfer at once, not at the connect timeout.
    func testCancelWhileConnectingEndsTheTransfer() {
        cancelAfterOneSecond { URL(string: "https://127.0.0.1:\($0)/")! }
    }

    /// The same after a redirect: libcurl has a total time then, but only of the hop that answered.
    func testCancelWhileTheSecondHopConnectsReportsTheWholeTime() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        cancelAfterOneSecond { Fixtures.httpbin("location?code=302&to=https://127.0.0.1:\($0)/") }
    }

    /// curl refuses `curl_multi_setopt` while another thread is inside the multi handle.
    func testMaxConcurrentStreamsIsAppliedWhileATransferRuns() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        // The headers come at once and the body 4 s later: from the headers on, the network thread waits in the multi.
        let started = expectation(description: "headers")
        let done = expectation(description: "slow")
        let watcher = ResponseWatcher(started: started, done: done)
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.cacheEnabled = false
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        let url = Fixtures.httpbin("late-redirect?code=200&to=/&delay=4000")
        URLSession(configuration: session, delegate: watcher, delegateQueue: nil).dataTask(with: url).resume()
        wait(for: [started], timeout: 20)
        Thread.sleep(forTimeInterval: 0.5)
        CYLCurlProtocol.setMaxConcurrentStreamsPerConnection(77)
        // Well before the body ends, so the transfer is still running when it is applied.
        let deadline = Date().addingTimeInterval(2.5)
        while CYLCurlManager.shared?.appliedMaxConcurrentStreams != 77, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertEqual(CYLCurlManager.shared?.appliedMaxConcurrentStreams, 77)
        CYLCurlProtocol.setMaxConcurrentStreamsPerConnection(32)
        wait(for: [done], timeout: 30)
    }

    /// Twelve hanging names are 24 lookups, more than libcurl's default of 20 resolver threads.
    func testHangingLookupsDoNotStopOtherHosts() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        defer { for _ in 0..<24 { hanging.signal() } }
        let client = session { $0.connectTimeoutInterval = 5 }
        for i in 0..<12 {
            _ = load(client, URLRequest(url: URL(string: "http://h\(i).hang.test/")!),
                     expectation(description: "hanging \(i)")) { _, _ in }
        }
        Thread.sleep(forTimeInterval: 1)
        let done = expectation(description: "healthy")
        nonisolated(unsafe) var status = 0
        let port = Fixtures.httpbin.port ?? 8080
        _ = load(client, URLRequest(url: URL(string: "http://healthy.cyl.test:\(port)/")!), done) { code, _ in status = code }
        waitForExpectations(timeout: 30)
        XCTAssertEqual(status, 200)
    }

    /// An IPv4 literal is looked up with AF_UNSPEC too, so that it works on an IPv6-only (NAT64) network.
    func testIPv4LiteralIsLookedUpForNAT64() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        let done = expectation(description: "nat64")
        nonisolated(unsafe) var status = 0
        _ = load(session { $0.connectTimeoutInterval = 10 }, URLRequest(url: URL(string: "http://\(nat64Literal):\(port)/")!),
                 done) { code, _ in status = code }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(status, 200)
    }

    /// The addition of the review: a stored cookie still reaches the https target of a redirect on the same host.
    func testStoredCookieSurvivesARedirectFromHttpToHttps() throws {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil || Fixtures.httpbin.host != "localhost", "needs unit.sh")
        let cookie = HTTPCookie(properties: [.name: "cylsame", .value: "1", .domain: "localhost", .path: "/"])!
        HTTPCookieStorage.shared.setCookie(cookie)
        defer { HTTPCookieStorage.shared.deleteCookie(cookie) }
        var parts = URLComponents(url: Fixtures.httpbin("location"), resolvingAgainstBaseURL: true)!
        parts.queryItems = [URLQueryItem(name: "code", value: "302"),
                            URLQueryItem(name: "to", value: "https://localhost:18443/get-cookie")]
        let done = expectation(description: "redirect")
        nonisolated(unsafe) var answer = (0, "")
        _ = load(session { $0.caFilePath = folder! + "/ca.pem" }, URLRequest(url: parts.url!), done) { answer = ($0, $1) }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(answer.0, 200)
        XCTAssertTrue(answer.1.contains("cylsame=1"), answer.1)
    }
}
#endif
