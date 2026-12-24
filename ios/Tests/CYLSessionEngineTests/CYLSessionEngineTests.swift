// [EN] `SessionConfiguration.engine`: Cronet stays the default; `.libcurl` is opt-in. The requests go to
// scripts/verify-ios/httpbin.py (verify-ios/unit.sh starts it; `TEST_RUNNER_CYL_TEST_HTTPBIN` names it).
// [CN] `SessionConfiguration.engine`：默认仍是 Cronet，`.libcurl` 需主动选择。请求发往本机 httpbin.py（unit.sh 会启动）。
@_spi(CYLCURLNetworking) import CYLCronet
import CYLCurl
@_spi(CYLCURLNetworking) import CYLCURLNetworking
@_spi(CYLCURLNetworking) import CYLNetworkEngine
import XCTest

private final class CYLCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

final class CYLSessionEngineTests: XCTestCase {
    private let base = URL(string: ProcessInfo.processInfo.environment["CYL_TEST_HTTPBIN"] ?? "http://localhost:8080/")!

    // [EN] The `testLibcurl…` tests use the libcurl engine, which a build with only the Cronet trait leaves out (unit.sh with
    // CYL_TRAITS=Cronet): they skip there. [CN] `testLibcurl…` 用例需要 libcurl 引擎，仅 Cronet trait 的构建不含它：此时跳过。
    override func setUpWithError() throws {
        try super.setUpWithError()
        if name.contains(" testLibcurl") {
            try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl", "needs the libcurl trait")
        }
    }

    private func url(_ path: String) -> URL { URL(string: path, relativeTo: base)!.absoluteURL }

    private func session(cookies: Bool = true) -> Session {
        var configuration = SessionConfiguration()
        configuration.engine = .libcurl
        configuration.httpShouldSetCookies = cookies
        configuration.httpCookieStorage = cookies ? .shared : nil
        return Session(configuration: configuration)
    }

