import CYLCronet
import CYLLocalProxy
import WebKit
import XCTest

/// The test server's address for one of the certificate's (or a wrong) host names.
private func serverURL(_ host: String, _ page: String) -> String {
    var components = URLComponents()
    components.scheme = "https"
    components.host = host
    components.port = 18443
    components.path = page.isEmpty ? "" : "/" + page
    return components.string ?? ""
}

/// Run only through run.sh: it starts the server on port 18443 and trusts its root certificate.
final class CYLCronetVerifyTests: XCTestCase {
    private let base = serverURL("api.cyl.test", "")

    private func get(_ url: String, method: String = "GET", body: Data? = nil) -> (CYLCronetResponse?, Error?) {
        let done = expectation(description: url)
        var result: (CYLCronetResponse?, Error?) = (nil, nil)
        CYLCronet.request(url: url, method: method, headers: nil, body: body) { response, error in
            result = (response, error)
            done.fulfill()
        }
        wait(for: [done], timeout: 30)
        return result
    }

    private func text(_ url: String, method: String = "GET", body: Data? = nil) -> String {
        let (response, error) = get(url, method: method, body: body)
        if let error = error { return "error \((error as NSError).domain) \((error as NSError).code)" }
        return String(decoding: response!.body, as: UTF8.self)
    }

    func testCronetIPDirect() {
        XCTAssertEqual(text("\(base)/close"), "error CYLCronet 1", "request before start")
        XCTAssertEqual(CYLCronet.hostResolverRules(for: ["b.test": "2001:db8::1", "a.test": "203.0.113.1"]),
                       "MAP a.test 203.0.113.1, MAP b.test [2001:db8::1]")
        XCTAssertNil(CYLCronet.hostResolverRules(for: ["a.test\"": "203.0.113.1"]))
        let options = CYLCronetOptions()
        options.hostMappings = ["api.cyl.test": "127.0.0.1", "wrong.cyl.test": "127.0.0.1"]
        CYLCronet.start(options: options)

        XCTAssertEqual(text("\(base)/close"), "A:0", "mapping at start")
        XCTAssertEqual(text("\(base)/close", method: "POST", body: Data("hi".utf8)), "A:2", "POST body")
        XCTAssertEqual(text("\(base)/redirect-close"), "A:0", "redirect")
        XCTAssertEqual(get("\(base)/redirect-close").0?.url, "\(base)/after-redirect-close", "final URL")
        // -1202 is NSURLErrorServerCertificateUntrusted, -1003 NSURLErrorCannotFindHost.
        XCTAssertEqual(text(serverURL("wrong.cyl.test", "close")), "error NSURLErrorDomain -1202", "certificate name check")
        XCTAssertEqual(text(serverURL("nomap.cyl.test", "close")), "error NSURLErrorDomain -1003", "unmapped host")
        XCTAssertTrue(CYLCronet.engineVersion.hasPrefix("154."), "engine version \(CYLCronet.engineVersion)")
        print("CYLVERIFY engine \(CYLCronet.engineVersion)")

        CYLCronet.setHostMappings(["api.cyl.test": "::1"])
        XCTAssertEqual(text("\(base)/keep"), "B:0", "runtime update, IPv6")

        // The connection to B stays open: record which server answers after the mapping changes back.
        CYLCronet.setHostMappings(["api.cyl.test": "127.0.0.1"])
        print("CYLVERIFY after update with an open connection: \(text("\(base)/keep"))")

        // A canceled request ends once, with NSURLErrorCancelled, and the engine keeps working.
        let canceled = expectation(description: "canceled")
        let task = CYLCronet.request(url: "\(base)/close", method: "GET", headers: nil, body: nil) { response, error in
            XCTAssertNil(response)
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorCancelled)
            canceled.fulfill()
        }
        task?.cancel()
        wait(for: [canceled], timeout: 30)

