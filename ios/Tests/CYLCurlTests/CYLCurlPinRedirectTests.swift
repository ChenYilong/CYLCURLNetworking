// libcurl engine only. Needs the servers of scripts/verify-ios/pin_servers.py, which unit.sh starts (env CYL_TEST_TLS_DIR).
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

    private func status(_ url: String, _ configuration: CYLCurlConfiguration) -> Int {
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
        let answer = status("https://localhost:19443/to/localhost:19446", try client(pinned: true))
        XCTAssertEqual(answer, NSURLErrorServerCertificateUntrusted)
    }

    func testPinThatMatchesBothHopsSucceeds() throws {
        let pinned = try client(pinned: true)
        XCTAssertEqual(status("https://localhost:19443/to/127.0.0.1:19443", pinned), 200)
        // And over the connection an unpinned client left behind.
        let unpinned = try client(pinned: false)
        XCTAssertEqual(status("https://localhost:19447/hello", unpinned), 200)
        XCTAssertEqual(status("https://localhost:19443/to/localhost:19447", pinned), 200)
    }
}
#endif