    /// [EN] `timeoutIntervalForRequest` is an idle time: an upload that sends for longer than it, with bytes flowing, is not timed out.
    /// [CN] `timeoutIntervalForRequest` 是空闲时间：持续有数据在发送的上传，即使总时长超过它也不会超时。
    func uploadLongerThanTheIdleTimeout(_ engine: SessionConfiguration.Engine) async -> (status: Int?, error: Error?, body: String?, seconds: TimeInterval) {
        var configuration = SessionConfiguration()
        configuration.engine = engine
        configuration.timeoutIntervalForRequest = 3
        let started = Date()
        let response = await Session(configuration: configuration)
            .upload(Data(repeating: 0x61, count: 16 << 20), to: url("/slow-sink")).serializingString().response
        return (response.response?.statusCode, response.error, response.value, Date().timeIntervalSince(started))
    }
    func testLibcurlUploadLongerThanTheIdleTimeoutIsNotTimedOut() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let result = await uploadLongerThanTheIdleTimeout(.libcurl)
        XCTAssertNil(result.error, "after \(result.seconds) s: \(String(describing: result.error))")
        XCTAssertEqual(result.body, String(format: "%012d", 16 << 20))
        XCTAssertGreaterThan(result.seconds, 3, "the upload was meant to take longer than the idle timeout")
    }
    func testCronetUploadLongerThanTheIdleTimeoutIsNotTimedOut() async throws {
        let result = await uploadLongerThanTheIdleTimeout(.cronet)
        XCTAssertNil(result.error, "after \(result.seconds) s: \(String(describing: result.error))")
        XCTAssertEqual(result.body, String(format: "%012d", 16 << 20))
        XCTAssertGreaterThan(result.seconds, 3, "the upload was meant to take longer than the idle timeout")
    }

    func testCronetIsTheDefault() {
        XCTAssertEqual(SessionConfiguration().engine, .cronet)
        XCTAssertEqual(SessionConfiguration.default.engine, .cronet)
        XCTAssertEqual(Session.default.configuration.engine, .cronet)
    }

    func testLibcurlGet() async {
        let response = await session().request(url("/")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.response?.statusCode, 200)
        XCTAssertEqual(response.value, "<title>Example Domain</title>")
    }

    func testLibcurlPostSendsTheBody() async {
        let uploaded = await session().upload(Data("hello-session-body".utf8), to: url("/post")).serializingString().response
        XCTAssertNil(uploaded.error)
        XCTAssertTrue(uploaded.value?.contains("hello-session-body") == true, uploaded.value ?? "nil")
        let encoded = await session().request(url("/post"), method: .post, parameters: ["a": "b"],
                                              encoding: URLEncoding.httpBody).serializingString().response
        XCTAssertTrue(encoded.value?.contains("a=b") == true, encoded.value ?? "nil")
    }

    /// [EN] As with Cronet, a body without a `Content-Type` goes out as `application/octet-stream`.
    /// [CN] 与 Cronet 一致：没有 `Content-Type` 的请求体以 `application/octet-stream` 发送。
    func testLibcurlBodyWithoutContentTypeIsOctetStream() async {
        let response = await session().upload(Data("raw".utf8), to: url("/post")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertTrue(response.value?.contains("\"Content-Type\": \"application/octet-stream\"") == true, response.value ?? "nil")
    }

    /// [EN] A GET with a body fails with a clear error: the URL loading system would send it without the body.
    /// [CN] 带请求体的 GET 以明确的错误失败：URL 加载系统会丢掉请求体再发送。
    func testLibcurlGetWithABodyFails() async {
        for method in [HTTPMethod.get, .head] {
            let response = await session().upload(Data("raw".utf8), to: url("/post"), method: method).serializingString().response
            XCTAssertNotNil(response.error, "\(method): the body must not be dropped silently")
            XCTAssertEqual((response.error?.underlyingError as NSError?)?.code, NSURLErrorUnsupportedURL, "\(method)")
            XCTAssertNil(response.value)
        }
    }

    /// [EN] An empty body gets the default `Content-Type` too (as with Cronet).
    /// [CN] 空请求体同样得到默认的 `Content-Type`（与 Cronet 一致）。
    func testLibcurlEmptyBodyIsOctetStream() async {
        let response = await session().upload(Data(), to: url("/post")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertTrue(response.value?.contains("\"Content-Type\": \"application/octet-stream\"") == true, response.value ?? "nil")
    }

    /// [EN] A body stream that fails while it is read fails the request on both engines (no cut body goes out).
    /// [CN] 请求体流读取失败时，两种引擎的请求都失败（不会发送被截断的请求体）。
    func testBodyStreamThatFailsFailsTheRequest() async {
        for engine in [SessionConfiguration.Engine.libcurl, .cronet] {
            var configuration = SessionConfiguration()
            configuration.engine = engine
            var request = URLRequest(url: url("/post"))
            request.httpMethod = "POST"
            request.httpBodyStream = InputStream(fileAtPath: "/nonexistent/cyl-body")
            let response = await Session(configuration: configuration).request(request).serializingString().response
            XCTAssertNotNil(response.error, "\(engine): the request went out with an empty body")
        }
    }

    /// Three requests of one `.libcurl` Session over HTTP/2: `spoil` leaves a connection on which every further stream
    /// fails, the second request shows that, the third must have a new connection.
    private func checkSpoiledConnection(_ spoil: String, _ failure: (Int) -> Bool, limit: TimeInterval) async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs the HTTP/2 server of scripts/verify-ios/unit.sh")
        let engine = CYLNetworkEngine.current.makeConfiguration()
        engine.caFilePath = folder! + "/ca.pem"
        try CYLNetworkEngine.current.configure(engine)
        defer { try? CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration()) }
        let session = timedOutSession(limit)
        func get(_ path: String) async -> (status: Int?, error: Int?) {
            let response = await session.request(URL(string: "https://localhost:19448/\(path)")!).serializingString().response
            return (response.response?.statusCode, (response.error?.underlyingError as NSError?)?.code)
        }
        let first = await get(spoil)
        XCTAssertEqual(first.status, 200, "error \(String(describing: first.error))")
        let second = await get("hello")
        XCTAssertTrue(second.error.map(failure) == true, "the second request: \(second)")
        let third = await get("hello")
        XCTAssertEqual(third.status, 200, "the third request, error \(String(describing: third.error))")
    }

    /// The connection dies without a reset; the Session ends the request with its own timer.
    func testLibcurlSessionDoesNotReuseADeadConnectionAfterItsTimeout() async throws {
        try await checkSpoiledConnection("deaf", { $0 == NSURLErrorTimedOut }, limit: 2)
    }

    /// A server that resets every further stream of one connection.
    func testLibcurlDoesNotReuseAConnectionAfterAStreamReset() async throws {
        try await checkSpoiledConnection("sour", { $0 != NSURLErrorTimedOut }, limit: 20)
    }

    /// The URL loading system holds back the first bytes of text/plain: the answer is healthy all the same.
    func testLibcurlDoesNotTimeOutASlowPlainTextAnswer() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let response = await timedOutSession(2).request(url("/drip-plain")).serializingString().response
        XCTAssertNil(response.error, "\(String(describing: response.error))")
        XCTAssertEqual(response.value, "drips")
    }

    func testLibcurlPostWithoutABodyNamesNoContentType() async {
        let response = await session().request(url("/post"), method: .post).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertFalse(response.value?.contains("\"Content-Type\"") ?? true, response.value ?? "nil")
    }

    /// A server that compresses, then cuts the range: only an identity answer gives the asked bytes.
    func testLibcurlRangeRequestAsksForNoEncoding() async throws {
        let response = await session().request(url("/range-gzip"), headers: ["Range": "bytes=100-199"]).serializingData().response
        XCTAssertNil(response.error, "\(String(describing: response.error))")
        XCTAssertEqual(response.value, Data((100...199).map { UInt8($0) }))
    }

    /// Authorization of nobody else's business here: a Host header of the caller is for the first origin only.
    func testARedirectToAnotherPortOrSchemeDropsTheHostHeader() throws {
        var request = URLRequest(url: URL(string: "http://example.test/a")!)
        request.setValue("name.example.test", forHTTPHeaderField: "Host")
        let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil)!
        for (target, kept) in [("/b", true), ("http://example.test:80/b", true), ("http://example.test:81/b", false), ("https://example.test/b", false)] {
            let next = try XCTUnwrap(CYLHop.redirected(request, after: response, to: target))
            XCTAssertEqual(next.value(forHTTPHeaderField: "Host") != nil, kept, target)
        }
    }

    /// A body given as a stream is read once and sent again after a 307, on both engines.
    func testAStreamBodySurvivesARedirect() async {
        for engine in [SessionConfiguration.Engine.libcurl, .cronet] {
            var configuration = SessionConfiguration()
            configuration.engine = engine
            var parts = URLComponents(url: url("/location"), resolvingAgainstBaseURL: false)!
            parts.queryItems = [URLQueryItem(name: "code", value: "307"), URLQueryItem(name: "to", value: "/post")]
            var request = URLRequest(url: parts.url!)
            request.httpMethod = "POST"
            request.httpBodyStream = InputStream(data: Data("stream-body".utf8))
            let response = await Session(configuration: configuration).request(request).serializingString().response
            XCTAssertNil(response.error, "\(engine): \(String(describing: response.error))")
            XCTAssertTrue(response.value?.contains("stream-body") == true, "\(engine): \(response.value ?? "nil")")
        }
    }

    func testAHeaderWithALineBreakIsRefusedOnBothEngines() async {
        for engine in [SessionConfiguration.Engine.libcurl, .cronet] {
            var configuration = SessionConfiguration()
            configuration.engine = engine
            var request = URLRequest(url: url("/headers"))
            request.setValue("1", forHTTPHeaderField: "X-A: 1\r\nX-Injected")
            let response = await Session(configuration: configuration).request(request).serializingString().response
            XCTAssertNotNil(response.error, "\(engine): \(response.value ?? "nil")")
        }
    }

    func testLibcurlHeaderReachesTheServer() async {
        let response = await session().request(url("/headers"), headers: ["X-Cyl": "engine"]).serializingString().response
        XCTAssertTrue(response.value?.contains("engine") == true, response.value ?? "nil")
    }

    func testLibcurlFollowsARedirectThroughRequest() async {
        let response = await session().request(url("/redirect-to?url=/")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.response?.statusCode, 200)
        XCTAssertEqual(response.value, "<title>Example Domain</title>")
    }

    /// [EN] A 300 with a Location is the response itself: `Request` follows 301, 302, 303, 307 and 308 only.
    /// [CN] 带 Location 的 300 本身就是响应：`Request` 只跟随 301、302、303、307、308。
    func testLibcurlDoesNotFollowA300() async {
        let response = await session().request(url("/location?code=300&to=/")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.response?.statusCode, 300)
        XCTAssertEqual(response.value, "location body")
    }

    /// [EN] A Location with a non-ASCII character is followed (the URL the system made of it is used).
    /// [CN] 含非 ASCII 字符的 Location 会被跟随（使用系统由它生成的 URL）。
    func testLibcurlFollowsALocationWithANonASCIICharacter() async {
        let target = "/method?v=\u{e9}".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let response = await session().request(url("/location?code=302&to=\(target)")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.response?.statusCode, 200)
        XCTAssertTrue(response.value?.contains("GET") == true, response.value ?? "nil")
    }

    func testLibcurlRedirectHandlerCanStopTheRedirect() async {
        let session = session()
        let response = await session.request(url("/redirect-to?url=/"))
            .redirect(using: Redirector.doNotFollow).serializingString(emptyResponseCodes: [302]).response
        XCTAssertEqual(response.response?.statusCode, 302)
    }

    func testLibcurlDecodesGzip() async {
        let response = await session().request(url("/gzip")).serializingString().response
        XCTAssertEqual(response.value, "{\"gzipped\": true}")
    }

    func testLibcurlStoresAndSendsCookies() async {
        let session = session()
        let set = await session.request(url("/cookies/set/cylengine/one")).serializingString().response
        XCTAssertTrue(set.value?.contains("cylengine") == true, set.value ?? "nil")
        let again = await session.request(url("/cookies")).serializingString().response
        XCTAssertTrue(again.value?.contains("cylengine") == true, again.value ?? "nil")
    }

    func testLibcurlSendsNoCookiesWhenTheSessionTurnsThemOff() async {
        _ = await session().request(url("/cookies/set/cyloff/one")).serializingString().response
        let response = await session(cookies: false).request(url("/cookies")).serializingString().response
        XCTAssertFalse(response.value?.contains("cyloff") == true, response.value ?? "nil")
    }

    func testLibcurlFailureIsAnError() async {
        let response = await session().request(URL(string: "http://127.0.0.1:1/")!).serializingString().response
        XCTAssertNotNil(response.error)
    }

    func testLibcurlHandlesManySimultaneousRequests() async {
        let session = session()
        let results = await withTaskGroup(of: String?.self) { group in
            for index in 0..<40 {
                group.addTask {
                    let response = await session.request(self.url("/headers"), headers: ["X-Cyl-Id": "id\(index)"])
                        .serializingString().response
                    return response.value
                }
            }
            return await group.reduce(into: [String?]()) { $0.append($1) }
        }
        for index in 0..<40 {
            XCTAssertEqual(results.filter { $0?.contains("\"X-Cyl-Id\": \"id\(index)\"") == true }.count, 1, "id\(index)")
        }
    }

    func testLibcurlLeavesTheSharedCookieStorageAlone() async {
        let own = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "cyl.session.engine.tests")
        var configuration = SessionConfiguration()
        configuration.engine = .libcurl
        configuration.httpCookieStorage = own
        _ = await Session(configuration: configuration).request(url("/cookies/set/cylown/one")).serializingString().response
        XCTAssertTrue(own.cookies(for: url("/"))?.contains { $0.name == "cylown" } == true, "the session's own storage")
        XCTAssertFalse(HTTPCookieStorage.shared.cookies(for: url("/"))?.contains { $0.name == "cylown" } == true,
                       "HTTPCookieStorage.shared stays unchanged")
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        _ = await Session(configuration: configuration).request(url("/cookies/set/cylnone/one")).serializingString().response
        XCTAssertFalse(HTTPCookieStorage.shared.cookies(for: url("/"))?.contains { $0.name == "cylnone" } == true)
    }

    func testLibcurlRefusesPerRequestMappingHeaders() async {
        let response = await session().request(url("/"), headers: ["resolve": "a.example:80:127.0.0.1"]).serializingString().response
        XCTAssertEqual((response.error?.underlyingError as? URLError)?.code, .unsupportedURL)
    }

    func testLibcurlReportsUploadProgress() async {
        let reported = expectation(description: "upload progress")
        reported.assertForOverFulfill = false
        let request = session().upload(Data(count: 512 * 1024), to: url("/post"))
        request.uploadProgress(queue: .global()) { progress in
            if progress.completedUnitCount > 0 { reported.fulfill() }
        }
        _ = await request.serializingString().response
        await fulfillment(of: [reported], timeout: 10)
    }

    func testLibcurlFollowsCYLNetworkEngineConfigure() async throws {
        final class Mapper: CYLNetworkDNSResolving {
            func resolve(domain: String) -> [String]? { domain == "mapped.cyl.test" ? ["127.0.0.1"] : nil }
        }
        let mapper = Mapper()
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.dnsResolver = mapper
        try CYLNetworkEngine.current.configure(configuration)
        defer { try? CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration()) }
        let port = base.port ?? 8080
        let response = await session().request(URL(string: "http://mapped.cyl.test:\(port)/")!).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.value, "<title>Example Domain</title>")
    }

    func testLibcurlFailsARequestItDoesNotTakeInsteadOfUsingTheSystemLoader() async throws {
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.domainAllowList = ["only.cyl.test"]
        try CYLNetworkEngine.current.configure(configuration)
        defer { try? CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration()) }
        let response = await session().request(url("/")).serializingString().response
        XCTAssertNotNil(response.error, "a request outside the allow list must fail, not go to the system loader")
        XCTAssertEqual((response.error?.underlyingError as NSError?)?.code, NSURLErrorResourceUnavailable)
        XCTAssertNil(response.value)
    }

    /// A pinning key set with the `CYLCurlProtocol` setters after the first request applies to the next one.
    func testLibcurlAppliesPinningSetAfterTheFirstRequest() async throws {
        let env = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(env == nil, "needs the TLS server of scripts/verify-ios/unit.sh")
        let folder = env!
        final class Mapper: CYLNetworkDNSResolving {
            func resolve(domain: String) -> [String]? { domain == "api.cyl.test" ? ["127.0.0.1"] : nil }
        }
        let mapper = Mapper()
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.dnsResolver = mapper
        configuration.caFilePath = folder + "/ca.pem"
        try CYLNetworkEngine.current.configure(configuration)
        defer {
            CYLCurlProtocol.setPublicKeyPinningKeyPath(nil)
            try? CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration())
        }
        let tls = URL(string: "https://api.cyl.test:18443/tls")!
        let session = session()
        let first = await session.request(tls).serializingString().response
        XCTAssertNil(first.error, "the first request, no pinning: \(String(describing: first.error))")
        // the server's key is not in this file: the pin must refuse the next request
        // wrong.pub is the real public key of the root (unit.sh made it): a valid key that is not the server's.
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder + "/wrong.pub"))
        CYLCurlProtocol.setPublicKeyPinningKeyPath(folder + "/wrong.pub")
        let second = await session.request(tls).serializingString().response
        XCTAssertNotNil(second.error, "a pinning key set after the first request must be applied")
    }

    /// `configure` racing with request starts: no crash, and every request ends with an answer or an error.
    func testLibcurlSurvivesConfigureWhileRequestsStart() async throws {
        let session = session()
        let port = base.port ?? 8080
        let target = URL(string: "http://localhost:\(port)/")!
        // A time limit: a deadlock fails the test after 60 s instead of blocking the run.
        let finished = expectation(description: "all requests answered")
        let answered = CYLCounter()
        Task.detached {
            let configurer = Task.detached {
                for _ in 0..<60 {
                    try? CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration())
                    try? await Task.sleep(nanoseconds: 2_000_000)
                }
            }
            await withTaskGroup(of: Bool.self) { group in
                for _ in 0..<60 {
                    group.addTask {
                        let response = await session.request(target).serializingString().response
                        return response.response?.statusCode == 200
                    }
                    group.addTask {
                        await withCheckedContinuation { continuation in
                            CYLNetworkEngine.data(for: URLRequest(url: target)) { _, status, _ in continuation.resume(returning: status == 200) }
                        }
                    }
                }
                for await ok in group where ok { answered.increment() }
            }
            await configurer.value
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 60)
        XCTAssertEqual(answered.value, 120, "every request must be answered while configure runs")
    }

    func testCredentialsStayBehindWhenHTTPSRedirectsToHTTP() throws {
        var request = URLRequest(url: URL(string: "https://a.example/start")!)
        request.setValue("Basic x", forHTTPHeaderField: "Authorization")
        request.setValue("k=v", forHTTPHeaderField: "Cookie")
        let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let next = try XCTUnwrap(CYLHop.redirected(request, after: response, to: "http://a.example/next"))
        XCTAssertNil(next.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(next.value(forHTTPHeaderField: "Cookie"))
        let same = try XCTUnwrap(CYLHop.redirected(request, after: response, to: "https://a.example/next"))
        XCTAssertEqual(same.value(forHTTPHeaderField: "Authorization"), "Basic x")
    }

    /// 304 is not a redirect (it has no Location and no target): it is delivered as it is. The redirect statuses
    /// 300, 301, 302, 303, 307 and 308 without a Location were dropped before: no response arrived.
    func testLibcurlDeliversA3xxWithoutLocation() async {
        for code in [300, 301, 302, 303, 304, 307, 308] {
            let response = await session().request(url("/status/\(code)"))
                .serializingString(emptyResponseCodes: [code]).response
            XCTAssertEqual(response.response?.statusCode, code, "status \(code): \(String(describing: response.error))")
        }
    }

    private func timedOutSession(_ seconds: TimeInterval) -> Session {
        var configuration = SessionConfiguration()
        configuration.engine = .libcurl
        configuration.timeoutIntervalForRequest = seconds
        return Session(configuration: configuration)
    }

    /// [EN] A server that stays silent: the request ends with a timeout after the idle time, long before its answer.
    /// [CN] 服务器一直不出声：请求在空闲时间后以超时结束，远早于它的响应。
    func testLibcurlSilentServerTimesOutAfterTheIdleTime() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let started = Date()
        let response = await timedOutSession(2).request(url("/delay/8")).serializingString().response
        let seconds = Date().timeIntervalSince(started)
        XCTAssertEqual((response.error?.underlyingError as NSError?)?.code, NSURLErrorTimedOut, "\(String(describing: response.error))")
        XCTAssertGreaterThan(seconds, 1.8)
        XCTAssertLessThan(seconds, 4, "the idle time was not applied")
    }

    /// [EN] A resolver of the app that blocks longer than the idle time does not hold the request: it times out on time.
    /// [CN] App 的解析器阻塞超过空闲时间时，请求按时超时，不会被它拖住。
    func testLibcurlBlockingResolverTimesOutAfterTheIdleTime() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let saved = CYLCurlProtocol.defaultConfiguration()
        defer { CYLCurlProtocol.setDefaultConfiguration(saved) }
        let slow = (saved.copy(with: nil) as? CYLCurlConfiguration) ?? CYLCurlConfiguration.defaultConfiguration()
        slow.dnsResolveHandler = { host in
            if host == "slow.cyl.test" { Thread.sleep(forTimeInterval: 6) }
            return nil
        }
        CYLCurlProtocol.setDefaultConfiguration(slow)
        let started = Date()
        let response = await timedOutSession(2).request(URL(string: "http://slow.cyl.test:\(base.port ?? 8080)/")!).serializingString().response
        let seconds = Date().timeIntervalSince(started)
        XCTAssertEqual((response.error?.underlyingError as NSError?)?.code, NSURLErrorTimedOut, "\(String(describing: response.error))")
        XCTAssertLessThan(seconds, 4, "the resolver held the request for \(seconds) s")
        try await Task.sleep(nanoseconds: 5_000_000_000)  // the network thread is blocked by the resolver for 6 s
    }

    /// [EN] `CYLNetworkEngine.data(for:)`: an upload that takes longer than `timeoutInterval` while bytes flow is not timed out.
    /// [CN] `CYLNetworkEngine.data(for:)`：字节持续发送的上传，即使超过 `timeoutInterval` 也不会超时。
    func testDataForUploadLongerThanTheTimeoutIntervalIsNotTimedOut() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        var request = URLRequest(url: url("/slow-sink"))
        request.httpMethod = "POST"
        request.httpBody = Data(repeating: 0x61, count: 16 << 20)
        request.timeoutInterval = 3
        let started = Date()
        let result: (Data?, Int, Error?) = await withCheckedContinuation { continuation in
            CYLNetworkEngine.data(for: request) { continuation.resume(returning: ($0, $1, $2)) }
        }
        XCTAssertNil(result.2, "after \(Date().timeIntervalSince(started)) s: \(String(describing: result.2))")
        XCTAssertEqual(String(decoding: result.0 ?? Data(), as: UTF8.self), String(format: "%012d", 16 << 20))
        XCTAssertGreaterThan(Date().timeIntervalSince(started), 3)
    }

