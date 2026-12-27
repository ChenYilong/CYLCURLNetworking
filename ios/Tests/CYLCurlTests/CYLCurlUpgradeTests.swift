// Behavior that changed with curl 8.24.0. Needs the servers of scripts/verify-ios/unit.sh.
#if libcurl && !Cronet
import CYLCurlShim
import CYLNetworkEngine
import XCTest
@_spi(CYLCURLNetworking) @testable import CYLCurl
@_spi(CYLCURLNetworking) import CYLNetworkEngine

/// Names under `.hang.test` block until `release`; `healthy.cyl.test` is this machine. Everything else is the system's.
private let hanging = DispatchSemaphore(value: 0)
/// `cancel.hang.test` has its own gate, and says when a lookup is in it.
private let cancelGate = DispatchSemaphore(value: 0)
private let cancelLock = NSLock()
nonisolated(unsafe) private var cancelLookups = 0
nonisolated(unsafe) private var cancelLookupEntered: (@Sendable () -> Void)?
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
    if name == "cancel.hang.test" {
        cancelLock.lock()
        cancelLookups += 1
        let entered = cancelLookupEntered
        cancelLock.unlock()
        entered?()
        cancelGate.wait()
        return EAI_FAIL
    }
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

private final class Collector: NSObject, URLSessionDataDelegate {
    let done: XCTestExpectation
    nonisolated(unsafe) var body = Data()
    nonisolated(unsafe) var error: Error?

    init(_ done: XCTestExpectation) { self.done = done }

