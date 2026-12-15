import CYLCronet
import CYLLocalProxy
import Network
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
        // -200 is Chromium's ERR_CERT_COMMON_NAME_INVALID, -105 ERR_NAME_NOT_RESOLVED.
        XCTAssertEqual(text(serverURL("wrong.cyl.test", "close")), "error CYLCronetNetwork -200", "certificate name check")
        XCTAssertEqual(text(serverURL("nomap.cyl.test", "close")), "error CYLCronetNetwork -105", "unmapped host")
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

    func testProxyWithURLSession() throws {
        let port = startProxy()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.proxyConfigurations = [
            ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!))
        ]
        let done = expectation(description: "request")
        URLSession(configuration: configuration).dataTask(with: URL(string: serverURL("proxy.cyl.test", "close"))!) { data, _, error in
            XCTAssertNil(error)
            XCTAssertEqual(String(decoding: data ?? Data(), as: UTF8.self), "A:0")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 30)
    }

    @MainActor
    func testProxyWithWKWebView() throws {
        _ = startProxy()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        CYLLocalProxy.shared.apply(to: configuration.websiteDataStore)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let delegate = Loaded(expectation(description: "page"))
        webView.navigationDelegate = delegate
        webView.load(URLRequest(url: URL(string: serverURL("proxy.cyl.test", "webview-close"))!))
        wait(for: [delegate.done], timeout: 60)
        XCTAssertNil(delegate.error)
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        let done: XCTestExpectation
        var error: Error?
        init(_ done: XCTestExpectation) { self.done = done }
        /// Only the test page may load.
        func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url?.host == "proxy.cyl.test" ? .allow : .cancel)
        }
        func webView(_: WKWebView, didFinish _: WKNavigation!) { done.fulfill() }
        func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
            self.error = error
            done.fulfill()
        }
    }
}