#if libcurl
    private final class WeakRequest { weak var request: Request? }

    /// [EN] After a request has ended nothing of it stays in memory: the `Request` is released and the transport holds no state.
    /// [CN] 请求结束后内存中不留任何东西：`Request` 被释放，传输层不再持有状态。
    func testNothingOfAnEndedRequestStaysInMemory() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let cases: [(String, (Session) async -> WeakRequest)] = [
            ("get", { session in
                let box = WeakRequest(); let request = session.request(self.url("/")); box.request = request
                _ = await request.serializingString().response; return box }),
            ("upload", { session in
                let box = WeakRequest(); let request = session.upload(Data(repeating: 0x61, count: 1 << 20), to: self.url("/post")); box.request = request
                _ = await request.serializingString().response; return box }),
            ("cancelled", { session in
                let box = WeakRequest(); let request = session.request(self.url("/delay/8")); box.request = request
                try? await Task.sleep(nanoseconds: 300_000_000)
                request.cancel()
                _ = await request.serializingString().response; return box }),
            ("timed out", { _ in
                let box = WeakRequest(); let request = self.timedOutSession(1).request(self.url("/delay/8")); box.request = request
                _ = await request.serializingString().response; return box }),
            ("redirected", { session in
                let box = WeakRequest(); let request = session.request(self.url("/redirect-to?url=/")); box.request = request
                _ = await request.serializingString().response; return box }),
        ]
        for (name, run) in cases {
            let box = await run(session())
            var released = false
            for _ in 0 ..< 50 where !(released && CYLCurlTransportTesting.liveRequests == 0) {
                try await Task.sleep(nanoseconds: 100_000_000)
                released = box.request == nil
            }
            XCTAssertNil(box.request, "\(name): the Request is still in memory")
            XCTAssertEqual(CYLCurlTransportTesting.liveRequests, 0, "\(name): the transport still holds the request")
        }
    }

    /// [EN] A request that CYLCurl refuses after the accept check (here: interception switched off in between) ends with
    /// -1008 and never reaches the server through the system loader.
    /// [CN] 通过接受检查之后被 CYLCurl 拒绝的请求（这里是其间关闭了拦截）以 -1008 结束，绝不会经系统加载器到达服务器。
    func testRequestRefusedAfterTheCheckNeverReachesTheServer() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let path = "/refused-\(UUID().uuidString)"
        CYLCurlTransportTesting.afterAcceptCheck = { CYLCurlProtocol.setRequestInterceptEnabled(false) }
        let response = await session().request(url(path)).serializingString().response
        CYLCurlTransportTesting.afterAcceptCheck = nil
        CYLCurlProtocol.setRequestInterceptEnabled(true)
        XCTAssertEqual((response.error?.underlyingError as NSError?)?.code, NSURLErrorResourceUnavailable, "\(String(describing: response.error))")
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let hits = await session().request(url("/hits?of=\(encoded)")).serializingString().response
        XCTAssertEqual(hits.value, "0", "the request reached the server")
    }
