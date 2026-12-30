// libcurl engine only. Needs the servers of scripts/verify-ios/pin_servers.py, which unit.sh starts
// (env CYL_TEST_TLS_DIR).
// No dnsResolver: with one, an engine may hand each redirect to URLSession, and libcurl's own redirects stay untested.
#if libcurl && !Cronet
import XCTest
import CYLCurl

/// [EN] A pin covers every hop of a redirect, on new and on reused connections.
/// [CN] 公钥固定覆盖重定向的每一跳，无论连接是新建还是复用。
final class CYLCurlPinRedirectTests: XCTestCase {
    private func client(pinned: Bool) throws -> CYLCurlConfiguration {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs unit.sh")
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.connectTimeoutInterval = 20
        configuration.cacheEnabled = false
        configuration.caFilePath = folder! + "/ca.pem"
        if pinned { configuration.publicKeyPinningKeyPath = folder! + "/leaf.pub" }
        return configuration
    }

    private func status(_ url: String, _ configuration: CYLCurlConfiguration,
                        measured: (@Sendable (CYLCurlTransactionMetrics) -> Void)? = nil) -> Int {
        if let measured { configuration.transactionMetricsObserver = { _, _, _, metrics in measured(metrics) } }
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        let done = expectation(description: url)
        nonisolated(unsafe) var status = 0
        URLSession(configuration: session).dataTask(with: URL(string: url)!) { _, response, error in
            status = (response as? HTTPURLResponse)?.statusCode ?? (error as NSError?)?.code ?? 0
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 45)
        print("RESULT pin \(url) status=\(status)")
        return status
    }

    // Each test has its own target port, so no test sees another's pooled connection.
    func testPinRefusesAnotherKeyAfterARedirectWithoutAPooledConnection() throws {
        let answer = status("https://localhost:19443/to/localhost:19445", try client(pinned: true))
        XCTAssertEqual(answer, NSURLErrorServerCertificateUntrusted)
    }

    func testPinRefusesAnotherKeyAfterARedirectOverAPooledConnection() throws {
        // Built outside the assertions: inside one, the skip of `client` would count as a failure.
        let unpinned = try client(pinned: false)
        XCTAssertEqual(status("https://localhost:19446/hello", unpinned), 200)
        // Proof that a connection waits in the pool: a second request without a pin reuses it.
        let measured = expectation(description: "metrics")
        nonisolated(unsafe) var pooled = false
        XCTAssertEqual(status("https://localhost:19446/hello", try client(pinned: false)) {
            pooled = $0.reusedConnection
            measured.fulfill()
        }, 200)
        wait(for: [measured], timeout: 10)
        XCTAssertTrue(pooled, "no connection was pooled, the test would prove nothing")
        let answer = status("https://localhost:19443/to/localhost:19446", try client(pinned: true))
        XCTAssertEqual(answer, NSURLErrorServerCertificateUntrusted)
    }

    func testPinThatMatchesBothHopsSucceeds() throws {
        let pinned = try client(pinned: true)
        XCTAssertEqual(status("https://localhost:19443/to/127.0.0.1:19443", pinned), 200)
        // And after an unpinned client left a connection behind (the pinned request opens a new one).
        let unpinned = try client(pinned: false)
        XCTAssertEqual(status("https://localhost:19447/hello", unpinned), 200)
        XCTAssertEqual(status("https://localhost:19443/to/localhost:19447", pinned), 200)
    }

    /// An `https://` proxy has its own key: the pin is for the server behind it. The proxy's certificate is from a
    /// second test root, which unit.sh adds to the simulator's keychain (there is no setting for a proxy CA).
    func testPinIsForTheServerNotForAnHTTPSProxy() throws {
        let pinned = try client(pinned: true)
        pinned.proxyServer = "https://localhost:19449"
        XCTAssertTrue(throughProxy(pinned) { XCTAssertEqual($0, 200) }, "the proxy was not used")
    }

    /// Runs `check` on the status of a request to the pinned server, and says whether it went through a proxy.
    private func throughProxy(_ configuration: CYLCurlConfiguration, _ check: (Int) -> Void) -> Bool {
        let measured = expectation(description: "metrics of the proxied request")
        nonisolated(unsafe) var proxied = false
        check(status("https://localhost:19443/hello", configuration) {
            proxied = $0.proxyConnection
            measured.fulfill()
        })
        wait(for: [measured], timeout: 10)
        return proxied
    }

    func testWrongPinThroughAnHTTPSProxyIsRefused() throws {
        let wrong = try client(pinned: false)
        wrong.proxyServer = "https://localhost:19449"
        wrong.publicKeyPinningKeyPath = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]! + "/wrong.pub"
        XCTAssertTrue(throughProxy(wrong) { XCTAssertEqual($0, NSURLErrorServerCertificateUntrusted) },
                      "the proxy was not used")
    }
}
#endif
