import CryptoKit
import CYLCURLNetworking
import XCTest

/// The Alamofire-named API of CYLCURLNetworking, against run.sh's server. The class name sorts after
/// `CYLCronetVerifyTests`, which has to run first: it starts Cronet and maps `api.cyl.test` to 127.0.0.1.
/// `nomap.cyl.test` is in the certificate but in no global mapping, so only a request's own `resolve` /
/// `connectTo` header reaches it.
final class CYLSessionVerifyTests: XCTestCase {
    private struct Reply: Codable, Equatable {
        let server: String
        let length: Int
    }

    private func url(_ host: String, _ page: String, port: Int? = 18443) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.port = port
        components.path = "/" + page
        return components.url!
    }

    private func api(_ page: String) -> URL { url("api.cyl.test", page) }

    /// What the server's `/digest` answers for this body.
    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The body, or "error <URLError code>".
    private func text(_ request: DataRequest) async -> String {
        let response = await request.serializingString(emptyResponseCodes: [200, 302]).response
        if let error = response.error {
            return "error \((error.underlyingError as? URLError)?.code.rawValue ?? 0)"
        }
        return response.value ?? ""
    }

    func testRequestAndDecoding() async throws {
        let reply = try await AF.request(api("json")).validate().serializingDecodable(Reply.self).value
        XCTAssertEqual(reply, Reply(server: "A", length: 0))
        let done = expectation(description: "completion handler")
        AF.request(api("json"), parameters: ["q": "a b"]).responseDecodable(of: Reply.self) { response in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(response.value, Reply(server: "A", length: 0))
            XCTAssertEqual(response.request?.url?.query, "q=a%20b")
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 20)
    }

    /// `request` given a ready `URLRequest` or another `URLRequestConvertible`: method, headers and body are kept.
    func testURLRequestConvertible() async throws {
        struct Post: URLRequestConvertible {
            let url: URL
            func asURLRequest() throws -> URLRequest {
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                request.httpBody = Data("a=1".utf8)
                return request
            }
        }
        let url = api("digest")
        let viaConvertible = await text(AF.request(Post(url: url)))
        let viaParameters = await text(AF.request(api("digest"), method: .post, parameters: ["a": "1"]))
        XCTAssertEqual(viaConvertible, viaParameters)
        let viaRequest = await text(AF.request(try Post(url: url).asURLRequest()))
        XCTAssertEqual(viaRequest, viaParameters)
    }

    func testBodies() async throws {
        let posted = await text(AF.request(api("digest"), method: .post, parameters: ["a": "1"],
                                           encoder: JSONParameterEncoder.default))
        XCTAssertEqual(posted, digest(Data("{\"a\":\"1\"}".utf8)), "Encodable JSON body")
        let encoded = await text(AF.request(api("digest"), method: .post, parameters: ["b": [1, 2], "a": true],
                                            encoding: URLEncoding.default))
        XCTAssertEqual(encoded, digest(Data("a=1&b%5B%5D=1&b%5B%5D=2".utf8)), "form body")
        let data = Data(repeating: 7, count: 300_000)
        let upload = AF.upload(data, to: api("digest"))
        let uploaded = try await upload.serializingString().value
        XCTAssertEqual(uploaded, digest(data), "upload(Data)")
        XCTAssertEqual(upload.uploadProgress.completedUnitCount, 300_000, "upload progress")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("cyl-upload")
        try data.write(to: file)
        let fromFile = try await AF.upload(file, to: api("digest")).serializingString().value
        XCTAssertEqual(fromFile, digest(data), "upload(file)")
        let form = await text(AF.upload(multipartFormData: { $0.append(Data("value".utf8), withName: "field") },
                                        to: api("multipart")))
        XCTAssertEqual(form, "field found", "multipart")
    }

    func testDownload() async throws {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("cyl-download")
        let request = AF.download(api("big"), to: { _, _ in (target, [.removePreviousFile]) })
        let saved = try await request.serializingDownloadedFileURL().value
        XCTAssertEqual(saved, target)
        XCTAssertEqual(try Data(contentsOf: saved).count, 1_000_000)
        XCTAssertEqual(request.downloadProgress.fractionCompleted, 1.0, "download progress")
    }

    func testValidationRedirectAndGzip() async throws {
        let missing = await AF.request(api("status404")).validate().serializingData().response
        XCTAssertEqual(missing.response?.statusCode, 404)
        XCTAssertEqual(missing.error?.responseCode, 404)

        let followed = await AF.request(api("redirect-close")).serializingString().response
        XCTAssertEqual(followed.value, "A:0")
        XCTAssertEqual(followed.response?.url, api("after-redirect-close"))
        let kept = await AF.request(api("redirect-close")).redirect(using: Redirector.doNotFollow)
            .serializingData(emptyResponseCodes: [302]).response
        XCTAssertEqual(kept.response?.statusCode, 302, "doNotFollow: \(String(describing: kept.error))")

        let gzip = await text(AF.request(api("gzip")))
        XCTAssertEqual(gzip, "hello gzip")
    }

    func testRetryAndAdapter() async throws {
        final class Token: RequestInterceptor {
            func adapt(_ urlRequest: URLRequest, for _: Session,
                       completion: @escaping (Result<URLRequest, Error>) -> Void) {
                var request = urlRequest
                request.setValue("t=1", forHTTPHeaderField: "Cookie")
                completion(.success(request))
            }
        }
        let adapted = await text(AF.request(api("get-cookie"), interceptor: Token()))
        XCTAssertEqual(adapted, "t=1")
        let request = AF.request(api("status503"), interceptor: RetryPolicy(retryLimit: 2,
                                                                            exponentialBackoffScale: 0.05))
            .validate()
        let failed = await request.serializingData().response
        XCTAssertEqual(failed.error?.responseCode, 503)
        XCTAssertEqual(request.retryCount, 2)
    }

    func testCookies() async throws {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        _ = await text(AF.request(api("set-cookie")))
        let sent = await text(AF.request(api("get-cookie")))
        XCTAssertEqual(sent, "session=cyl")
    }

    /// The login flow: two cookies set by a 302, one with a comma in `Expires`, sent to the redirect's target.
    func testCookiesAcrossRedirect() async throws {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        let body = await text(AF.request(api("login"), method: .post))
        XCTAssertTrue(body.contains("first=1") && body.contains("second=2"), "session: \(body)")
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        let done = expectation(description: "wrapper")
        CYLCronet.request(url: api("login").absoluteString, method: "POST", headers: nil, body: nil) { response, _ in
            let text = String(decoding: response?.body ?? Data(), as: UTF8.self)
            XCTAssertTrue(text.contains("first=1") && text.contains("second=2"), "wrapper: \(text)")
            XCTAssertEqual(response?.url, self.api("get-cookie").absoluteString)
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 20)
    }

    /// HTTP/2 sends header names in lower case.
    func testLowerCaseSetCookie() async throws {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        let body = await text(AF.request(api("h2login")))
        XCTAssertEqual(body, "lower=1", "session")
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        let done = expectation(description: "wrapper")
        CYLCronet.request(url: api("h2login").absoluteString, method: "GET", headers: nil, body: nil) { response, _ in
            XCTAssertEqual(String(decoding: response?.body ?? Data(), as: UTF8.self), "lower=1", "wrapper")
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 20)
    }

    /// The task of `CYLCronet.request` cancels, and lower-case header names come back capitalized.
    func testWrapperTask() async throws {
        let done = expectation(description: "lower")
        CYLCronet.request(url: api("lower").absoluteString, method: "GET", headers: nil, body: nil) { response, error in
            XCTAssertNil(error)
            XCTAssertEqual(response?.headers["X-Lower-Case"], "yes")
            done.fulfill()
        }
        await fulfillment(of: [done], timeout: 20)

        let canceled = expectation(description: "canceled")
        let slow: CYLCronetTask? = CYLCronet.request(url: api("slow-close").absoluteString, method: "GET",
                                                     headers: nil, body: nil) { _, error in
            XCTAssertEqual((error as? URLError)?.code, .cancelled)
            canceled.fulfill()
        }
        slow?.cancel()
        await fulfillment(of: [canceled], timeout: 20)
    }

    func testCancelAndTimeout() async throws {
        let request = AF.request(api("slow-close"))
        let pending = request.serializingData()
        request.cancel()
        let canceled = await pending.response
        XCTAssertEqual(canceled.error?.isExplicitlyCancelledError, true)
        let late = await text(AF.request(api("slow-close"), requestModifier: { $0.timeoutInterval = 1 }))
        XCTAssertEqual(late, "error \(NSURLErrorTimedOut)")
    }

    func testSNIHeaders() async throws {
        let unmapped = await text(AF.request(url("nomap.cyl.test", "close")))
        XCTAssertEqual(unmapped, "error \(NSURLErrorCannotFindHost)")
        let resolved = await text(AF.request(url("nomap.cyl.test", "close"),
                                             headers: [.resolve(host: "nomap.cyl.test", port: 18443, ip: "127.0.0.1")]))
        XCTAssertEqual(resolved, "A:0", "resolve")
        // The default port in the URL, another one to connect to.
        let connected = await text(AF.request(url("nomap.cyl.test", "close", port: nil),
                                              headers: [.connectTo(host: "nomap.cyl.test", ip: "127.0.0.1", ipPort: 18443)]))
        XCTAssertEqual(connected, "A:0", "connectTo")
        // The request's entry wins over the global mapping of api.cyl.test; the next request has the global one again.
        let other = await text(AF.request(api("close"),
                                          headers: [.resolve(host: "api.cyl.test", port: 18443, ip: "::1")]))
        XCTAssertEqual(other, "B:0", "resolve over the global mapping, IPv6")
        let global = await text(AF.request(api("close")))
        XCTAssertEqual(global, "A:0")
        // Written as SSURLSession's readme does.
        let written = await text(AF.request(url("nomap.cyl.test", "close"),
                                            headers: ["resolve": "nomap.cyl.test:18443:127.0.0.1"]))
        XCTAssertEqual(written, "A:0", "string header")
        let invalid = await text(AF.request(api("close"), headers: ["resolve": "not an entry"]))
        XCTAssertEqual(invalid, "error \(NSURLErrorBadURL)")
    }

    func testCertificateNameIsChecked() async throws {
        let header = HTTPHeader.resolve(host: "wrong.cyl.test", port: 18443, ip: "127.0.0.1")
        let wrong = await AF.request(url("wrong.cyl.test", "close"), headers: [header]).serializingData().response
        let error = wrong.error?.underlyingError as? URLError
        XCTAssertEqual(error?.code, .serverCertificateUntrusted)
        XCTAssertEqual(error?.chromiumErrorCode, -200)
    }
}

/// Sorts before every other class: a request is sent before `start(options:)`. `CYLCronetVerifyTests` then calls
/// `start(options:)`, and its mappings have to apply to the Cronet started here with defaults.
final class CYLAutoStartVerifyTests: XCTestCase {
    func testRequestBeforeStart() async throws {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "nomap.cyl.test"
        components.port = 18443
        components.path = "/" + "close"
        let url = components.url!
        let header = HTTPHeader.resolve(host: "nomap.cyl.test", port: 18443, ip: "127.0.0.1")
        let body = try await AF.request(url, headers: [header]).serializingString().value
        XCTAssertEqual(body, "A:0")
    }
}