#endif

    /// [EN] These timing tests need 192.0.2.1 (TEST-NET-1) to swallow the connect: a network that answers at once (refused,
    /// unreachable) makes them meaningless, so they are skipped there.
    /// [CN] 这些计时测试要求 192.0.2.1（TEST-NET-1）吞掉连接：网络立即应答（拒绝、不可达）时测试没有意义，因此跳过。
    private func requireBlackHole() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(81).bigEndian
        address.sin_addr.s_addr = inet_addr("192.0.2.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        var poller = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        let answered = result == 0 || errno != EINPROGRESS || poll(&poller, 1, 1500) > 0
        try XCTSkipIf(answered, "192.0.2.1 answers at once here: the connect timeout cannot be observed")
    }

    /// [EN] `timeoutIntervalForRequest` also limits the connect: to a black hole the request times out after about that
    /// interval, not after the 30 s connect timeout.
    /// [CN] `timeoutIntervalForRequest` 同样限制连接：连向黑洞地址时约在该时间后超时，而不是等 30 秒连接超时。
    func testLibcurlIdleTimeoutAlsoLimitsTheConnect() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        try requireBlackHole()
        var configuration = SessionConfiguration()
        configuration.engine = .libcurl
        configuration.timeoutIntervalForRequest = 3
        let started = Date()
        let response = await Session(configuration: configuration)
            .request(URL(string: "http://192.0.2.1:81/")!).serializingString().response
        let seconds = Date().timeIntervalSince(started)
        XCTAssertNotNil(response.error)
        XCTAssertEqual(((response.error?.underlyingError) as NSError?)?.code, NSURLErrorTimedOut)
        XCTAssertGreaterThan(seconds, 2.5)
        XCTAssertLessThan(seconds, 8, "the 3 s interval did not apply to the connect")
    }

    /// [EN] `CYLNetworkEngine.configure` with an untouched connect timeout keeps the `.libcurl` session at 30 s: a connect to a
    /// black hole is still waiting after 5 s.
    /// [CN] 连接超时未改动时调用 `CYLNetworkEngine.configure`，`.libcurl` 会话仍是 30 秒：连向黑洞地址 5 秒后仍在等待。
    func testConfigureWithTheUntouchedTimeoutKeepsTheLibcurlSessionAt30Seconds() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        try requireBlackHole()
        try CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration())
        defer { try? CYLNetworkEngine.current.configure(CYLNetworkEngine.current.makeConfiguration()) }
        nonisolated(unsafe) var ended = false
        let request = session().request(URL(string: "http://192.0.2.1:81/")!)
        request.response { _ in ended = true }
        try await Task.sleep(nanoseconds: 5_000_000_000)
        let early = ended
        request.cancel()
        XCTAssertFalse(early, "the connect timeout of the session was 2.5 s")
    }

    /// [EN] A connect timeout of 2.5 s assigned after the first request applies to the next one.
    /// [CN] 首次请求之后设置的 2.5 秒连接超时，对下一次请求生效。
    func testConnectTimeoutAssignedAfterTheFirstRequestApplies() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        try requireBlackHole()
        let saved = CYLCurlProtocol.defaultConfiguration()
        defer { CYLCurlProtocol.setDefaultConfiguration(saved) }
        CYLCurlProtocol.setDefaultConfiguration(CYLCurlConfiguration.defaultConfiguration())
        let first = await session().request(url("/")).serializingString().response
        XCTAssertEqual(first.response?.statusCode, 200)
        CYLCurlProtocol.setConnectTimeoutInterval(2.5)
        nonisolated(unsafe) var ended = false
        let request = session().request(URL(string: "http://192.0.2.1:81/")!)
        request.response { _ in ended = true }
        try await Task.sleep(nanoseconds: 9_000_000_000)
        let late = ended
        request.cancel()
        XCTAssertTrue(late, "an assigned 2.5 s connect timeout was ignored by the session built before")
    }

    /// [EN] A published default configuration is never changed: a setter replaces it.
    /// [CN] 已发布的默认配置不会被修改：setter 会换成新对象。
    func testSettersReplaceTheDefaultConfigurationInsteadOfChangingIt() throws {
        let saved = CYLCurlProtocol.defaultConfiguration()
        defer { CYLCurlProtocol.setDefaultConfiguration(saved) }
        let before = CYLCurlProtocol.defaultConfiguration()
        let proxyBefore = before.proxyServer
        CYLCurlProtocol.setManualProxyServer("http://127.0.0.1:1")
        XCTAssertFalse(before === CYLCurlProtocol.defaultConfiguration())
        XCTAssertEqual(before.proxyServer, proxyBefore, "the published object was changed in place")
        XCTAssertEqual(CYLCurlProtocol.defaultConfiguration().proxyServer, "http://127.0.0.1:1")
    }

