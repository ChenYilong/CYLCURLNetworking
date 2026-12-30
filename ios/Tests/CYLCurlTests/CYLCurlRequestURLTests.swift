// libcurl engine only. Needs the local server of scripts/verify-ios/unit.sh.
#if libcurl && !Cronet
import XCTest
import CYLCurlShim
@testable import CYLCurl

/// [EN] A caller's Host header after a redirect, and the URL of a transfer libcurl refused.
/// [CN] 重定向后调用方的 Host 头，以及 libcurl 拒绝的传输的 URL。
final class CYLCurlRequestURLTests: XCTestCase {
    private func load(_ request: URLRequest) -> (body: Data?, error: NSError?) {
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.cacheEnabled = false
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        let done = expectation(description: "request")
        nonisolated(unsafe) var answer: (Data?, NSError?) = (nil, nil)
        URLSession(configuration: session).dataTask(with: request) { data, _, error in
            answer = (data, error as NSError?)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 30)
        return answer
    }

    /// The URL is an address, the Host header names the server (the HTTPDNS form), and a 302 goes to another port.
    private func redirectToAnotherPort(method: String) throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        let storage = HTTPCookieStorage.shared
        let cookies = [("cylip", "127.0.0.1"), ("cylname", "named.cyl.test")].map {
            HTTPCookie(properties: [.name: $0.0, .value: "1", .domain: $0.1, .path: "/"])!
        }
        cookies.forEach { storage.setCookie($0) }
        defer {
            let added = storage.cookies?.filter { ["cylip", "cylname", "cylhost"].contains($0.name) }
            added?.forEach { storage.deleteCookie($0) }
        }
        let target = "http://127.0.0.1:\(port + 1)/host-cookie"
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/location?code=302&to=\(target)")!)
        request.httpMethod = method
        request.setValue("named.cyl.test:\(port)", forHTTPHeaderField: "Host")
        let answer = load(request)
        let json = answer.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
        let body = try XCTUnwrap(json,
                                 "no answer: \(String(describing: answer.error))")
        XCTAssertEqual(body["host"], "127.0.0.1:\(port + 1)")
        XCTAssertEqual(body["cookie"], "cylip=1")
        let stored = storage.cookies?.filter { $0.name == "cylhost" }.map(\.domain)
        XCTAssertEqual(stored, ["127.0.0.1"], "where the cookie of the redirect target is kept")
    }

    /// libcurl follows this one itself.
    func testHostHeaderStaysBehindWhenThePortChanges() throws {
        try redirectToAnotherPort(method: "GET")
    }

    /// The protocol follows this one itself (a custom method).
    func testHostHeaderStaysBehindWhenThePortChangesForACustomMethod() throws {
        try redirectToAnotherPort(method: "PATCH")
    }

    /// Only the scheme differs (same host and port): the protocol drops the caller's Host header. The app's delegate
    /// sees the request the protocol made and refuses it, so no https server is needed.
    func testHostHeaderStaysBehindWhenOnlyTheSchemeChanges() throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let port = Fixtures.httpbin.port ?? 8080
        func hostAfterRedirect(to scheme: String) throws -> String? {
            final class Refuse: NSObject, URLSessionTaskDelegate {
                nonisolated(unsafe) var proposed: URLRequest?
                func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
                                newRequest request: URLRequest,
                                completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
                    proposed = request
                    completionHandler(nil)
                }
            }
            let configuration = CYLCurlConfiguration.defaultConfiguration()
            configuration.cacheEnabled = false
            configuration.enableBuiltInRedirection = false
            let session = URLSessionConfiguration.ephemeral
            CYLCurlProtocol.install(into: session, with: configuration)
            let target = "\(scheme)://localhost:\(port)/x"
            var request = URLRequest(url: URL(string: "http://localhost:\(port)/location?code=302&to=\(target)")!)
            request.setValue("named.cyl.test", forHTTPHeaderField: "Host")
            let delegate = Refuse()
            let done = expectation(description: scheme)
            let client = URLSession(configuration: session, delegate: delegate, delegateQueue: nil)
            client.dataTask(with: request) { _, _, _ in done.fulfill() }.resume()
            client.finishTasksAndInvalidate()
            wait(for: [done], timeout: 30)
            let proposed = try XCTUnwrap(delegate.proposed, "no redirect to \(scheme)")
            XCTAssertEqual(proposed.url?.scheme, scheme)
            return proposed.value(forHTTPHeaderField: "Host")
        }
        XCTAssertEqual(try hostAfterRedirect(to: "http"), "named.cyl.test", "same origin: the header goes on")
        XCTAssertNil(try hostAfterRedirect(to: "https"))
    }

    /// libcurl refuses the port: it has no URL of its own to report.
    func testARefusedURLIsNamedInTheError() {
        let url = "http://127.0.0.1:99999/x"
        let answer = load(URLRequest(url: URL(string: url)!))
        XCTAssertEqual(answer.error?.userInfo[NSURLErrorFailingURLStringErrorKey] as? String, url,
                       String(describing: answer.error))
    }

    /// The name and password of a refused URL stay out of the error (and of the log line that names the same text).
    func testARefusedURLIsNamedWithoutItsPassword() {
        let answer = load(URLRequest(url: URL(string: "http://user:secret@127.0.0.1:99999/x")!))
        let named = answer.error?.userInfo[NSURLErrorFailingURLStringErrorKey] as? String
        XCTAssertEqual(named, "http://127.0.0.1:99999/x",
                       String(describing: answer.error))
    }

    /// The metrics of a refused URL name it too (the protocol reads them for the redirect response and the cache).
    func testARefusedURLIsNamedInTheMetrics() throws {
        let url = "http://127.0.0.1:99999/x"
        let easy = try XCTUnwrap(curl_easy_init())
        cylcurl_easy_setopt_string(easy, CURLOPT_URL, url)
        let done = expectation(description: "completion")
        nonisolated(unsafe) var named: String?
        let hooks = CYLCurlTransferHooks(isCancelled: { false })
        try XCTUnwrap(CYLCurlManager.shared).enqueue(easyHandle: easy, url: url, hooks: hooks) { _, _, metrics in
            named = metrics?.effectiveURL
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        XCTAssertEqual(named, url)
    }
}
#endif
