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
        configuration.cacheEnabled = false
        // The 3xx is the answer (the delegate of `outcome` follows nothing here: libcurl does not follow either).
        let result = outcome(req(redirecting), configuration, follows: false)
        XCTAssertTrue((300..<400).contains(result.status), "status \(result.status), error \(result.error ?? "-")")
        XCTAssertNil(result.error)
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
        if Fixtures.isLive { _ = send(req(Fixtures.expiredCertificate), tag: "badssl") }
        var r = req(Fixtures.httpbin("delay/8")); r.timeoutInterval = 2
        let started = Date()
        let result = outcome(r, Self.patient(), follows: true)
        XCTAssertEqual(result.error, "NSURLErrorDomain/\(NSURLErrorTimedOut)")
        XCTAssertLessThan(Date().timeIntervalSince(started), 5, "the 2 s timeout was not applied")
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
    /// [EN] The address a resolver class returns is the one the request goes to: the host name itself does not resolve.
    func testResolverPinsAddress() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        final class Local: NSObject, CYLCurlProtocolDNSResolver { static func resolveDomain(_: String) -> String? { "127.0.0.1" } }
        let configuration = Self.patient()
        configuration.dnsResolver = Local.self
        let s = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: s, with: configuration)
        let done = expectation(description: "pin")
        nonisolated(unsafe) var status = 0
        let url = URL(string: "http://pinned.cyl.invalid:\(Fixtures.httpbin.port ?? 8080)/")!
        URLSession(configuration: s).dataTask(with: url) { _, response, _ in
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
        XCTAssertEqual(status, 200, "the request did not go to the resolver's address")
    }
    /// [EN] A domain entry matches that host and its subdomains, not any host that ends with the same letters.
    /// [CN] 域名条目匹配该主机及其子域名，不匹配仅仅字母结尾相同的主机。
    func testDomainListsMatchWholeLabels() {
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        let session = URLSessionConfiguration.ephemeral
        func intercepts(_ url: String, allow: [String]? = nil, block: [String]? = nil) -> Bool {
            configuration.domainWhiteList = allow
            configuration.domainBlackList = block
            CYLCurlProtocol.install(into: session, with: configuration)
            var request = URLRequest(url: URL(string: url)!)
            session.httpAdditionalHeaders?.forEach { request.setValue("\($0.value)", forHTTPHeaderField: "\($0.key)") }
            return CYLCurlProtocol.canInit(with: request)
        }
        XCTAssertFalse(intercepts("https://a.example/", block: ["a.example"]))
        XCTAssertFalse(intercepts("https://API.a.example/", block: ["a.example"]))
        XCTAssertFalse(intercepts("https://api.a.example/", block: [".a.example"]))
        XCTAssertTrue(intercepts("https://nota.example/", block: ["a.example"]))
        XCTAssertTrue(intercepts("https://api.a.example/", allow: ["a.example"]))
        XCTAssertFalse(intercepts("https://nota.example/", allow: ["a.example"]))
    }
    /// [EN] A cookie set by a redirect target belongs to that host, not to the host of the first request.
    /// [CN] 重定向目标设置的 Cookie 归属目标主机，而不是最初请求的主机。
    func testCookieAfterRedirectBelongsToTheSettingHost() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let name = "cylhop"
        let first = URL(string: "http://127.0.0.1:\(Fixtures.httpbin.port!)/redirect-to")!
        let target = Fixtures.httpbin("cookies/set/\(name)/v")
        func holds(_ url: URL) -> Bool { HTTPCookieStorage.shared.cookies(for: url)?.contains { $0.name == name } ?? false }
        for url in [first, target] {
            HTTPCookieStorage.shared.cookies(for: url)?.filter { $0.name == name }.forEach(HTTPCookieStorage.shared.deleteCookie)
        }
        var parts = URLComponents(url: first, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "url", value: target.absoluteString)]
        XCTAssertEqual(send(req(parts.url!), tag: "cookie-hop").1, 200)
        XCTAssertTrue(holds(target))
        XCTAssertFalse(holds(first))
        HTTPCookieStorage.shared.cookies(for: target)?.filter { $0.name == name }.forEach(HTTPCookieStorage.shared.deleteCookie)
    }
    /// [EN] The cookies of the first host stay behind when a redirect leaves for another host.
    /// [CN] 重定向到另一个主机时，不携带第一个主机的 Cookie。
    func testCookiesOfTheFirstHostStayBehindOnACrossHostRedirect() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let first = URL(string: "http://127.0.0.1:\(Fixtures.httpbin.port!)/")!
        let secret = HTTPCookie(properties: [.name: "cylsecret", .value: "first-host", .domain: "127.0.0.1", .path: "/"])!
        HTTPCookieStorage.shared.setCookie(secret)
        defer { HTTPCookieStorage.shared.deleteCookie(secret) }
        let echo = Fixtures.httpbin("cookies")
        var parts = URLComponents(url: first.appendingPathComponent("redirect-to"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "url", value: echo.absoluteString)]
        // the first host itself does get its cookie
        let direct = send(req(first.appendingPathComponent("cookies")), tag: "cookie-direct")
        XCTAssertTrue(body(direct.0).contains("cylsecret"), body(direct.0))
        let hop = send(req(parts.url!), tag: "cookie-cross-host")
        XCTAssertEqual(hop.1, 200)
        XCTAssertFalse(body(hop.0).contains("cylsecret"), "the redirect target on another host got the first host's cookie: \(body(hop.0))")
    }
    /// [EN] A host mapping belongs to the configuration that holds it: another configuration, or none, does not use it.
    /// [CN] 域名映射只属于持有它的配置：其他配置或未配置的请求不会用到。
    func mapping(_ pairs: [String: String]) -> CYLCurlConfiguration {
        let configuration = Self.patient()
        configuration.connectTimeoutInterval = 2
        configuration.dnsResolveHandler = { pairs[$0] }
        return configuration
    }
    func testHostMappingsDoNotLeakBetweenConfigurations() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port!
        let proxyHost = URL(string: "http://proxy.cyl.test:\(port)/")!
        let apiHost = URL(string: "http://api.cyl.test:\(port)/")!
        let b = mapping(["proxy.cyl.test": "127.0.0.1"])
        let a = mapping(["api.cyl.test": "127.0.0.1"])
        XCTAssertEqual(status(proxyHost, b), 200, "client B reaches its own mapping")
        XCTAssertEqual(status(apiHost, a), 200, "client A reaches its own mapping")
        XCTAssertNotEqual(status(proxyHost, a), 200, "client A must not reach the host only client B maps")
        XCTAssertNotEqual(status(apiHost, Self.patient()), 200, "a client without a mapping must not use A's")
    }
    func testTwoClientsMappingOneHostToDifferentAddressesDoNotShareAConnection() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let url = URL(string: "http://shared.cyl.test:\(Fixtures.httpbin.port!)/")!
        XCTAssertEqual(status(url, mapping(["shared.cyl.test": "127.0.0.1"])), 200)
        // 192.0.2.1 (TEST-NET-1) never answers: the second client must try it, not reuse the first client's connection
        XCTAssertNotEqual(status(url, mapping(["shared.cyl.test": "192.0.2.1"])), 200)
    }
    /// [EN] A dead first address and a live second one: libcurl tries the next address, and the mapping stays private.
    /// [CN] 第一个地址不可达、第二个可达：libcurl 会尝试下一个地址，且映射不外泄。
    func testAHostMappedToSeveralAddressesFallsBackToTheNext() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port!
        let url = URL(string: "http://several.cyl.test:\(port)/")!
        let configuration = mapping(["several.cyl.test": "192.0.2.1,127.0.0.1"]) // TEST-NET-1 never answers
        configuration.connectTimeoutInterval = 8
        XCTAssertEqual(status(url, configuration), 200, "the second address must be tried")
        XCTAssertNotEqual(status(url, Self.patient()), 200, "the list must not leak to a client without a mapping")
        XCTAssertNotEqual(status(url, mapping(["several.cyl.test": "192.0.2.1"])), 200, "nor to a client with another list")
    }
    /// [EN] A redirect from a mapped host to another host works. The target of this test (`localhost`) is not mapped, so the
    /// system DNS resolves it; a mapped target is asked from the resolver too (`testSecondNameKnownOnlyToTheResolver`).
    /// [CN] 从已映射主机重定向到另一个主机可以正常完成。本测试的目标（`localhost`）没有映射，由系统 DNS 解析；已映射的目标同样向解析器查询（见 `testSecondNameKnownOnlyToTheResolver`）。
    func testRedirectFromAMappedHost() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let url = URL(string: "http://first.cyl.test:\(Fixtures.httpbin.port!)/redirect-to?url=/")!
        XCTAssertEqual(status(url, mapping(["first.cyl.test": "127.0.0.1"])), 200)
        XCTAssertEqual(status(url, mapping(["first.cyl.test": "127.0.0.1,192.0.2.1"])), 200)
    }
    /// [EN] The resolver is asked for every hop: a redirect target whose name only the resolver knows is reached.
    /// [CN] 解析器会为每一跳被询问：只有解析器认识的重定向目标域名也能到达。
    func testSecondNameKnownOnlyToTheResolver() throws {
        try localOnly()
        let port = Fixtures.httpbin.port!
        let configuration = mapping(["first.cyl.test": "127.0.0.1", "second.cyl.test": "127.0.0.1"])
        configuration.cacheEnabled = false
        let target = "http://second.cyl.test:\(port)/method".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let result = outcome(req(URL(string: "http://first.cyl.test:\(port)/location?code=302&to=\(target)")!), configuration, follows: true)
        XCTAssertEqual(result.status, 200, result.error ?? "")
        XCTAssertTrue(result.url.contains("second.cyl.test"), result.url)
    }
    /// [EN] Status, header fields and body of `request` through a session with this configuration.
    /// [CN] 按此配置请求，返回状态码、响应头与响应体。
    func fetch(_ request: URLRequest, _ configuration: CYLCurlConfiguration) -> (status: Int, headers: [AnyHashable: Any], body: String) {
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        let done = expectation(description: request.url!.absoluteString)
        nonisolated(unsafe) var result: (Int, [AnyHashable: Any], String) = (0, [:], "")
        URLSession(configuration: session).dataTask(with: request) { data, response, error in
            let http = response as? HTTPURLResponse
            result = (http?.statusCode ?? (error as NSError?)?.code ?? 0, http?.allHeaderFields ?? [:], body(data))
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 60)
        return result
        func body(_ data: Data?) -> String { String(decoding: data ?? Data(), as: UTF8.self) }
    }
    func localOnly() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
    }
    func onLoopback(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(Fixtures.httpbin.port!)\(path)")! }

    /// [EN] A request with its own Cookie header gets no stored cookies: the server sees exactly one Cookie header.
    /// [CN] 请求自带 Cookie 头时不再附加已存 Cookie：服务器恰好收到一个 Cookie 头。
    func testOwnCookieHeaderIsTheOnlyCookieHeader() throws {
        try localOnly()
        let stored = HTTPCookie(properties: [.name: "cylstored", .value: "1", .domain: "localhost", .path: "/"])!
        HTTPCookieStorage.shared.setCookie(stored)
        defer { HTTPCookieStorage.shared.deleteCookie(stored) }
        for redirection in [true, false] {
            let configuration = Self.patient()
            configuration.cacheEnabled = false
            configuration.enableBuiltInRedirection = redirection
            var request = req(Fixtures.httpbin("cookie-count"))
            request.setValue("own=1", forHTTPHeaderField: "Cookie")
            XCTAssertEqual(fetch(request, configuration).body, "{\"count\": 1}", "redirection \(redirection)")
        }
        // and without an own header the stored cookie is sent
        let plain = Self.patient()
        plain.cacheEnabled = false
        XCTAssertEqual(fetch(req(Fixtures.httpbin("cookie-count")), plain).body, "{\"count\": 1}")
    }
    /// [EN] A cookie set by a redirect response reaches the next hop, also from an empty jar.
    /// [CN] 重定向响应设置的 Cookie 会发给下一跳，即使 Cookie 存储原本是空的。
    func testCookieSetByARedirectIsSentToTheNextHop() throws {
        try localOnly()
        HTTPCookieStorage.shared.cookies?.filter { $0.name == "cylhopnew" }.forEach(HTTPCookieStorage.shared.deleteCookie)
        defer { HTTPCookieStorage.shared.cookies?.filter { $0.name == "cylhopnew" }.forEach(HTTPCookieStorage.shared.deleteCookie) }
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        let result = fetch(req(Fixtures.httpbin("cookies/set/cylhopnew/v")), configuration)
        XCTAssertEqual(result.status, 200)
        XCTAssertTrue(result.body.contains("cylhopnew"), result.body)
    }
    /// [EN] DELETE and PATCH answered with 303 are repeated as GET.
    /// [CN] DELETE、PATCH 收到 303 后，对重定向目标改用 GET。
    func testDeleteAndPatchBecomeGetAfter303() throws {
        try localOnly()
        for method in ["DELETE", "PATCH"] {
            for redirection in [true, false] {
                let configuration = Self.patient()
                configuration.cacheEnabled = false
                configuration.enableBuiltInRedirection = redirection
                var request = req(Fixtures.httpbin("redirect-code?code=303&to=/method"))
                request.httpMethod = method
                XCTAssertEqual(fetch(request, configuration).body, "{\"method\": \"GET\"}", "\(method) redirection \(redirection)")
            }
        }
    }
    /// [EN] With built-in redirection off, a redirect to another host does not carry Authorization or Cookie, and a POST
    /// answered with 303 becomes a GET.
    /// [CN] 关闭内置重定向时，跨主机重定向不携带 Authorization 与 Cookie，303 后的 POST 改为 GET。
    func testRedirectionOffDropsCredentialsAndSwitchesToGet() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        configuration.enableBuiltInRedirection = false
        var request = req(onLoopback("/redirect-code?code=303&to=/headers"))
        request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        request.setValue("own=1", forHTTPHeaderField: "Cookie")
        let result = fetch(request, configuration)
        XCTAssertEqual(result.status, 200)
        XCTAssertFalse(result.body.contains("Bearer secret"), "Authorization went to another host: \(result.body)")
        XCTAssertFalse(result.body.contains("own=1"), "Cookie went to another host: \(result.body)")
        var post = req(onLoopback("/redirect-code?code=303&to=/method"))
        post.httpMethod = "POST"
        post.httpBody = Data("x".utf8)
        XCTAssertEqual(fetch(post, configuration).body, "{\"method\": \"GET\"}")
    }
    /// [EN] Records what the session delegate was asked about redirects and what the task ended with.
    /// [CN] 记录会话代理被问到的重定向，以及任务的结束状态。
    final class RedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let follows: Bool
        private let lock = NSLock()
        private var asked = 0
        init(follows: Bool) { self.follows = follows }
        var timesAsked: Int { lock.lock(); defer { lock.unlock() }; return asked }
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            lock.lock(); asked += 1; lock.unlock()
            completionHandler(follows ? request : nil)
        }
    }
    struct Outcome { var status = 0; var error: String?; var body = ""; var finished = false; var asked = 0; var url = "" }
    /// [EN] Sends `request` with a delegate that follows or refuses redirects; a task that does not end within 15 s is `finished == false`.
    /// [CN] 用会跟随或拒绝重定向的代理发送请求；15 秒内未结束则 `finished == false`。
    func outcome(_ request: URLRequest, _ configuration: CYLCurlConfiguration, follows: Bool, urlCache: URLCache? = nil) -> Outcome {
        let session = URLSessionConfiguration.ephemeral
        session.urlCache = urlCache
        CYLCurlProtocol.install(into: session, with: configuration)
        let delegate = RedirectDelegate(follows: follows)
        let urlSession = URLSession(configuration: session, delegate: delegate, delegateQueue: nil)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result = Outcome()
        urlSession.dataTask(with: request) { data, response, error in
            result.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            result.url = response?.url?.absoluteString ?? ""
            result.error = (error as NSError?).map { "\($0.domain)/\($0.code)" }
            result.body = String(decoding: data ?? Data(), as: UTF8.self)
            result.finished = true
            done.signal()
        }.resume()
        if done.wait(timeout: .now() + 15) == .timedOut { urlSession.invalidateAndCancel() }
        result.asked = delegate.timesAsked
        return result
    }
    /// [EN] A 3xx whose body arrives 300 ms after its headers, from a mapped host or not, for GET and DELETE.
    /// [CN] 3xx 的响应体在响应头之后 300 毫秒才到，分别来自已映射主机和未映射主机，GET 与 DELETE。
    func lateRedirects(_ configuration: (Bool) -> CYLCurlConfiguration) -> [(String, URLRequest)] {
        var cases: [(String, URLRequest)] = []
        for delay in [0, 300] {
            for mapped in [false, true] {
                for method in ["GET", "DELETE"] {
                    let host = mapped ? "first.cyl.test" : "127.0.0.1"
                    var request = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/late-redirect?code=303&to=/method&delay=\(delay)")!)
                    request.httpMethod = method
                    cases.append(("\(mapped ? "mapped " : "")\(method) body after \(delay) ms", request))
                }
            }
        }
        return cases
    }
    func lateConfiguration(redirection: Bool, mapped: Bool) -> CYLCurlConfiguration {
        let configuration = mapped ? mapping(["first.cyl.test": "127.0.0.1"]) : Self.patient()
        configuration.cacheEnabled = false
        configuration.enableBuiltInRedirection = redirection
        return configuration
    }
    /// [EN] Built-in redirection on: the app sees only the final response, and its delegate is not asked.
    /// [CN] 内置重定向开启：应用只收到最终响应，代理不会被询问。
    func testLateRedirectBodyWithBuiltInRedirection() throws {
        try localOnly()
        for (name, request) in lateRedirects({ _ in Self.patient() }) {
            let result = outcome(request, lateConfiguration(redirection: true, mapped: name.contains("mapped")), follows: false)
            XCTAssertTrue(result.finished, "\(name): did not end")
            XCTAssertEqual(result.status, 200, name)
            XCTAssertNil(result.error, name)
            XCTAssertEqual(result.body, "{\"method\": \"GET\"}", name)
            XCTAssertEqual(result.asked, 0, "\(name): the app was asked about a built-in redirect")
        }
    }
    /// [EN] Redirection off and the app follows: it gets the final response, and is asked once.
    /// [CN] 关闭内置重定向且应用选择跟随：收到最终响应，代理恰好被询问一次。
    func testLateRedirectBodyFollowedByTheApp() throws {
        try localOnly()
        for (name, request) in lateRedirects({ _ in Self.patient() }) {
            let result = outcome(request, lateConfiguration(redirection: false, mapped: name.contains("mapped")), follows: true)
            XCTAssertTrue(result.finished, "\(name): did not end")
            XCTAssertEqual(result.status, 200, name)
            XCTAssertNil(result.error, name)
            XCTAssertEqual(result.body, "{\"method\": \"GET\"}", name)
            XCTAssertEqual(result.asked, 1, name)
        }
    }
    /// [EN] Redirection off and the app refuses: it gets the 3xx with its body and an ending, never a hang or an empty response.
    /// [CN] 关闭内置重定向且应用拒绝：收到 3xx 及其响应体并正常结束，不会挂起，也不会是空响应。
    func testLateRedirectBodyRefusedByTheApp() throws {
        try localOnly()
        for (name, request) in lateRedirects({ _ in Self.patient() }) {
            let result = outcome(request, lateConfiguration(redirection: false, mapped: name.contains("mapped")), follows: false)
            XCTAssertTrue(result.finished, "\(name): did not end")
            XCTAssertEqual(result.status, 303, name)
            XCTAssertNil(result.error, name)
            XCTAssertEqual(result.body, "redirect body", name)
            XCTAssertEqual(result.asked, 1, name)
        }
    }
    func secondPort() throws -> Int {
        let port = Fixtures.httpbin.port! + 1
        try XCTSkipIf(status(URL(string: "http://127.0.0.1:\(port)/method")!, Self.patient()) != 200, "needs the second port of httpbin.py")
        return port
    }
    /// [EN] A body is sent again after 307/308 (and after 301/302 for PUT): libcurl can rewind it. Also through the mapped route.
    /// [CN] 307/308（PUT 还包括 301/302）重定向后请求体会重新发送：libcurl 能回退请求体。映射主机的路径同样如此。
    func testBodyIsSentAgainAfterARedirectThatKeepsIt() throws {
        try localOnly()
        let cases: [(method: String, code: Int)] = [("POST", 307), ("POST", 308), ("PUT", 301), ("PUT", 302), ("PUT", 307),
                                                    ("PATCH", 307), ("DELETE", 308)]
        for mapped in [false, true] {
            for (method, code) in cases {
                let configuration = mapped ? mapping(["first.cyl.test": "127.0.0.1"]) : Self.patient()
                configuration.cacheEnabled = false
                let host = mapped ? "first.cyl.test" : "127.0.0.1"
                var request = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/redirect-code?code=\(code)&to=/\(method.lowercased())")!)
                request.httpMethod = method
                request.httpBody = Data("payload-123".utf8)
                let result = outcome(request, configuration, follows: true)
                let name = "\(mapped ? "mapped " : "")\(method) \(code)"
                XCTAssertEqual(result.status, 200, "\(name): \(result.error ?? "")")
                XCTAssertTrue(result.body.contains("payload-123"), "\(name): \(result.body)")
            }
        }
    }
    /// [EN] A request with its own Cookie header stays at one Cookie header after a redirect that sets a cookie.
    /// [CN] 请求自带 Cookie 头时，经过设置 Cookie 的重定向后仍只有一个 Cookie 头。
    func testOwnCookieHeaderIsTheOnlyOneAfterARedirectThatSetsACookie() throws {
        try localOnly()
        defer { HTTPCookieStorage.shared.cookies?.filter { $0.name == "cylhop" }.forEach(HTTPCookieStorage.shared.deleteCookie) }
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        var request = req(onLoopback("/hop-cookie?to=/cookie-count"))
        request.setValue("own=1", forHTTPHeaderField: "Cookie")
        XCTAssertEqual(fetch(request, configuration).body, "{\"count\": 1}")
    }
    /// [EN] Authorization and Cookie stay behind when a redirect goes to another port of the same host.
    /// [CN] 重定向到同一主机的另一个端口时，不带 Authorization 与 Cookie。
    func testCredentialsStayBehindOnAnotherPort() throws {
        try localOnly()
        _ = try secondPort()
        for (name, method, mapped) in [("GET", "GET", false), ("mapped GET", "GET", true), ("DELETE", "DELETE", false)] {
            let configuration = mapped ? mapping(["first.cyl.test": "127.0.0.1"]) : Self.patient()
            configuration.cacheEnabled = false
            let host = mapped ? "first.cyl.test" : "localhost"
            var request = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/redirect-code?code=302&to=/headers&port=1")!)
            request.httpMethod = method
            request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
            request.setValue("own=1", forHTTPHeaderField: "Cookie")
            let result = fetch(request, configuration)
            XCTAssertEqual(result.status, 200, name)
            XCTAssertFalse(result.body.contains("Bearer secret"), "\(name): Authorization went to another port: \(result.body)")
            XCTAssertFalse(result.body.contains("own=1"), "\(name): Cookie went to another port: \(result.body)")
        }
    }
    /// [EN] A Host header of the caller is dropped when the redirect goes to another host.
    /// [CN] 重定向到另一个主机时，调用方自带的 Host 头不再保留。
    func testCallerHostHeaderIsDroppedOnACrossHostRedirect() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        var request = req(onLoopback("/redirect-code?code=302&to=/headers"))
        request.httpMethod = "DELETE"
        request.setValue("wrong.example", forHTTPHeaderField: "Host")
        let result = fetch(request, configuration)
        XCTAssertEqual(result.status, 200)
        XCTAssertFalse(result.body.contains("wrong.example"), result.body)
    }
    /// [EN] A client with certificate checks off, or a proxy, neither stores in nor reads from the shared response cache.
    /// [CN] 关闭证书校验或使用代理的客户端，既不写入也不读取共享响应缓存。
    func testUnsafeOrProxiedClientsDoNotShareTheResponseCache() throws {
        try localOnly()
        func body(_ url: URL, _ configuration: CYLCurlConfiguration) -> String { fetch(req(url), configuration).body }
        let port = Fixtures.httpbin.port!
        func normal() -> CYLCurlConfiguration { let c = Self.patient(); c.cacheEnabled = true; return c }
        func insecure() -> CYLCurlConfiguration { let c = normal(); c.certificateValidationEnabled = false; return c }
        func unverified() -> CYLCurlConfiguration { let c = normal(); c.domainNameVerificationEnabled = false; return c }
        for (name, other) in [("validation off", insecure), ("host name check off", unverified)] {
            let stored = URL(string: "http://127.0.0.1:\(port)/cache-count/60?\(name.prefix(4))store")!
            let first = body(stored, normal())
            XCTAssertNotEqual(body(stored, other()), first, "\(name): read what a normal client stored")
            let unchecked = URL(string: "http://127.0.0.1:\(port)/cache-count/60?\(name.prefix(4))read")!
            let second = body(unchecked, other())
            XCTAssertNotEqual(body(unchecked, normal()), second, "\(name): read what an unchecked client stored")
        }
        let proxied = normal()
        proxied.proxyServer = "http://127.0.0.1:\(port)"
        let url = URL(string: "http://nonexistent.invalid/cache-count/60?proxy")!
        XCTAssertFalse(body(url, proxied).isEmpty, "the proxy answers")
        XCTAssertTrue(body(url, normal()).isEmpty, "a client without the proxy must not get the proxy's cached answer")
    }
    /// [EN] A redirect to another scheme (file:, ftp:, gopher:) is never followed: the 3xx is the response, and no file or
    /// foreign protocol is opened. Also when libcurl follows by itself.
    /// [CN] 重定向到其他协议（file:、ftp:、gopher:）一律不跟随：3xx 本身就是响应，不会打开文件或其他协议。libcurl 自己跟随时同样如此。
    func testRedirectToAnotherSchemeIsNotFollowed() throws {
        try localOnly()
        for location in ["file:///etc/hosts", "ftp://127.0.0.1/x", "gopher://127.0.0.1:1/x"] {
            for (name, mapped, method) in [("mapped GET", true, "GET"), ("DELETE", false, "DELETE"), ("unmapped GET", false, "GET")] {
                let configuration = mapped ? mapping(["first.cyl.test": "127.0.0.1"]) : Self.patient()
                configuration.cacheEnabled = false
                let host = mapped ? "first.cyl.test" : "127.0.0.1"
                let target = location.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
                var request = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/location?code=302&to=\(target)")!)
                request.httpMethod = method
                let result = outcome(request, configuration, follows: true)
                let label = "\(name) to \(location)"
                XCTAssertFalse(result.body.contains("localhost"), "\(label): a file was read: \(result.body)")
                if method == "DELETE" || mapped {  // followed inside the protocol: the 3xx itself arrives
                    XCTAssertEqual(result.status, 302, "\(label): \(result.error ?? "")")
                    XCTAssertEqual(result.body, "location body", label)
                } else {
                    XCTAssertNotEqual(result.status, 200, label)
                }
            }
        }
    }
    /// [EN] Control for the cache tests: with the cache on, the second request for a fresh entry never reaches the server.
    /// [CN] 缓存测试的对照：开启缓存时，对新鲜条目的第二次请求不会到达服务器。
    func testFreshEntryIsServedWithoutAskingTheServer() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        let path = "/cache-count/600?\(UUID().uuidString)"
        let first = fetch(req(onLoopback(path)), configuration).body
        XCTAssertEqual(fetch(req(onLoopback(path)), configuration).body, first)
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        XCTAssertEqual(fetch(req(onLoopback("/hits?of=\(encoded)")), configuration).body, "1")
    }
    /// [EN] After a followed redirect (by libcurl, and by the protocol itself) the response carries the URL of the last hop.
    /// [CN] 跟随重定向之后（libcurl 跟随、协议自己跟随两种情况），响应带的是最后一跳的 URL。
    func testResponseURLIsTheLastHop() throws {
        try localOnly()
        for (name, configuration) in [("libcurl follows", Self.patient()), ("the protocol follows", mapping(["first.cyl.test": "127.0.0.1"]))] {
            configuration.cacheEnabled = false
            let host = name == "libcurl follows" ? "127.0.0.1" : "first.cyl.test"
            let result = outcome(req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/redirect-to?url=/method")!), configuration, follows: true)
            XCTAssertEqual(result.status, 200, name)
            XCTAssertTrue(result.url.hasSuffix("/method"), "\(name): \(result.url)")
        }
    }
    /// [EN] A Location with a space and one with a raw Latin-1 character are followed, also by the protocol itself.
    /// [CN] 含空格、以及含原始 Latin-1 字符的 Location 都会被跟随，协议自己跟随时同样如此。
    func testLocationWithASpaceOrALatin1CharacterIsFollowed() throws {
        try localOnly()
        for target in ["/method?v=a b", "/method?v=\u{e9}"] {
            for (name, configuration) in [("libcurl", Self.patient()), ("protocol", mapping(["first.cyl.test": "127.0.0.1"]))] {
                configuration.cacheEnabled = false
                let host = name == "libcurl" ? "127.0.0.1" : "first.cyl.test"
                let encoded = target.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
                let result = outcome(req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/location?code=302&to=\(encoded)")!),
                                     configuration, follows: true)
                XCTAssertEqual(result.status, 200, "\(name) \(target): \(result.error ?? "")")
            }
        }
    }
    /// [EN] A GET that libcurl follows by itself to ftp: or gopher: ends with `NSURLErrorUnsupportedURL`, and nothing
    /// connects to the target (a listener counts the connections).
    /// [CN] libcurl 自己跟随的 GET 重定向到 ftp: 或 gopher: 时以 `NSURLErrorUnsupportedURL` 结束，且不会连接目标（监听器统计连接数）。
    func testUnmappedGetRedirectToAnotherSchemeMakesNoConnection() throws {
        try localOnly()
        for scheme in ["ftp", "gopher"] {
            let listener = try ConnectionCounter()
            let configuration = Self.patient()
            configuration.cacheEnabled = false
            let target = "\(scheme)://127.0.0.1:\(listener.port)/x".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            let result = outcome(req(URL(string: "http://127.0.0.1:\(Fixtures.httpbin.port!)/location?code=302&to=\(target)")!),
                                 configuration, follows: true)
            XCTAssertEqual(result.error, "NSURLErrorDomain/\(NSURLErrorUnsupportedURL)", "\(scheme): \(result.status)")
            XCTAssertEqual(listener.connections(), 0, "\(scheme): something connected to the redirect target")
        }
    }
    /// [EN] A 3xx that an HTTP proxy sends in answer to CONNECT is no redirect of the https server, and stays an error:
    /// no response reaches the app, no cookie is stored.
    /// [CN] HTTP 代理对 CONNECT 回复的 3xx 不是 https 服务器的重定向，仍是错误：应用收不到响应，也不存 Cookie。
    func testConnectAnswerOfAProxyIsNeverARedirect() throws {
        try localOnly()
        defer { HTTPCookieStorage.shared.cookies?.filter { $0.name == "cylconnect" }.forEach(HTTPCookieStorage.shared.deleteCookie) }
        for code in [302, 407, 502] {
            for redirection in [true, false] {
                HTTPCookieStorage.shared.cookies?.filter { $0.name == "cylconnect" }.forEach(HTTPCookieStorage.shared.deleteCookie)
                let configuration = Self.patient()
                configuration.cacheEnabled = false
                configuration.enableBuiltInRedirection = redirection
                configuration.proxyServer = "http://127.0.0.1:\(Fixtures.httpbin.port!)"
                var request = req(URL(string: "https://c\(code).cyl.test/x")!)
                request.httpMethod = "DELETE"
                let result = outcome(request, configuration, follows: true)
                let name = "CONNECT \(code), redirection \(redirection)"
                XCTAssertEqual(result.status, 0, "\(name): the proxy's answer reached the app as a response: \(result.body)")
                XCTAssertNotNil(result.error, name)
                // curl 8.24.0 reports a refused CONNECT as a failed connect.
                if code != 302 { XCTAssertEqual(result.error, "NSURLErrorDomain/\(NSURLErrorCannotConnectToHost)", name) }
                XCTAssertFalse(result.body.contains("Example Domain"), "\(name): the redirect of the proxy was followed")
                XCTAssertFalse(HTTPCookieStorage.shared.cookies?.contains { $0.name == "cylconnect" } ?? false, "\(name): cookie of the proxy stored")
            }
        }
    }
    /// [EN] Redirection off, the app follows at once, and the loader thread is busy (a resolver that takes 0.4 s, 12 requests
    /// 0.3 s apart): every request reaches its target, none ends with the 303.
    /// [CN] 关闭内置重定向、应用立即跟随，且加载线程繁忙（解析器耗时 0.4 秒，12 个请求间隔 0.3 秒）：每个请求都到达目标，没有以 303 结束。
    func testRedirectsAreNotLostWhileTheLoaderThreadIsBusy() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        configuration.enableBuiltInRedirection = false
        configuration.dnsResolveHandler = { host in
            Thread.sleep(forTimeInterval: 0.4)
            return host == "first.cyl.test" ? "127.0.0.1" : nil
        }
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        let urlSession = URLSession(configuration: session, delegate: RedirectDelegate(follows: true), delegateQueue: nil)
        let url = URL(string: "http://first.cyl.test:\(Fixtures.httpbin.port!)/redirect-code?code=303&to=/method")!
        let group = DispatchGroup()
        let lock = NSLock()
        nonisolated(unsafe) var results: [String] = []
        for _ in 0..<12 {
            group.enter()
            urlSession.dataTask(with: url) { data, response, error in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                lock.lock()
                results.append("\(status) \(String(decoding: data ?? Data(), as: UTF8.self)) \((error as NSError?)?.code ?? 0)")
                lock.unlock()
                group.leave()
            }.resume()
            Thread.sleep(forTimeInterval: 0.3)
        }
        if group.wait(timeout: .now() + 120) == .timedOut { urlSession.invalidateAndCancel() }
        XCTAssertEqual(results.count, 12)
        XCTAssertEqual(results.filter { $0 == "200 {\"method\": \"GET\"} 0" }.count, 12, "\(results)")
    }
    /// [EN] A body given as a stream is sent again after a redirect that keeps it: with and without Content-Length, through
    /// the mapped route and for PATCH/DELETE, with the redirect followed inside the protocol, by the app, or by libcurl.
    /// [CN] 以流提供的请求体，在保留请求体的重定向之后会重新发送：带或不带 Content-Length，映射路径、PATCH/DELETE，
    /// 重定向由协议内部、应用或 libcurl 跟随。
    func testStreamedBodyIsSentAgainAfterARedirectThatKeepsIt() throws {
        try localOnly()
        let payload = Data("payload-123".utf8)
        let cases: [(method: String, code: Int, declared: Bool)] = [("POST", 307, true), ("POST", 308, false), ("PUT", 307, true),
                                                                  ("PATCH", 307, false), ("PATCH", 308, true), ("DELETE", 308, true), ("DELETE", 307, false)]
        for mapped in [false, true] {
            for redirection in [true, false] {
                for (method, code, declared) in cases {
                    let configuration = mapped ? mapping(["first.cyl.test": "127.0.0.1"]) : Self.patient()
                    configuration.cacheEnabled = false
                    configuration.enableBuiltInRedirection = redirection
                    let host = mapped ? "first.cyl.test" : "127.0.0.1"
                    var request = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/redirect-code?code=\(code)&to=/\(method.lowercased())")!)
                    request.httpMethod = method
                    request.httpBodyStream = InputStream(data: payload)
                    if declared { request.setValue("\(payload.count)", forHTTPHeaderField: "Content-Length") }
                    let result = outcome(request, configuration, follows: true)
                    let name = "\(mapped ? "mapped " : "")\(method) \(code) \(declared ? "with" : "without") length, redirection \(redirection)"
                    XCTAssertEqual(result.status, 200, "\(name): \(result.error ?? "")")
                    XCTAssertTrue(result.body.contains("payload-123"), "\(name): \(result.body)")
                }
            }
        }
    }
    /// [EN] A streamed body that cannot be sent again (over 8 MiB, or the 307 came before it was read) fails with
    /// NSURLErrorRequestBodyStreamExhausted: never an empty or cut body that reports success.
    /// [CN] 无法重新发送的流式请求体（超过 8 MiB，或 307 在读完之前到达）以 NSURLErrorRequestBodyStreamExhausted 失败：
    /// 不会发送空的或被截断的请求体并报告成功。
    func testStreamedBodyThatCannotBeSentAgainFails() throws {
        try localOnly()
        let exhausted = "NSURLErrorDomain/\(NSURLErrorRequestBodyStreamExhausted)"
        for mapped in [false, true] {
            for redirection in [true, false] {
                let configuration = mapped ? mapping(["first.cyl.test": "127.0.0.1"]) : Self.patient()
                configuration.cacheEnabled = false
                configuration.enableBuiltInRedirection = redirection
                let host = mapped ? "first.cyl.test" : "127.0.0.1"
                let name = "\(mapped ? "mapped " : "")redirection \(redirection)"
                // over 8 MiB, no Content-Length: the server read it all, then answers 307
                var big = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/redirect-code?code=307&to=/patch")!)
                big.httpMethod = mapped ? "PATCH" : "POST"
                big.httpBodyStream = InputStream(data: Data(repeating: 0x61, count: 9 << 20))
                let tooBig = outcome(big, configuration, follows: true)
                XCTAssertEqual(tooBig.error, exhausted, "\(name), over 8 MiB: status \(tooBig.status), \(tooBig.body.prefix(80))")
                // the 307 comes before the body was read: the whole body arrives at the target, or the request fails
                var early = req(URL(string: "http://\(host):\(Fixtures.httpbin.port!)/early-redirect")!)
                early.httpMethod = mapped ? "PATCH" : "POST"
                let size = 4 << 20
                early.httpBodyStream = InputStream(data: Data(repeating: 0x61, count: size))
                early.setValue("\(size)", forHTTPHeaderField: "Content-Length")
                let cut = outcome(early, configuration, follows: true)
                if cut.error == nil {
                    XCTAssertEqual(cut.status, 200, name)
                    XCTAssertGreaterThanOrEqual(cut.body.count, size, "\(name): a cut body was sent and reported as success")
                } else {
                    XCTAssertEqual(cut.error, exhausted, "\(name), early 307")
                }
            }
        }
    }
    /// [EN] A 307 to a server that sends its 200 headers first and reads the body after 0.5 s: the whole body arrives (about
    /// 4 MiB, with and without Content-Length), libcurl follows by itself and rewinds, so the copy must stay while it is sent.
    /// [CN] 307 之后目标服务器先发 200 响应头，0.5 秒后才读取请求体：整个请求体（约 4 MiB，带或不带 Content-Length）都必须到达。
    /// libcurl 自己跟随并回退，所以发送期间副本不能被释放。
    func testBodyIsCompleteWhenTheTargetAnswersBeforeItReadsIt() throws {
        try localOnly()
        let size = 4 << 20
        // (method, status, first route): the early route answers before it read the body, so the copy is partial
        let cases: [(String, Int, String)] = [("POST", 307, "redirect-code"), ("PUT", 308, "redirect-code"), ("PUT", 301, "redirect-code"),
                                              ("PUT", 302, "redirect-code"), ("POST", 307, "early-redirect")]
        for (method, code, route) in cases {
            for declared in [true, false] {
                let configuration = Self.patient()
                configuration.cacheEnabled = false
                let first = route == "redirect-code" ? "redirect-code?code=\(code)&to=/read-late" : "early-redirect?to=/read-late"
                var request = req(onLoopback("/\(first)"))
                request.httpMethod = method
                request.httpBodyStream = InputStream(data: Data(repeating: 0x61, count: size))
                if declared { request.setValue("\(size)", forHTTPHeaderField: "Content-Length") }
                let result = outcome(request, configuration, follows: true)
                let name = "\(method) \(code) via \(route) \(declared ? "with" : "without") length"
                XCTAssertEqual(result.status, 200, "\(name): \(result.error ?? "")")
                XCTAssertNil(result.error, name)
                XCTAssertEqual(result.body, String(format: "%012d", size), "\(name): the body was cut")
            }
        }
    }
    /// [EN] The target of a redirect answers 413 early and closes, its body 0.3 s later: the whole answer arrives, not curl error 26.
    /// [CN] 重定向目标提前回复 413 并关闭连接，其响应体晚 0.3 秒到：完整的回复必须到达，而不是 curl 错误 26。
    func testEarlyErrorOfTheRedirectTargetArrivesWhole() throws {
        try localOnly()
        let size = 4 << 20
        for declared in [true, false] {
            let configuration = Self.patient()
            configuration.cacheEnabled = false
            var request = req(onLoopback("/redirect-code?code=307&to=/early-413"))
            request.httpMethod = "PUT"
            request.httpBodyStream = InputStream(data: Data(repeating: 0x61, count: size))
            if declared { request.setValue("\(size)", forHTTPHeaderField: "Content-Length") }
            let result = outcome(request, configuration, follows: true)
            let name = declared ? "with length" : "without length"
            XCTAssertEqual(result.status, 413, "\(name): \(result.error ?? "")")
            XCTAssertEqual(result.body, "too large", name)
        }
    }
    /// [EN] A redirect of a request that sends no body (GET or HEAD with a stream, Content-Length 0) is followed: its stream was never read.
    /// [CN] 不发送请求体的请求（带流的 GET、HEAD，Content-Length 为 0）的重定向照常跟随：它的流从未被读取。
    func testRedirectOfARequestWithAnUnreadStreamIsFollowed() throws {
        try localOnly()
        for (method, code, path) in [("GET", 302, "/method"), ("POST", 307, "/post")] {
            for redirection in [true, false] {
                let configuration = mapping(["first.cyl.test": "127.0.0.1"])
                configuration.cacheEnabled = false
                configuration.enableBuiltInRedirection = redirection
                var request = req(URL(string: "http://first.cyl.test:\(Fixtures.httpbin.port!)/redirect-code?code=\(code)&to=\(path)")!)
                request.httpMethod = method
                request.httpBodyStream = InputStream(data: Data())
                request.setValue("0", forHTTPHeaderField: "Content-Length")
                let result = outcome(request, configuration, follows: true)
                XCTAssertEqual(result.status, 200, "\(method) \(code), redirection \(redirection): \(result.error ?? "")")
            }
        }
    }
    /// [EN] The redirect limit: the app gets NSURLErrorHTTPTooManyRedirects, and the metrics observer hears exactly one failure.
    /// [CN] 重定向次数上限：应用收到 NSURLErrorHTTPTooManyRedirects，指标观察者恰好收到一次失败。
    func testRedirectLimitIsReportedToMetricsObservers() throws {
        try localOnly()
        let configuration = mapping(["first.cyl.test": "127.0.0.1"])
        configuration.cacheEnabled = false
        let lock = NSLock()
        nonisolated(unsafe) var calls: [(Bool, Int)] = []
        configuration.transactionMetricsObserver = { _, success, error, _ in
            lock.lock(); calls.append((success, (error as NSError?)?.code ?? 0)); lock.unlock()
        }
        let result = outcome(req(URL(string: "http://first.cyl.test:\(Fixtures.httpbin.port!)/loop")!), configuration, follows: true)
        XCTAssertEqual(result.error, "NSURLErrorDomain/\(NSURLErrorHTTPTooManyRedirects)")
        lock.lock(); let seen = calls; lock.unlock()
        XCTAssertEqual(seen.filter { !$0.0 }.count, 1, "\(seen)")
        XCTAssertEqual(seen.last?.1, NSURLErrorHTTPTooManyRedirects, "\(seen)")
    }
    /// [EN] A partial response (206) is never stored, and a request with `Range` neither reads the cache nor writes it: another
    /// range, and a request for the whole file, get their own answer.
    /// [CN] 206 部分响应从不存储，带 `Range` 的请求既不读也不写缓存：其他区间与整文件请求得到各自的响应。
    func testPartialResponsesAreNotCached() throws {
        try localOnly()
        let url = onLoopback("/ranged?\(UUID().uuidString)")
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        func get(_ range: String?) -> (status: Int, body: String) {
            var request = req(url)
            if let range { request.setValue("bytes=\(range)", forHTTPHeaderField: "Range") }
            let result = fetch(request, configuration)
            return (result.status, result.body)
        }
        XCTAssertEqual(get("0-2").body, "abc")
        let second = get("3-5")
        XCTAssertEqual(second.status, 206)
        XCTAssertEqual(second.body, "def", "another range got the stored first range")
        let whole = get(nil)
        XCTAssertEqual(whole.status, 200)
        XCTAssertEqual(whole.body, "abcdef", "a request for the whole file got a stored part")
    }
    /// [EN] `cachePolicy`: a reload policy skips the stored answer, `returnCacheDataDontLoad` answers from the cache or fails
    /// with NSURLErrorResourceUnavailable; a plain second request is a cache hit (positive control).
    /// [CN] `cachePolicy`：reload 策略跳过已存响应，`returnCacheDataDontLoad` 只用缓存、没有则以 NSURLErrorResourceUnavailable 失败；
    /// 普通的第二个请求命中缓存（正向对照）。
    func testCachePolicyIsHonoured() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        let tag = UUID().uuidString
        let url = onLoopback("/cache-count/600?\(tag)")
        func body(_ policy: URLRequest.CachePolicy, _ target: URL = url) -> Outcome {
            var request = req(target)
            request.cachePolicy = policy
            return outcome(request, configuration, follows: true, urlCache: URLCache.shared)
        }
        let first = body(.useProtocolCachePolicy).body
        XCTAssertEqual(body(.useProtocolCachePolicy).body, first, "a second plain request must be a cache hit")
        XCTAssertEqual(body(.returnCacheDataDontLoad).body, first, "returnCacheDataDontLoad must answer from the stored entry")
        let reloaded = body(.reloadIgnoringLocalCacheData).body
        XCTAssertNotEqual(reloaded, first, "reloadIgnoringLocalCacheData was answered from the cache")
        let cacheOnly = body(.returnCacheDataDontLoad)
        XCTAssertEqual(cacheOnly.body, reloaded, "returnCacheDataDontLoad must answer from the cache (the reload was stored): \(cacheOnly)")
        let unknown = body(.returnCacheDataDontLoad, onLoopback("/cache-count/600?never-\(tag)"))
        XCTAssertEqual(unknown.error, "NSURLErrorDomain/\(NSURLErrorResourceUnavailable)")
    }
    /// [EN] An answer with `Vary: Cookie` is not stored: the cookies are not a request header the entry could be matched by.
    /// [CN] `Vary: Cookie` 的响应不存储：Cookie 不在请求头里，缓存条目无法据此匹配。
    func testVaryCookieAnswersAreNotCached() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        let url = onLoopback("/vary-cookie?\(UUID().uuidString)")
        let first = fetch(req(url), configuration).body
        let second = fetch(req(url), configuration).body
        XCTAssertNotEqual(first, second, "the answer of one user was given to the next one from the cache")
    }
    /// [EN] `*` among several names of `Vary` is as good as `Vary: *`: the answer is not stored.
    /// [CN] `Vary` 的多个名称中含 `*` 与 `Vary: *` 相同：响应不存储。
    func testVaryStarAmongSeveralNamesIsNotCached() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        let url = onLoopback("/vary-star?\(UUID().uuidString)")
        XCTAssertNotEqual(fetch(req(url), configuration).body, fetch(req(url), configuration).body, "served from the cache")
    }
    /// [EN] `returnCacheDataDontLoad` answers with a stale entry that has an ETag, without asking the server again.
    /// [CN] `returnCacheDataDontLoad` 用带 ETag 的过期条目回答，不再询问服务器。
    func testDontLoadAnswersWithAStaleEntryThatHasAnETag() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        let path = "/stale-etag?\(UUID().uuidString)"
        let url = onLoopback(path)
        let first = outcome(req(url), configuration, follows: true, urlCache: URLCache.shared).body
        Thread.sleep(forTimeInterval: 2.2)
        var offline = req(url)
        offline.cachePolicy = .returnCacheDataDontLoad
        let result = outcome(offline, configuration, follows: true, urlCache: URLCache.shared)
        XCTAssertEqual(result.body, first, result.error ?? "")
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        XCTAssertEqual(fetch(req(onLoopback("/hits?of=\(encoded)")), configuration).body, "1", "the server was asked again")
    }
    /// [EN] A body stream that fails while it is read ends the request with its error, not with -999.
    /// [CN] 请求体流在读取时出错，请求以该错误结束，而不是 -999。
    func testBodyStreamReadFailureIsReported() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        var request = req(onLoopback("/post"))
        request.httpMethod = "POST"
        request.httpBodyStream = FailingStream()
        let result = outcome(request, configuration, follows: true)
        XCTAssertNotNil(result.error)
        XCTAssertNotEqual(result.error, "NSURLErrorDomain/\(NSURLErrorCancelled)", "the stream's failure was reported as a cancel")
    }
    /// [EN] A 304 whose header names are lower case (HTTP/2 style) still updates the stored entry: the next request is a hit.
    /// [CN] 304 的头名为小写（HTTP/2 风格）时同样更新缓存条目：下一个请求直接命中。
    func testLowerCaseHeadersOfA304UpdateTheEntry() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = true
        let path = "/reval-lower?\(UUID().uuidString)"
        for _ in 0 ..< 3 { XCTAssertEqual(fetch(req(onLoopback(path)), configuration).body, "body") }
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        XCTAssertEqual(fetch(req(onLoopback("/hits?of=\(encoded)")), configuration).body, "2",
                       "request 1 stores, request 2 revalidates (304, max-age=600), request 3 is a hit")
    }
    /// [EN] A 3xx whose Location is empty is the response itself, not a redirect.
    /// [CN] Location 为空的 3xx 本身就是响应，不是重定向。
    func testEmptyLocationIsNoRedirect() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        let result = outcome(req(onLoopback("/empty-location?code=302")), configuration, follows: true)
        XCTAssertEqual(result.status, 302)
        XCTAssertEqual(result.body, "empty location body")
        XCTAssertNil(result.error)
    }
    /// [EN] A resolver set while a request waits for its response headers does not make both libcurl and the URL loading
    /// system follow the redirect.
    /// [CN] 请求等待响应头期间设置了域名解析器，不会让 libcurl 和 URL 加载系统同时跟随重定向。
    func testResolverSetDuringARequestDoesNotFollowTwice() throws {
        try localOnly()
        let saved = CYLCurlProtocol.defaultConfiguration()
        defer { CYLCurlProtocol.setDefaultConfiguration(saved) }
        let defaults = Self.patient()
        defaults.cacheEnabled = false
        CYLCurlProtocol.setDefaultConfiguration(defaults)
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session)
        let delegate = RedirectDelegate(follows: true)
        let urlSession = URLSession(configuration: session, delegate: delegate, delegateQueue: nil)
        let done = expectation(description: "ended")
        nonisolated(unsafe) var result = Outcome()
        urlSession.dataTask(with: req(onLoopback("/late-redirect?code=303&to=/method&delay=0&wait=800"))) { data, response, error in
            result.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            result.body = String(decoding: data ?? Data(), as: UTF8.self)
            result.error = (error as NSError?).map { "\($0.domain)/\($0.code)" }
            done.fulfill()
        }.resume()
        Thread.sleep(forTimeInterval: 0.3)
        CYLCurlProtocol.setDNSResolver(Loopback.self)
        wait(for: [done], timeout: 20)
        XCTAssertEqual(result.status, 200, result.error ?? "")
        XCTAssertEqual(result.body, "{\"method\": \"GET\"}")
        XCTAssertEqual(delegate.timesAsked, 0, "libcurl followed it; the app was not asked")
    }
    /// [EN] PATCH without a body but with `Content-Length: 0` sends that header.
    /// [CN] 没有 body 但带 `Content-Length: 0` 的 PATCH 会发送该头。
    func testPatchWithContentLengthZeroSendsIt() throws {
        try localOnly()
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        var request = req(onLoopback("/headers"))
        request.httpMethod = "PATCH"
        request.setValue("0", forHTTPHeaderField: "Content-Length")
        XCTAssertTrue(fetch(request, configuration).body.contains("\"Content-Length\": \"0\""))
    }
    /// [EN] A cookie set by a host reached by IP address with a Host header is sent back with that Host header.
    /// [CN] 用 IP 地址加 Host 头访问时，服务器设置的 Cookie 在带同一 Host 头的下一个请求中会发回。
    func testCookiesFollowTheHostHeader() throws {
        try localOnly()
        defer { HTTPCookieStorage.shared.cookies?.filter { $0.name == "cylhostc" }.forEach(HTTPCookieStorage.shared.deleteCookie) }
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        var request = req(onLoopback("/cookies/set/cylhostc/1"))
        request.setValue("api.cyl.test", forHTTPHeaderField: "Host")
        _ = fetch(request, configuration)
        var again = req(onLoopback("/cookies"))
        again.setValue("api.cyl.test", forHTTPHeaderField: "Host")
        let result = fetch(again, configuration)
        XCTAssertTrue(result.body.contains("cylhostc"), result.body)
    }
    /// [EN] `httpShouldHandleCookies = false`: no stored cookie is sent and the cookies of the answer are not stored.
    /// [CN] `httpShouldHandleCookies = false`：不发送已存 Cookie，响应设置的 Cookie 也不存储。
    func testHttpShouldHandleCookiesFalseSendsAndStoresNothing() throws {
        try localOnly()
        defer { HTTPCookieStorage.shared.cookies?.filter { $0.name.hasPrefix("cylnoc") }.forEach(HTTPCookieStorage.shared.deleteCookie) }
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        let name = "cylnoc\(Int.random(in: 0 ..< 1_000_000))"
        _ = fetch(req(onLoopback("/cookies/set/\(name)/1")), configuration)  // stored
        var off = req(onLoopback("/cookies"))
        off.httpShouldHandleCookies = false
        XCTAssertFalse(fetch(off, configuration).body.contains(name), "a stored cookie was sent")
        XCTAssertTrue(fetch(req(onLoopback("/cookies")), configuration).body.contains(name), "the control request has no cookie")
        var setting = req(onLoopback("/cookies/set/\(name)b/1"))
        setting.httpShouldHandleCookies = false
        _ = fetch(setting, configuration)
        XCTAssertFalse(fetch(req(onLoopback("/cookies")), configuration).body.contains("\(name)b"), "the answer's cookie was stored")
    }
    /// [EN] A mapping to an IPv6 address, and an IPv6 literal in the URL, work.
    /// [CN] 映射到 IPv6 地址，以及 URL 中的 IPv6 字面量，都能正常工作。
    func testIPv6MappingAndLiteral() throws {
        try localOnly()
        let port = Fixtures.httpbin.port!
        XCTAssertEqual(status(URL(string: "http://v6.cyl.test:\(port)/")!, mapping(["v6.cyl.test": "::1"])), 200)
        XCTAssertEqual(status(URL(string: "http://[::1]:\(port)/")!, mapping(["::1": "192.0.2.1"])), 200,
                       "an IP literal needs no mapping")
    }
    /// [EN] Several addresses over TLS: a dead first address, a live second one.
    /// [CN] 多个地址走 TLS：第一个不可达，第二个可达。
    func testSeveralAddressesOverTLS() throws {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs the TLS server of scripts/verify-ios/unit.sh")
        let configuration = mapping(["api.cyl.test": "192.0.2.1,127.0.0.1"])
        configuration.connectTimeoutInterval = 8
        configuration.caFilePath = folder! + "/ca.pem"
        configuration.cacheEnabled = false
        XCTAssertEqual(status(URL(string: "https://api.cyl.test:18443/tls")!, configuration), 200)
    }
    /// [EN] A CA file libcurl cannot read (curl error 77) ends as a certificate error of the URL loading system, and the
    /// libcurl code stays in the underlying error.
    /// [CN] libcurl 无法读取的 CA 文件（curl 错误 77）以 URL 加载系统的证书错误结束，libcurl 错误码保留在 underlying 错误中。
    func testUnreadableCAFileIsACertificateError() throws {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs the TLS server of scripts/verify-ios/unit.sh")
        let configuration = mapping(["api.cyl.test": "127.0.0.1"])
        configuration.caFilePath = folder! + "/missing-ca.pem"
        configuration.cacheEnabled = false
        let result = outcome(req(URL(string: "https://api.cyl.test:18443/tls")!), configuration, follows: true)
        XCTAssertEqual(result.error, "NSURLErrorDomain/\(NSURLErrorServerCertificateUntrusted)")
    }
    /// [EN] Header lines without a space after the colon, or in Latin-1, are kept.
    /// [CN] 冒号后没有空格、或使用 Latin-1 编码的响应头会被保留。
    func testRawHeaderLines() throws {
        try localOnly()
        let result = fetch(req(Fixtures.httpbin("raw-headers")), Self.patient())
        XCTAssertEqual(result.headers["X-No-Space"] as? String, "tight")
        XCTAssertEqual(result.headers["X-Latin1"] as? String, "caf\u{e9}")
    }
    /// [EN] A custom method sends its body with a Content-Length, PATCH included.
    /// [CN] 自定义方法带 Content-Length 发送 body，PATCH 也一样。
    func testBodiesOfPatchAndCustomMethods() throws {
        try localOnly()
        for method in ["PATCH", "QUERY"] {
            let configuration = Self.patient()
            configuration.cacheEnabled = false
            var request = req(Fixtures.httpbin("headers"))
            request.httpMethod = method
            request.httpBody = Data("body-\(method)".utf8)
            let result = fetch(request, configuration)
            XCTAssertTrue(result.body.contains("body-\(method)"), "\(method): \(result.body)")
            XCTAssertTrue(result.body.contains("\"Content-Length\": \"\(("body-" + method).utf8.count)\""), "\(method): \(result.body)")
        }
    }
    /// [EN] A client with a mapping, CA or pinning does not use the shared response cache.
    /// [CN] 设置了映射、CA 或公钥固定的客户端不使用共享响应缓存。
    func testAMappedClientDoesNotShareTheResponseCache() throws {
        try localOnly()
        let port = Fixtures.httpbin.port!
        let url = URL(string: "http://cache.cyl.test:\(port)/cache/60")!
        XCTAssertEqual(status(url, mapping(["cache.cyl.test": "127.0.0.1"])), 200)
        XCTAssertNotEqual(status(url, mapping(["cache.cyl.test": "192.0.2.1"])), 200, "the answer of another route must not come from the cache")
    }
    /// [EN] Status of `url` through a session with this configuration, or the negative error code.
    /// [CN] 按此配置请求 `url`，返回状态码；失败时返回负的错误码。
    func status(_ url: URL, _ configuration: CYLCurlConfiguration) -> Int {
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        let done = expectation(description: url.absoluteString)
        nonisolated(unsafe) var status = 0
        URLSession(configuration: session).dataTask(with: url) { _, response, error in
            status = (response as? HTTPURLResponse)?.statusCode ?? (error as NSError?)?.code ?? 0
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
        return status
    }
    final class Loopback: NSObject, CYLCurlProtocolDNSResolver {
        static func resolveDomain(_: String) -> String? { "127.0.0.1" }
    }
    /// [EN] `verify-ios/server.py` with the throwaway root of `make-cert.sh` (unit.sh). [CN] 本机 TLS 服务器与临时根证书。
    func testCustomCAAndPublicKeyPinning() throws {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs the TLS server of scripts/verify-ios/unit.sh")
        let url = URL(string: "https://api.cyl.test:18443/tls")!
        func configured(ca: Bool, pin: String? = nil) -> CYLCurlConfiguration {
            let configuration = Self.patient()
            configuration.dnsResolver = Loopback.self
            configuration.cacheEnabled = false
            if ca { configuration.caFilePath = folder! + "/ca.pem" }
            if let pin { configuration.publicKeyPinningKeyPath = folder! + "/" + pin }
            return configuration
        }
        XCTAssertLessThan(status(url, configured(ca: false)), 0, "an unknown root must be refused")
        XCTAssertEqual(status(url, configured(ca: true)), 200)
        XCTAssertEqual(status(url, configured(ca: true, pin: "leaf.pub")), 200)
        // The root's key is not the server's key: the pin must refuse the connection.
        // wrong.pub is the real public key of the root (unit.sh made it): a valid key that is not the server's.
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder! + "/wrong.pub"))
        XCTAssertLessThan(status(url, configured(ca: true, pin: "wrong.pub")), 0, "another key must be refused")
    }
    /// [EN] The local server answers a proxy request, so a name that does not resolve gets a response through it.
    /// [CN] 本机服务器可当代理应答：解析不了的域名经代理也能得到响应。
    func testProxyServer() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let url = URL(string: "http://nonexistent.invalid/headers")!
        let configuration = Self.patient()
        configuration.cacheEnabled = false
        XCTAssertLessThan(status(url, configuration), 0)
        configuration.proxyServer = "http://127.0.0.1:\(Fixtures.httpbin.port!)"
        XCTAssertEqual(status(url, configuration), 200)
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