#if libcurl
    /// [EN] A setter that runs while the session is built (after the default was read, before the session is stored) is not
    /// lost: the next request uses it. The setter runs at that very point, so the order is the same every time.
    /// [CN] 会话创建期间（读取默认配置之后、保存会话之前）执行的 setter 不会丢失：下一个请求会使用它。setter 恰好在该点执行，顺序每次相同。
    func testSetterDuringSessionBuildIsNotLost() async throws {
        try XCTSkipUnless(CYLNetworkEngine.current.name == "libcurl")
        let saved = CYLCurlProtocol.defaultConfiguration()
        defer {
            CYLCurlTransportTesting.afterSessionBuilt = nil
            CYLCurlProtocol.setDefaultConfiguration(saved)
        }
        CYLCurlProtocol.setDefaultConfiguration(CYLCurlConfiguration.defaultConfiguration())
        nonisolated(unsafe) var ran = false
        CYLCurlTransportTesting.afterSessionBuilt = {
            guard !ran else { return }
            ran = true
            CYLCurlProtocol.setManualProxyServer("http://127.0.0.1:1")
        }
        _ = await session().request(url("/")).serializingString().response
        CYLCurlTransportTesting.afterSessionBuilt = nil
        XCTAssertTrue(ran, "the session was not built after the default configuration was replaced")
        let after = await session().request(url("/")).serializingString().response
        XCTAssertNotNil(after.error, "a request after the setter went out without the dead proxy")
    }