    func urlSession(_: URLSession, dataTask _: URLSessionDataTask, didReceive data: Data) { body.append(data) }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: Error?) {
        self.error = error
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

    // MARK: Cache, redirects, headers, logging

    /// The status and body of each request in turn, through one caching session.
    private func get(_ client: URLSession, _ path: String, _ headers: [String: String] = [:], method: String = "GET") -> (Int, String) {
        var request = URLRequest(url: Fixtures.httpbin(path))
        request.httpMethod = method
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return answer(client, request)
    }

    func testARedirectTargetsNotModifiedIsNotTheFirstURLsAnswer() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.cacheEnabled = true }
        let path = "move-after?id=\(UUID().uuidString)"
        XCTAssertEqual(get(client, path).1, "old body")
        let second = get(client, path)
        XCTAssertEqual(second.0, 200)
        XCTAssertEqual(second.1, "target body", "the 304 of the target gave the first URL's old body")
    }

    /// The same when the target cannot be read, so it cannot be asked again.
    func testARedirectTargetThatCannotBeReadDoesNotGiveTheFirstURLsAnswer() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.cacheEnabled = true }
        let path = "move-after?id=\(UUID().uuidString)"
        XCTAssertEqual(get(client, path).1, "old body")
        let parser = CYLCurlProtocol.parseURL
        CYLCurlProtocol.parseURL = { $0.contains("only-304") ? nil : URL(string: $0) }
        defer { CYLCurlProtocol.parseURL = parser }
        let second = get(client, path)
        XCTAssertEqual(second.0, NSURLErrorBadServerResponse, "body \(second.1)")
    }

    /// A request whose configuration was removed must not run with the default one.
    func testARequestOfARemovedConfigurationIsCancelled() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let before = CYLCurlProtocol.defaultConfiguration()
        let changed = CYLCurlConfiguration.defaultConfiguration()
        nonisolated(unsafe) var asked = false
        nonisolated(unsafe) var reported = false
        changed.dnsResolveHandler = { _ in asked = true; return nil }
        changed.transactionMetricsObserver = { _, _, _, _ in reported = true }
        CYLCurlProtocol.setDefaultConfiguration(changed)
        defer { CYLCurlProtocol.setDefaultConfiguration(before) }
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: CYLCurlConfiguration.defaultConfiguration())
        let id = try XCTUnwrap(session.httpAdditionalHeaders?["X-CYLCurl-Config-ID"] as? String)
        CYLCurlConfigurationManager.shared.removeConfiguration(forID: id)
        XCTAssertEqual(answer(URLSession(configuration: session), URLRequest(url: Fixtures.httpbin("/"))).status, NSURLErrorCancelled)
        XCTAssertFalse(asked, "the resolver of the default configuration was asked")
        XCTAssertFalse(reported, "the observer of the default configuration was told")
    }

    /// An app that sends the observed request once more must not leave CYLCurl, or its pins would not apply.
    func testTheObservedRequestGoesThroughCYLCurlAgain() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let observed = NSMutableArray()
        let lock = NSLock()
        let client = session {
            $0.transactionMetricsObserver = { request, _, _, metrics in
                lock.withLock { observed.add(metrics.request ?? request); observed.add(request) }
            }
        }
        XCTAssertEqual(answer(client, URLRequest(url: Fixtures.httpbin("/"))).status, 200)
        let first = lock.withLock { observed.compactMap { $0 as? URLRequest } }
        XCTAssertEqual(first.count, 2)
        for (round, request) in first.enumerated() {
            XCTAssertEqual(answer(client, request).status, 200)
            XCTAssertEqual(lock.withLock { observed.count }, 2 * (round + 2), "not sent by CYLCurl")
        }
    }

    /// The proxy settings are read on a queue of their own: a log handler must not run on it.
    func testTheProxyLogLineLeavesTheSettingsReadable() {
        let readable = expectation(description: "settings read")
        nonisolated(unsafe) var seen = false
        let lock = NSLock()
        CYLCurlProtocol.setLogLevel(.info)
        CYLCurlProtocol.setLogHandler { _, _, message in
            guard message == "Try to update proxy config.", lock.withLock({ () -> Bool in defer { seen = true }; return !seen }) else { return }
            let done = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                _ = CYLCurlProxySetting.proxyServer(for: URL(string: "http://localhost/"))
                done.signal()
            }
            XCTAssertEqual(done.wait(timeout: .now() + 3), .success, "the handler runs on the queue of the settings")
            readable.fulfill()
        }
        defer {
            CYLCurlProtocol.setLogHandler(nil)
            CYLCurlProtocol.setLogLevel(.error)
        }
        CYLCurlProxySetting.setManualProxyServer(nil)
        wait(for: [readable], timeout: 10)
    }

    /// The entry changes after its validators left and before the 304 arrives: the log line of the sent header is between
    /// the two. (A configuration with a DNS resolver does not use the cache, so the resolver cannot stand there.)
    func testANotModifiedIsAnsweredByTheEntryWhoseValidatorsWereSent() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        defer {
            CYLCurlProtocol.setLogHandler(nil)
            CYLCurlProtocol.setLogLevel(.error)
        }
        CYLCurlProtocol.setLogLevel(.debug)
        for replaced in [true, false] {
            let url = Fixtures.httpbin("reval-lower?id=\(UUID().uuidString)")
            let stored = { URLCache.shared.cachedResponse(for: URLRequest(url: url)).map { String(decoding: $0.data, as: UTF8.self) } }
            // `URLCache` applies a change later: the test goes on only once it can be read.
            @Sendable func wait(until wanted: String?) {
                for _ in 0..<500 where stored() != wanted { Thread.sleep(forTimeInterval: 0.01) }
                XCTAssertEqual(stored(), wanted)
            }
            let changed = NSMutableArray()  // written on the network thread, read here
            let lock = NSLock()
            let client = session { $0.cacheEnabled = true }
            XCTAssertEqual(answer(client, URLRequest(url: url)).body, "body")
            wait(until: "body")
            CYLCurlProtocol.setLogHandler { _, _, message in
                guard message.hasPrefix("HEADER_OUT"), message.contains("If-None-Match"),
                      lock.withLock({ () -> Bool in defer { changed.add(1) }; return changed.count == 0 }) else { return }
                // Another HTTP answer, or an entry that is none at all (`URLCache` does not show a removal in time).
                let other: URLResponse? = replaced
                    ? HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                      headerFields: ["ETag": "\"v2\"", "Cache-Control": "max-age=600"])
                    : URLResponse(url: url, mimeType: nil, expectedContentLength: 5, textEncodingName: nil)
                guard let other else { return }
                URLCache.shared.storeCachedResponse(CachedURLResponse(response: other, data: Data("newer".utf8)),
                                                    for: URLRequest(url: url))
                wait(until: "newer")
            }
            let second = answer(client, URLRequest(url: url))
            XCTAssertGreaterThan(lock.withLock { changed.count }, 0, "no validator was sent")
            XCTAssertEqual(second.status, 200, "replaced: \(replaced)")
            XCTAssertEqual(second.body, "body", "replaced: \(replaced)")
            XCTAssertEqual(stored(), "newer", "the stored entry was written over")
        }
    }

    func testAValidatorOfTheAppGetsItsOwnAnswer() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.cacheEnabled = true }
        let path = "language?id=\(UUID().uuidString)"
        XCTAssertEqual(get(client, path, ["Accept-Language": "en"]).1, "hello")
        let french = get(client, path, ["Accept-Language": "fr", "If-None-Match": "\"fr\""])
        XCTAssertEqual(french.0, 304, "the English entry answered for French: \(french.1)")
        XCTAssertEqual(french.1, "")
        let head = get(client, path, ["Accept-Language": "en", "If-None-Match": "\"en\""], method: "HEAD")
        XCTAssertEqual(head.0, 304)
        XCTAssertEqual(head.1, "")
    }

    func testANotModifiedRefreshesTheAge() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.cacheEnabled = true }
        let path = "aged?id=\(UUID().uuidString)"
        for round in 1...3 { XCTAssertEqual(get(client, path).1, "aged body", "round \(round)") }
        XCTAssertEqual(get(client, "hits?of=/\(path)").1, "2", "the third request must come from the cache")
    }

    /// iOS 15 and 16 refuse such a URL: the cookie of the redirect target must still not be kept under the first host.
    func testARedirectTargetTheParserRefusesKeepsItsCookie() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        guard #available(iOS 17, *) else { throw XCTSkip("needs the strict parser switch") }
        let parser = CYLCurlProtocol.parseURL
        CYLCurlProtocol.parseURL = { URL(string: $0, encodingInvalidCharacters: false) }
        defer { CYLCurlProtocol.parseURL = parser }
        // The stand-in also refuses "[" and "]", which iOS 15 and 16 take (CFURL.c, _CFStringIsLegalURLString): no case
        // for them here.
        for query in ["x=a|b", "x=100%", "x=1#a#b"] {
        let name = "cylurl\(Int.random(in: 1...999_999))"
        let port = Fixtures.httpbin.port ?? 8080
        var parts = URLComponents(url: Fixtures.httpbin("location"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "code", value: "302"),
                            URLQueryItem(name: "to", value: "http://127.0.0.1:\(port)/cookies/set/\(name)/1?\(query)")]
        _ = answer(session { _ in }, URLRequest(url: parts.url!))
        let kept = HTTPCookieStorage.shared.cookies?.filter { $0.name == name } ?? []
        XCTAssertEqual(kept.map(\.domain), ["127.0.0.1"], query)
        kept.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        }
    }

    func testTheDNSTimeOfAResolverWithoutAnswerIsInMilliseconds() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.dnsResolveHandler = { _ in Thread.sleep(forTimeInterval: 0.05); return nil } }
        let request = NSMutableURLRequest(url: Fixtures.httpbin("/"))
        let measured = expectation(description: "metrics")
        CYLCurlProtocol.setMetricsObserverBlockFor(request) { _, _, _, lookup, _, _, _, _, _ in
            XCTAssertLessThan(lookup, 1000, "DNS milliseconds")
            measured.fulfill()
        }
        XCTAssertEqual(answer(client, request as URLRequest).status, 200)
        wait(for: [measured], timeout: 20)
    }

    /// A header line of its own must not come out of a name or value.
    func testAHeaderWithALineBreakIsRefused() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        for (name, value) in [("X-A: 1\r\nX-Injected", "1"), ("X-B", "1\u{01}")] {
            var request = URLRequest(url: Fixtures.httpbin("headers"))
            request.setValue(value, forHTTPHeaderField: name)
            let result = answer(session { _ in }, request)
            XCTAssertFalse(result.body.contains("X-Injected\":"), "injected: \(result.body)")
            XCTAssertEqual(result.status, NSURLErrorBadURL, "\(name): \(value)")
        }
        // Foundation drops a value with a line break when it is set, so the engine never sees it.
        var request = URLRequest(url: Fixtures.httpbin("headers"))
        request.setValue("1\r\nX-Injected: 1", forHTTPHeaderField: "X-B")
        XCTAssertNil(request.value(forHTTPHeaderField: "X-B"))
        XCTAssertFalse(answer(session { _ in }, request).body.contains("X-Injected\":"))
    }

    /// The app's log handler may call the engine, also for the lines made while a session is built.
    func testALogHandlerMayCallTheEngineWhileASessionIsMade() {
        let once = NSLock()
        nonisolated(unsafe) var called = false
        let inner = expectation(description: "inner request")
        let outer = expectation(description: "outer request")
        let url = Fixtures.httpbin("/")
        CYLCurlEngine.resetPrivateSession()
        CYLCurlProtocol.setLogLevel(.debug)
        CYLCurlProtocol.setLogHandler { _, _, message in
            guard message.hasPrefix("Installed configuration"), once.withLock({ () -> Bool in defer { called = true }; return !called }) else { return }
            CYLNetworkEngine.data(for: URLRequest(url: url)) { _, _, _ in inner.fulfill() }
        }
        defer {
            CYLCurlProtocol.setLogHandler(nil)
            CYLCurlProtocol.setLogLevel(.error)
        }
        Thread.detachNewThread { CYLNetworkEngine.data(for: URLRequest(url: url)) { _, _, _ in outer.fulfill() } }
        wait(for: [inner, outer], timeout: 15)
    }

    /// The app's log handler may call the engine from the lines of a transfer: the one of its caller's thread and the
    /// ones of the network thread. A line logged under the manager's lock would block here for ever.
    func testALogHandlerMayCallTheEngineFromTheNetworkThread() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let lines = ["Enqueued new easy handle", "Easy handle added", "Removed easy handle"]
        let lock = NSLock()
        nonisolated(unsafe) var seen: Set<String> = []
        CYLCurlProtocol.setLogLevel(.debug)
        CYLCurlProtocol.setLogHandler { _, _, message in
            guard let line = lines.first(where: message.hasPrefix) else { return }
            CYLCurlProtocol.setMaxConcurrentStreamsPerConnection(100)
            lock.withLock { _ = seen.insert(line) }
        }
        defer {
            CYLCurlProtocol.setLogHandler(nil)
            CYLCurlProtocol.setLogLevel(.error)
        }
        let client = session { _ in }
        let done = (0..<5).map { expectation(description: "request \($0)") }
        for one in done {
            _ = load(client, URLRequest(url: Fixtures.httpbin("/")), one) { status, _ in XCTAssertEqual(status, 200) }
        }
        wait(for: done, timeout: 20)
        XCTAssertEqual(lock.withLock { seen }, Set(lines))
    }

    /// After a change of the network the pooled connections are not used again; a running transfer ends as usual.
    func testAChangeOfTheNetworkStartsNewConnections() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        nonisolated(unsafe) var reused: [Bool] = []
        let lock = NSLock()
        let measured = expectation(description: "metrics")
        measured.expectedFulfillmentCount = 4
        let client = session {
            $0.httpVersion = .HTTP1
            $0.transactionMetricsObserver = { request, success, _, metrics in
                XCTAssertTrue(success)
                guard request.url?.path.contains("delay") == false else { return }
                lock.withLock { reused.append(metrics.reusedConnection) }
                measured.fulfill()
            }
        }
        func get(_ path: String, _ done: XCTestExpectation) {
            _ = load(client, URLRequest(url: Fixtures.httpbin(path)), done) { status, _ in XCTAssertEqual(status, 200) }
        }
        // An empty pool, whatever ran before.
        try XCTUnwrap(CYLCurlManager.shared).networkChanged()
        for name in ["first", "second"] {
            let done = expectation(description: name)
            get("/", done)
            wait(for: [done], timeout: 20)
        }
        let running = expectation(description: "running")
        get("delay/2", running)
        Thread.sleep(forTimeInterval: 0.5)
        // A second connection, idle when the network changes: the running transfer holds the first one.
        let second = expectation(description: "idle")
        get("/", second)
        wait(for: [second], timeout: 20)
        try XCTUnwrap(CYLCurlManager.shared).networkChanged()
        let after = expectation(description: "after")
        get("/", after)
        wait(for: [after, running, measured], timeout: 20)
        XCTAssertEqual(lock.withLock { reused }, [false, true, false, false])
    }

    func testAnUploadIsSentAgainOnlyWhileTheServerCannotHaveIt() {
        func may(code: CURLcode = CURLE_SEND_ERROR, sentAgain: Bool = false, newConnections: Int = 0, answerBytes: Int = 0,
                 redirects: Int = 0, bodyReadToEnd: Bool = false) -> Bool {
            CYLCurlManager.maySendAgain(code: code, sentAgain: sentAgain, newConnections: newConnections, answerBytes: answerBytes,
                                        redirects: redirects, bodyReadToEnd: bodyReadToEnd)
        }
        XCTAssertTrue(may())
        XCTAssertFalse(may(bodyReadToEnd: true), "the whole body may have arrived")
        XCTAssertFalse(may(answerBytes: 1), "an answer has begun")
        XCTAssertFalse(may(sentAgain: true), "a second failure")
        XCTAssertFalse(may(newConnections: 1))
        XCTAssertFalse(may(redirects: 1))
        XCTAssertFalse(may(code: CURLE_OPERATION_TIMEDOUT))
    }

    func testASecondNetworkWithTheSameGatewayIsAChange() {
        func signature(_ interfaces: [String], _ traits: [Bool] = [true, false, false]) -> String {
            CYLCurlManager.networkSignature(status: "satisfied", interfaces: interfaces, gateways: "[192.168.1.1]", traits: traits)
        }
        XCTAssertEqual(signature(["en0"]), signature(["en0"]))
        XCTAssertNotEqual(signature(["en0"]), signature(["en0", "utun4"]), "a VPN")
        XCTAssertNotEqual(signature(["en0"]), signature(["en0"], [true, true, false]), "IPv6")
        XCTAssertNotEqual(signature(["en0"]), signature(["en0"], [true, false, true]), "an expensive network")
    }

    /// The system proxy is asked for every hop: the first URL is direct here, its redirect target goes through the proxy.
    func testTheSystemProxyIsChosenForEveryRedirectHop() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        CYLCurlProxySetting.useSystemSettingsForTests(["HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 1])
        defer { CYLCurlProxySetting.setManualProxyServer(nil) }  // reads the system settings again
        defer { CYLCurlProxySetting.useSystemSettingsForTests(nil) }
        var parts = URLComponents(url: Fixtures.httpbin("location"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "code", value: "302"), URLQueryItem(name: "to", value: "https://localhost:18443/")]
        let got = answer(session { _ in }, URLRequest(url: parts.url!, timeoutInterval: 20))
        XCTAssertEqual(got.status, NSURLErrorCannotConnectToHost, "the hop went direct: \(got.body)")
    }

    /// libcurl drops cookies beyond its limit without a word: the engine says so.
    func testCookiesLeftOutAreLogged() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let url = Fixtures.httpbin("/")
        let cookies = (0..<3).compactMap {
            HTTPCookie(properties: [.name: "big\($0)", .value: String(repeating: "x", count: 3000), .domain: "localhost", .path: "/"])
        }
        cookies.forEach(HTTPCookieStorage.shared.setCookie)
        nonisolated(unsafe) var logged = false
        CYLCurlProtocol.setLogHandler { _, _, message in if message.hasPrefix("Some stored cookies are not sent") { logged = true } }
        defer {
            CYLCurlProtocol.setLogHandler(nil)
            cookies.forEach(HTTPCookieStorage.shared.deleteCookie)
        }
        XCTAssertEqual(answer(session { _ in }, URLRequest(url: url, timeoutInterval: 20)).status, 200)
        XCTAssertTrue(logged)
    }

    /// `configure` must not keep the configurations of the sessions it replaced.
    func testConfigureKeepsFewConfigurations() throws {
        let before = CYLCurlProtocol.keptConfigurationCount
        for _ in 0..<100 { try CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration()) }
        let deadline = Date().addingTimeInterval(10)
        while CYLCurlProtocol.keptConfigurationCount > before + 2, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
        XCTAssertLessThanOrEqual(CYLCurlProtocol.keptConfigurationCount, before + 2)
    }

    // MARK: A request body stream that has no bytes yet

    /// An upload whose body comes from the returned stream, which is empty and open.
    private func streamedUpload(to url: URL) -> (request: URLRequest, body: OutputStream) {
        var input: InputStream?
        var output: OutputStream?
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &input, outputStream: &output)
        output!.open()
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpBodyStream = input
        return (request, output!)
    }

    private func write(_ text: String, to stream: OutputStream) {
        XCTAssertEqual(stream.write(Array(text.utf8), maxLength: text.utf8.count), text.utf8.count)
    }

    /// CPU seconds of this process.
    private func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    /// The other request ends while the stream has nothing, without a busy loop, and the body arrives as it is written.
    func testAnEmptyBodyStreamDoesNotStopOtherRequests() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.httpVersion = .HTTP1 }
        let upload = streamedUpload(to: Fixtures.httpbin("post"))
        let uploaded = expectation(description: "upload")
        nonisolated(unsafe) var answer = (0, "")
        _ = load(client, upload.request, uploaded) { answer = ($0, $1) }
        Thread.sleep(forTimeInterval: 1)
        let other = expectation(description: "other")
        _ = load(client, URLRequest(url: Fixtures.httpbin("/"), timeoutInterval: 10), other) { status, _ in XCTAssertEqual(status, 200) }
        wait(for: [other], timeout: 8)
        let before = processorTime()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertLessThan(processorTime() - before, 0.5, "CPU seconds in 2 s without bytes")
        write("first-", to: upload.body)
        Thread.sleep(forTimeInterval: 0.5)
        write("second", to: upload.body)
        upload.body.close()
        wait(for: [uploaded], timeout: 20)
        XCTAssertEqual(answer.0, 200)
        XCTAssertTrue(answer.1.contains("first-second"), answer.1)
    }

    /// A producer that writes without a break: the pause must never be forgotten.
    func testAFastProducerNeverLeavesTheUploadPaused() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.httpVersion = .HTTP1 }
        let block = [UInt8](repeating: 0x61, count: 4096)
        let blocks = 256
        for round in 1...12 {
            var input: InputStream?
            var output: OutputStream?
            Stream.getBoundStreams(withBufferSize: 512, inputStream: &input, outputStream: &output)
            let body = output!
            body.open()
            var request = URLRequest(url: Fixtures.httpbin("count"), timeoutInterval: 20)
            request.httpMethod = "POST"
            request.httpBodyStream = input
            let done = expectation(description: "upload \(round)")
            nonisolated(unsafe) var answer = (0, "")
            let task = load(client, request, done) { answer = ($0, $1) }
            Thread.detachNewThread {
                for _ in 0..<blocks {
                    var sent = 0
                    while sent < block.count {
                        let count = block.withUnsafeBytes { body.write($0.baseAddress!.assumingMemoryBound(to: UInt8.self) + sent, maxLength: block.count - sent) }
                        if count <= 0 { return }
                        sent += count
                    }
                }
                body.close()
            }
            wait(for: [done], timeout: 30)
            XCTAssertEqual(answer.1, String(blocks * block.count), "round \(round), status \(answer.0)")
            if answer.0 != 200 {
                task.cancel()
                return
            }
        }
    }

    /// `data(for:)` times the request itself, and libcurl does not check the low speed while the upload is paused.
    func testAPausedUploadStillHasAnIdleTimeout() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let upload = streamedUpload(to: Fixtures.httpbin("post"))
        var request = upload.request
        request.timeoutInterval = 3
        let done = expectation(description: "data(for:)")
        nonisolated(unsafe) var code = 0
        CYLNetworkEngine.data(for: request) { _, _, error in
            code = (error as NSError?)?.code ?? 0
            done.fulfill()
        }
        wait(for: [done], timeout: 20)
        XCTAssertEqual(code, NSURLErrorTimedOut)
        upload.body.close()
    }

    /// The stream has nothing when it is first asked and everything right after, so the upload is paused once: it must go on.
    func testAStreamThatHasNothingAtFirstIsSentWhole() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.httpVersion = .HTTP1 }
        var request = URLRequest(url: Fixtures.httpbin("count"), timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBodyStream = LateStream()
        let done = expectation(description: "upload")
        nonisolated(unsafe) var answer = (0, "")
        _ = load(client, request, done) { answer = ($0, $1) }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(answer.0, 200)
        XCTAssertEqual(answer.1, "4")
    }

    func testACancelEndsAnUploadWhoseStreamHasNothing() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let client = session { $0.httpVersion = .HTTP1 }
        let upload = streamedUpload(to: Fixtures.httpbin("post"))
        let request = (upload.request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        let ended = expectation(description: "transfer ended")
        CYLCurlProtocol.setMetricsObserverBlockFor(request) { _, _, _, _, _, _, _, _, _ in ended.fulfill() }
        let done = expectation(description: "task")
        let task = load(client, request as URLRequest, done) { status, _ in XCTAssertEqual(status, NSURLErrorCancelled) }
        Thread.sleep(forTimeInterval: 1)
        task.cancel()
        wait(for: [done, ended], timeout: 5)
        upload.body.close()
    }

    /// A 307 that arrives while the body is paused: the body is sent again to the target and continues from the stream.
    func testARedirectWhileTheBodyStreamHasNothing() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let upload = streamedUpload(to: Fixtures.httpbin("early-redirect?to=/post"))
        let done = expectation(description: "upload")
        nonisolated(unsafe) var answer = (0, "")
        write("first-", to: upload.body)
        _ = load(session { $0.httpVersion = .HTTP1 }, upload.request, done) { answer = ($0, $1) }
        Thread.sleep(forTimeInterval: 1.5)
        write("second", to: upload.body)
        upload.body.close()
        wait(for: [done], timeout: 20)
        XCTAssertEqual(answer.0, 200)
        XCTAssertTrue(answer.1.contains("first-second"), answer.1)
    }

    /// The stream fails after a while without bytes: the request ends with the stream's error, not with a timeout.
    func testABodyStreamThatFailsWhileItHasNothing() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        var request = URLRequest(url: Fixtures.httpbin("post"), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.httpBodyStream = LateFailingStream()
        let done = expectation(description: "upload")
        nonisolated(unsafe) var status = 0
        let started = Date()
        _ = load(session { $0.httpVersion = .HTTP1 }, request, done) { code, _ in status = code }
        wait(for: [done], timeout: 15)
        XCTAssertEqual(status, 7, "the code of the stream's error")
        XCTAssertGreaterThan(Date().timeIntervalSince(started), 0.9, "the stream had not failed yet")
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
        nonisolated(unsafe) var cancelled = Date.distantPast
        let server = silentServer {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                cancelled = Date()
                task?.cancel()
            }
        }
        defer { server.stop() }
        let request = NSMutableURLRequest(url: makeURL(server.port))
        let ended = expectation(description: "transfer ended")
        CYLCurlProtocol.setMetricsObserverBlockFor(request) { _, _, error, _, _, _, _, _, total in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorCancelled)
            XCTAssertGreaterThan(total, 500, "total time of a transfer cancelled after 1 s, in milliseconds")
            // The server closes after 8 s and the connect limit is 30 s: the cancel itself ended the transfer.
            XCTAssertLessThan(Date().timeIntervalSince(cancelled), 4, "seconds from cancel() to the end of the transfer")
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

    /// The listener's queue is full, so the TCP connect of the request gets no answer.
    func testCancelWhileTheTCPConnectGetsNoAnswer() throws {
        let server = try unansweringServer()
        defer { server.sockets.forEach { close($0) } }
        cancelAfterOneSecondOfWaiting(server.url)
    }

    /// A URL whose TCP connect gets no answer, and the sockets to close afterwards.
    private func unansweringServer() throws -> (url: URL, sockets: [Int32]) {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        var sockets = [listener]
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                XCTAssertEqual(bind(listener, $0, length), 0)
                XCTAssertEqual(listen(listener, 1), 0)
                XCTAssertEqual(getsockname(listener, $0, &length), 0)
            }
        }
        /// Fills the queue: the first connect that is still pending after half a second shows it is full.
        var full = false
        for _ in 0..<32 where !full {
            let filler = socket(AF_INET, SOCK_STREAM, 0)
            sockets.append(filler)
            _ = fcntl(filler, F_SETFL, O_NONBLOCK)
            _ = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(filler, $0, length) }
            }
            var poller = pollfd(fd: filler, events: Int16(POLLOUT), revents: 0)
            full = poll(&poller, 1, 500) == 0
        }
        if !full { sockets.forEach { close($0) } }
        try XCTSkipUnless(full, "this machine answers every connect to a full queue")
        return (URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/")!, sockets)
    }

    private func cancelAfterOneSecondOfWaiting(_ url: URL) {
        let request = NSMutableURLRequest(url: url)
        nonisolated(unsafe) var cancelled = Date.distantPast
        let ended = expectation(description: "transfer ended")
        CYLCurlProtocol.setMetricsObserverBlockFor(request) { _, _, error, _, _, _, _, _, total in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorCancelled)
            XCTAssertGreaterThan(total, 500, "total time in milliseconds")  // from the queue, which a loaded Mac reaches late
            XCTAssertLessThan(Date().timeIntervalSince(cancelled), 4, "seconds from cancel() to the end of the transfer")
            ended.fulfill()
        }
        let done = expectation(description: "task")
        let task = session { $0.connectTimeoutInterval = 30 }.dataTask(with: request as URLRequest) { _, _, _ in done.fulfill() }
        task.resume()
        Thread.sleep(forTimeInterval: 1)
        cancelled = Date()
        task.cancel()
        wait(for: [ended, done], timeout: 20)
    }

    /// Status (or error code) and body of one request.
    private func answer(_ client: URLSession, _ request: URLRequest) -> (status: Int, body: String) {
        let done = expectation(description: request.url!.absoluteString)
        nonisolated(unsafe) var result = (0, "")
        _ = load(client, request, done) { result = ($0, $1) }
        wait(for: [done], timeout: 30)
        return result
    }

    /// The login of the request URL goes on to the same origin, whatever the form of the Location, and nowhere else.
    func testTheLoginOfTheURLOnRedirects() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        let origin = "localhost:\(port)"
        func redirect(_ login: String, to target: String, method: String = "GET", header: String? = nil,
                      builtIn: Bool = true) -> (status: Int, body: String) {
            var parts = URLComponents(string: "http://\(origin)/location")!
            parts.queryItems = [URLQueryItem(name: "code", value: "307"), URLQueryItem(name: "to", value: target)]
            var request = URLRequest(url: URL(string: "http://\(login)\(origin)/location?\(parts.percentEncodedQuery!)")!)
            request.httpMethod = method
            if let header { request.setValue(header, forHTTPHeaderField: "Authorization") }
            return answer(session { $0.enableBuiltInRedirection = builtIn }, request)
        }
        func basic(_ login: String) -> String { "Basic " + Data(login.utf8).base64EncodedString() }
        let auth = "/basic-auth?login=al@ice:p:w"
        // A relative redirect and then an absolute one, both to the same origin.
        let then = "/location?code=307&to=" + "http://\(origin)\(auth)".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        for target in ["http://\(origin)\(auth)", auth, then] {
            // GET: libcurl follows. PATCH: the protocol follows. Redirection off: the URL loading system follows.
            for (method, builtIn) in [("GET", true), ("PATCH", true), ("GET", false)] {
                let got = redirect("al%40ice:p%3Aw@", to: target, method: method, builtIn: builtIn)
                XCTAssertEqual(got.status, 200, "\(method), built in \(builtIn), \(target): \(got.body)")
                XCTAssertEqual(got.body, basic("al@ice:p:w"))
            }
        }
        for method in ["GET", "PATCH"] {
            let other = redirect("alice:pw@", to: "http://localhost:\(port + 1)/headers", method: method)
            XCTAssertEqual(other.status, 200)
            XCTAssertFalse(other.body.contains("Authorization"), "\(method), another port: \(other.body)")
        }
        let there = redirect("alice:pw@", to: "http://bob:x@localhost:\(port + 1)/basic-auth?login=bob:x")
        XCTAssertEqual(there.status, 200, "login of a Location to another port: \(there.body)")
        let here = redirect("alice:pw@", to: "http://bob:x@\(origin)/basic-auth?login=bob:x")
        XCTAssertEqual(here.status, 200, "login of a Location to the same origin: \(here.body)")
        let own = redirect("alice:pw@", to: "http://\(origin)/basic-auth?login=app:key", header: basic("app:key"))
        XCTAssertEqual(own.status, 200, "the app's Authorization header: \(own.body)")
        // A control character is part of the login, for HTTP, and goes on like the rest.
        let control = redirect("a%0A:b@", to: "http://\(origin)/basic-auth?login=a%0A:b")
        XCTAssertEqual(control.status, 200, "a line feed in the login: \(control.body)")
        // `%00` cannot be part of one: libcurl refuses the URL, as before.
        XCTAssertEqual(answer(session { _ in }, URLRequest(url: URL(string: "http://a%00:b@\(origin)/")!)).status,
                       NSURLErrorBadURL)
    }

    /// A redirected answer fetched with the URL's login is not given to a request without it.
    func testARedirectedAnswerWithAKeptLoginIsNotCached() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        for builtIn in [true, false] {
            let client = session {
                $0.cacheEnabled = true
                $0.enableBuiltInRedirection = builtIn
            }
            let target = "http://localhost:\(port)/cache-count/600?id=\(UUID().uuidString)"
            var parts = URLComponents(string: "http://alice:pw@localhost:\(port)/location")!
            parts.queryItems = [URLQueryItem(name: "code", value: "302"), URLQueryItem(name: "to", value: target)]
            let redirected = answer(client, URLRequest(url: parts.url!))
            XCTAssertEqual(redirected.status, 200)
            XCTAssertNotEqual(answer(client, URLRequest(url: URL(string: target)!)).body, redirected.body,
                              "built in redirection \(builtIn)")
        }
    }

    /// Forty requests at once, five times over: the connections of one round serve the next.
    func testFortyParallelRequestsKeepTheirConnections() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let opened = NSMutableArray()
        let lock = NSLock()
        let measured = expectation(description: "metrics")
        measured.expectedFulfillmentCount = 200
        let client = session {
            $0.transactionMetricsObserver = { _, _, _, metrics in
                lock.lock()
                if !metrics.reusedConnection { opened.add(1) }
                lock.unlock()
                measured.fulfill()
            }
        }
        for round in 0..<5 {
            let dones = (0..<40).map { expectation(description: "round \(round) request \($0)") }
            for done in dones {
                _ = load(client, URLRequest(url: Fixtures.httpbin("delay/1")), done) { code, _ in XCTAssertEqual(code, 200) }
            }
            wait(for: dones, timeout: 60)
        }
        wait(for: [measured], timeout: 10)
        lock.lock()
        defer { lock.unlock() }
        print("RESULT new connections \(opened.count) for 200 requests, 40 at once")
        // 40 are needed; a few more are allowed for a request that started before a connection was free again.
        XCTAssertLessThanOrEqual(opened.count, 48)
    }

    /// curl 8.24.0 fails a compressed answer that has no end; all of its data was delivered before.
    func testACutGzipAnswerFailsAfterItsBody() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let done = expectation(description: "cut gzip")
        let collector = Collector(done)
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.cacheEnabled = false
        let ephemeral = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: ephemeral, with: configuration)
        URLSession(configuration: ephemeral, delegate: collector, delegateQueue: nil)
            .dataTask(with: Fixtures.httpbin("cut-gzip")).resume()
        wait(for: [done], timeout: 30)
        XCTAssertEqual(String(decoding: collector.body, as: UTF8.self), "the whole body")
        XCTAssertEqual((collector.error as NSError?)?.code, NSURLErrorCannotDecodeContentData)
    }

    /// The lookup never returns while the request is cancelled: libcurl calls no progress callback there.
    func testCancelDuringAHangingLookupEndsTheTransfer() {
        let looking = expectation(description: "lookup")
        looking.assertForOverFulfill = false
        cancelLock.lock()
        cancelLookupEntered = { looking.fulfill() }
        cancelLock.unlock()
        defer {
            cancelLock.lock()
            cancelLookupEntered = nil
            for _ in 0..<cancelLookups { cancelGate.signal() }
            cancelLookups = 0
            cancelLock.unlock()
        }
        let request = NSMutableURLRequest(url: URL(string: "http://cancel.hang.test/")!)
        nonisolated(unsafe) var cancelled = Date.distantPast
        let ended = expectation(description: "transfer ended")
        CYLCurlProtocol.setMetricsObserverBlockFor(request) { _, _, error, _, _, _, _, _, total in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorCancelled)
            XCTAssertGreaterThan(total, 500, "total time in milliseconds")
            XCTAssertLessThan(Date().timeIntervalSince(cancelled), 4, "seconds from cancel() to the end of the transfer")
            ended.fulfill()
        }
        let done = expectation(description: "task")
        let task = session { $0.connectTimeoutInterval = 30 }.dataTask(with: request as URLRequest) { _, _, _ in done.fulfill() }
        task.resume()
        wait(for: [looking], timeout: 20)
        Thread.sleep(forTimeInterval: 1)
        cancelled = Date()
        task.cancel()
        wait(for: [ended, done], timeout: 20)
    }

    /// Three servers asked in turn, more than a second apart, as an app with three hosts does: each keeps its connection.
    func testConnectionsToThreeServersAreKeptBetweenRequests() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        let servers = ["localhost:\(port)", "localhost:\(port + 1)", "127.0.0.1:\(port)"]
        for round in 1...2 {
            for server in servers {
                Thread.sleep(forTimeInterval: 1.2)  // libcurl closes connections over its limit once idle for a second
                let measured = expectation(description: "metrics \(round) \(server)")
                let done = expectation(description: "request \(round) \(server)")
                nonisolated(unsafe) var reused = false
                nonisolated(unsafe) var status = 0
                let client = session {
                    $0.transactionMetricsObserver = { _, _, _, metrics in
                        reused = metrics.reusedConnection
                        measured.fulfill()
                    }
                }
                _ = load(client, URLRequest(url: URL(string: "http://\(server)/")!), done) { code, _ in status = code }
                wait(for: [done, measured], timeout: 30)
                XCTAssertEqual(status, 200)
                if round == 2 { XCTAssertTrue(reused, "a new connection to \(server)") }
            }
        }
    }

    /// A connect that timed out had no connection: the idle ones of other servers stay.
    func testAConnectTimeoutKeepsThePool() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let server = try unansweringServer()
        defer { server.sockets.forEach { close($0) } }
        nonisolated(unsafe) var reused = false
        func get(_ url: URL, _ name: String) -> Int {
            let measured = expectation(description: "metrics \(name)")
            let done = expectation(description: name)
            nonisolated(unsafe) var status = 0
            let client = session {
                $0.connectTimeoutInterval = 1
                $0.transactionMetricsObserver = { _, _, _, metrics in
                    reused = metrics.reusedConnection
                    measured.fulfill()
                }
            }
            _ = load(client, URLRequest(url: url), done) { code, _ in status = code }
            wait(for: [done, measured], timeout: 30)
            return status
        }
        XCTAssertEqual(get(Fixtures.httpbin("/"), "first"), 200)
        XCTAssertEqual(get(server.url, "no answer"), NSURLErrorTimedOut)
        XCTAssertEqual(get(Fixtures.httpbin("/"), "second"), 200)
        XCTAssertTrue(reused, "the timeout of another server's connect closed the idle connection")
    }

    /// The answer of a redirect that was followed with a user and password is not stored: the cache key has neither.
    func testARedirectedAnswerFetchedWithAPasswordIsNotCached() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        let client = session { $0.cacheEnabled = true }
        func body(_ url: String) -> String {
            let done = expectation(description: url)
            nonisolated(unsafe) var answer = ""
            _ = load(client, URLRequest(url: URL(string: url)!), done) { code, text in answer = code == 200 ? text : "status \(code)" }
            wait(for: [done], timeout: 30)
            return answer
        }
        /// The answer through a redirect from `first` to a fresh cacheable target, then the answer of the plain target.
        func answers(from first: String, to credentials: String) -> (redirected: String, plain: String) {
            let path = "localhost:\(port)/cache-count/600?id=\(UUID().uuidString)"
            var parts = URLComponents(string: "http://\(first)localhost:\(port)/location")!
            parts.queryItems = [URLQueryItem(name: "code", value: "302"), URLQueryItem(name: "to", value: "http://\(credentials)\(path)")]
            let redirected = body(parts.url!.absoluteString)
            XCTAssertNotNil(Int(redirected), redirected)
            return (redirected, body("http://\(path)"))
        }
        let open = answers(from: "", to: "")
        XCTAssertEqual(open.plain, open.redirected, "without a password the answer is stored, or the test proves nothing")
        let asked = answers(from: "alice:pw@", to: "")
        XCTAssertNotEqual(asked.plain, asked.redirected, "password in the request URL")
        let sent = answers(from: "", to: "bob:pw@")
        XCTAssertNotEqual(sent.plain, sent.redirected, "password in the Location")
    }

    /// The ported Secure Transport backend checks the name and the dates of the certificate, without any pin.
    func testAWrongHostNameAndAnExpiredCertificateAreRefused() throws {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs unit.sh")
        let client = session { $0.caFilePath = folder! + "/ca.pem" }
        func status(_ url: String) -> Int {
            let done = expectation(description: url)
            nonisolated(unsafe) var status = 0
            _ = load(client, URLRequest(url: URL(string: url)!), done) { code, _ in status = code }
            wait(for: [done], timeout: 45)
            return status
        }
        XCTAssertEqual(status("https://localhost:18443/tls"), 200)
        // The same server under a name its certificate does not have.
        XCTAssertEqual(status("https://healthy.cyl.test:18443/tls"), NSURLErrorServerCertificateUntrusted)
        XCTAssertEqual(status("https://localhost:19444/hello"), NSURLErrorServerCertificateUntrusted)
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

/// Open with nothing to read for a second, then failed.
/// Four bytes, but none the first time it is asked.
private final class LateStream: InputStream, @unchecked Sendable {
    private var asked = 0  // InputStream's initializer leaves these zeroed
    private var sent = 0
    private var opened = false
    override func open() { opened = true }
    override func close() { /* nothing to release */ }
    override var streamStatus: Stream.Status { !opened ? .notOpen : sent == 4 ? .atEnd : .open }
    override var streamError: Error? { nil }
    override var hasBytesAvailable: Bool {
        asked += 1
        return asked > 1 && sent < 4
    }
    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        let count = min(len, 4 - sent)
        buffer.update(repeating: 7, count: count)
        sent += count
        return count
    }
    override func getBuffer(_: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, length _: UnsafeMutablePointer<Int>) -> Bool { false }
}

private final class LateFailingStream: InputStream, @unchecked Sendable {
    private var openedAt: TimeInterval = 0  // InputStream's initializer leaves it zeroed: zero means not open
    private var closed = false
    override func open() { openedAt = Date().timeIntervalSinceReferenceDate }
    override func close() { closed = true }
    override var streamStatus: Stream.Status {
        if closed { return .closed }
        if openedAt == 0 { return .notOpen }
        return Date().timeIntervalSinceReferenceDate - openedAt < 1 ? .open : .error
    }
    override var streamError: Error? { streamStatus == .error ? NSError(domain: "CYLTest", code: 7) : nil }
    override var hasBytesAvailable: Bool { false }
    override func read(_: UnsafeMutablePointer<UInt8>, maxLength _: Int) -> Int { -1 }
    override func getBuffer(_: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, length _: UnsafeMutablePointer<Int>) -> Bool { false }
}
#endif