/// A body stream whose first read fails.
private final class FailingStream: InputStream, @unchecked Sendable {
    private var status = Stream.Status.notOpen
    override func open() { status = .open }
    override func close() { status = .closed }
    override var streamStatus: Stream.Status { status }
    override var streamError: Error? { status == .error ? NSError(domain: "CYLTest", code: 7) : nil }
    override var hasBytesAvailable: Bool { true }
    override func read(_ buffer: UnsafeMutablePointer<UInt8>, maxLength len: Int) -> Int {
        status = .error
        return -1
    }
    override func getBuffer(_ buffer: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, length len: UnsafeMutablePointer<Int>) -> Bool { false }
}

/// A listener on a free loopback port that counts the connections made to it.
private final class ConnectionCounter {
    private let descriptor: Int32
    let port: Int
    init() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(descriptor, 16) == 0 else { close(descriptor); throw URLError(.cannotConnectToHost) }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(descriptor, $0, &length) }
        }
        self.descriptor = descriptor
        port = Int(UInt16(bigEndian: address.sin_port))
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
    }
    deinit { close(descriptor) }
    /// The connections made so far (they wait in the backlog until they are accepted here).
    func connections() -> Int {
        var count = 0
        while true {
            let client = accept(descriptor, nil, nil)
            if client < 0 { return count }
            close(client)
            count += 1
        }
    }
}
#endif