#endif

#if libcurl && !Cronet
    /// [EN] `CYLNetworkEngine.data(for:)` without `configure` uses a setter that runs after its first request.
    /// [CN] 未调用 `configure` 时，`CYLNetworkEngine.data(for:)` 会使用首个请求之后执行的 setter。
    func testDataForNoticesASetterAfterTheFirstRequest() throws {
        let saved = CYLCurlProtocol.defaultConfiguration()
        defer {
            CYLCurlProtocol.setDefaultConfiguration(saved)
            CYLCurlEngine.resetPrivateSession()
        }
        CYLCurlProtocol.setDefaultConfiguration(CYLCurlConfiguration.defaultConfiguration())
        CYLCurlEngine.resetPrivateSession()
        func get() -> (status: Int, error: Error?) {
            let done = expectation(description: "data(for:)")
            nonisolated(unsafe) var result: (Int, Error?) = (0, nil)
            CYLNetworkEngine.data(for: URLRequest(url: url("/"))) { _, status, error in
                result = (status, error)
                done.fulfill()
            }
            wait(for: [done], timeout: 30)
            return result
        }
        XCTAssertEqual(get().status, 200)
        CYLCurlProtocol.setManualProxyServer("http://127.0.0.1:1")
        XCTAssertNotEqual(get().status, 200, "data(for:) kept its first session: the proxy setter was ignored")
    }
#endif
}