        // A large body in both directions, and many requests while the mapping is replaced.
        XCTAssertEqual(text("\(base)/close", method: "POST", body: Data(count: 1_000_000)), "A:1000000", "large body")
        let many = expectation(description: "many")
        many.expectedFulfillmentCount = 40
        for index in 0..<40 {
            CYLCronet.request(url: "\(base)/close", method: "GET", headers: nil, body: nil) { response, error in
                XCTAssertNil(error)
                XCTAssertNotNil(response)
                many.fulfill()
            }
            if index % 8 == 0 { CYLCronet.setHostMappings(["api.cyl.test": "127.0.0.1"]) }
        }
        wait(for: [many], timeout: 60)
    }

    /// The two WebKit cases do not run on iOS 26 simulators (see `testProxyWithWKWebView`); they run on 17, 18 and 27.
    private func skipOniOS26() throws {
        // iOS 26.x only: from 26 up and below 27.
        guard #available(iOS 26, *) else { return }
        if #unavailable(iOS 27) { throw XCTSkip("not run on iOS 26 simulators, see testProxyWithWKWebView") }
    }

    private func startProxy() -> UInt16 {
        let started = expectation(description: "proxy")
        var port: UInt16 = 0
        CYLLocalProxy.shared.connectionLogger = { host, p, address, error in
            print("CYLVERIFY proxy \(host):\(p) -> \(address ?? "failed \(String(describing: error))")")
        }
        CYLLocalProxy.shared.setHostMappings(["proxy.cyl.test": "127.0.0.1"])
        CYLLocalProxy.shared.start { p, error in
            XCTAssertNil(error)
            port = p
            started.fulfill()
        }
        wait(for: [started], timeout: 10)
        return port
    }

    /// [EN] Control for the proxy test: a page loaded with no proxy at all. If this fails too, the simulator's
    /// WebKit is the problem, not `CYLLocalProxy`. [CN] 代理用例的对照：完全不用代理加载页面。
    @MainActor
    func testWKWebViewWithoutProxy() throws {
        try skipOniOS26()
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let html = Loaded(expectation(description: "html"))
        webView.navigationDelegate = html
        webView.loadHTMLString("<p>cyl</p>", baseURL: nil)
        wait(for: [html.done], timeout: 30)
        XCTAssertNil(html.error, "WebKit renders a local page")

        let remote = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let page = Loaded(expectation(description: "page"), direct: true)
        remote.navigationDelegate = page
        remote.load(URLRequest(url: URL(string: serverURL("localhost", "webview-close"))!))
        wait(for: [page.done], timeout: 30)
        print("CYLVERIFY webview-direct events=\(page.events)")
        XCTAssertNil(page.error, "WebKit loads the test server directly")
    }

    @MainActor
    @available(iOS 17.0, *) // `CYLLocalProxy.apply(to:)`
    func testProxyWithWKWebView() throws {
        // [EN] Not run on iOS 26 (simulators 26.1 and 26.5): there the page sometimes commits and never finishes, with and
        // without the proxy, and the server logs "certificate unknown". On 2026-12-24 an iOS 26.5 simulator passed this
        // test and the direct one in 10 of 10 repeated runs and in a full run.sh, and failed both in two earlier runs
        // under a machine load above 400, so the cause is WebKit or the simulator, not `CYLLocalProxy`: a plain Python
        // CONNECT proxy, `URLSession` through the proxy, and `example.com` through the proxy all passed on 26.5. It passes
        // on iOS 17.5 and 27.2. No real iPhone was tested. The public-host case below runs on iOS 26.
        // [CN] iOS 26（模拟器 26.1、26.5）不运行：页面有时 commit 后不会 finish，有无代理都一样，服务器记录 "certificate
        // unknown"。2026-12-24 的 iOS 26.5 模拟器上，本用例与直连用例重复 10 次、完整 run.sh 都通过，更早两次在机器负载
        // 400 以上时两个都失败，所以原因在 WebKit 或模拟器，不在 `CYLLocalProxy`：Python CONNECT 代理、经代理的
        // `URLSession`、经代理的 `example.com` 在 26.5 都通过。iOS 17.5 与 27.2 通过。没有在真机上测试。iOS 26 运行下面的公网用例。
        try skipOniOS26()
        _ = startProxy()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        CYLLocalProxy.shared.apply(to: configuration.websiteDataStore)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let delegate = Loaded(expectation(description: "page"))
        webView.navigationDelegate = delegate
        webView.load(URLRequest(url: URL(string: serverURL("proxy.cyl.test", "webview-close"))!))
        wait(for: [delegate.done], timeout: 60)
        print("CYLVERIFY webview-proxy events=\(delegate.events)")
        XCTAssertNil(delegate.error)
    }

    /// [EN] A public HTTPS host with a normal certificate through `CYLLocalProxy`; runs on iOS 26 too. Needs the internet
    /// and `CYL_TEST_LIVE=1` (`TEST_RUNNER_CYL_TEST_LIVE=1` with xcodebuild). [CN] 公网 HTTPS 主机（正常证书）经 `CYLLocalProxy`，iOS 26 也运行。
    @MainActor
    @available(iOS 17.0, *)
    func testProxyWithWKWebViewPublicHost() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CYL_TEST_LIVE"] == "1", "needs a public HTTPS host: CYL_TEST_LIVE=1")
        _ = startProxy()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        CYLLocalProxy.shared.apply(to: configuration.websiteDataStore)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let delegate = Loaded(expectation(description: "page"), allowed: "example.com")
        webView.navigationDelegate = delegate
        webView.load(URLRequest(url: URL(string: "https://example.com/")!))
        wait(for: [delegate.done], timeout: 60)
        print("CYLVERIFY webview-proxy-public events=\(delegate.events)")
        XCTAssertNil(delegate.error)
        XCTAssertTrue(delegate.events.contains("finish"))
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        let done: XCTestExpectation
        var error: Error?
        var events: [String] = []
        private let direct: Bool
        private let allowed: String
        init(_ done: XCTestExpectation, direct: Bool = false, allowed: String = "proxy.cyl.test") {
            self.done = done
            self.direct = direct
            self.allowed = allowed
        }
        /// Only the test page may load.
        func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let host = action.request.url?.host
            events.append("policy \(host ?? "-")")
            decisionHandler(host == allowed || (direct && host == "localhost") || host == nil ? .allow : .cancel)
        }
        func webView(_: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                     completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            events.append("challenge \(challenge.protectionSpace.authenticationMethod)")
            completionHandler(.performDefaultHandling, nil)
        }
        func webView(_: WKWebView, didCommit _: WKNavigation!) { events.append("commit") }
        func webView(_: WKWebView, didFinish _: WKNavigation!) {
            events.append("finish")
            done.fulfill()
        }
        func webView(_: WKWebView, didFail _: WKNavigation!, withError error: Error) {
            events.append("fail \(error)")
            self.error = error
            done.fulfill()
        }
        func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
            events.append("failProvisional \(error)")
            self.error = error
            done.fulfill()
        }
        func webViewWebContentProcessDidTerminate(_: WKWebView) {
            events.append("processTerminated")
            error = NSError(domain: "CYLVerify", code: 1, userInfo: [NSLocalizedDescriptionKey: "web content process terminated"])
            done.fulfill()
        }
    }
}
