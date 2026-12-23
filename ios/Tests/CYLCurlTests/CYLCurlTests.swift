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
        if Fixtures.isLive { _ = send(req(Fixtures.expiredCertificate), tag: "badssl") }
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
    func testResolverPinsAddress() throws {
        try XCTSkipUnless(Fixtures.isLive, "needs a public HTTPS host: CYL_TEST_LIVE=1")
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
    /// [EN] A redirect from a mapped host to another host works. The mapping is for the host of the first request only:
    /// libcurl resolves the redirect target by the system DNS, not by this configuration's mapping.
    /// [CN] 从已映射主机重定向到另一个主机可以正常完成。映射只针对第一次请求的主机，重定向目标由系统 DNS 解析。
    func testRedirectFromAMappedHost() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let url = URL(string: "http://first.cyl.test:\(Fixtures.httpbin.port!)/redirect-to?url=/")!
        XCTAssertEqual(status(url, mapping(["first.cyl.test": "127.0.0.1"])), 200)
        XCTAssertEqual(status(url, mapping(["first.cyl.test": "127.0.0.1,192.0.2.1"])), 200)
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
        try Data(contentsOf: URL(fileURLWithPath: folder! + "/ca.pem")).write(to: URL(fileURLWithPath: folder! + "/wrong.pub"))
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
#endif
