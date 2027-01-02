// libcurl engine only. Needs scripts/verify-harmonyos/stall.py on port 18447 (its TLS port 18449), which unit.sh starts
// (env CYL_TEST_TLS_DIR). On that port every connection answers its first request and drops its second one.
#if libcurl && !Cronet
import XCTest
import CryptoKit
import CYLCurl

/// [EN] An upload sent on a reused connection that the server drops arrives whole when libcurl sends it again on a new
/// connection; a request that waits more than 60 s for that new connection still finds the address of a mapping to
/// several addresses.
/// [CN] 在被服务器丢弃的复用连接上发送的上传，由 libcurl 在新连接上重发后完整到达；等待 60 秒以上才建立新连接的请求，
/// 仍能找到多地址映射的地址。
final class CYLCurlRetryTests: XCTestCase {
    private func configuration(mapped address: String) throws -> CYLCurlConfiguration {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs unit.sh (stall.py)")
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.connectTimeoutInterval = 20
        configuration.cacheEnabled = false
        configuration.caFilePath = folder! + "/ca.pem"
        configuration.dnsResolveHandler = { $0 == "api.cyl.test" ? address : nil }
        return configuration
    }

    /// Status and body of `request` through `session`.
    private func answer(_ request: URLRequest, _ session: URLSession,
                        wait seconds: TimeInterval = 60) -> (status: Int, body: String) {
        let done = expectation(description: request.url!.absoluteString)
        nonisolated(unsafe) var result = (status: 0, body: "")
        session.dataTask(with: request) { data, response, error in
            result = ((response as? HTTPURLResponse)?.statusCode ?? (error as NSError?)?.code ?? 0,
                      String(bytes: data ?? Data(), encoding: .utf8) ?? "")
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: seconds)
        print("RESULT retry \(request.url!.path) status=\(result.status) body=\(result.body.prefix(100))")
        return result
    }

    private func session(_ configuration: CYLCurlConfiguration) -> URLSession {
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        return URLSession(configuration: session)
    }

    private func probe(_ path: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.cyl.test:18449/\(path)")!)
        request.timeoutInterval = 200
        return request
    }

    private func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// A body that no repetition could fake: every byte depends on its position.
    private func uploadBody(_ length: Int) -> Data {
        Data((0..<length).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ ($0 >> 8)) })
    }

    /// [EN] First request: a new connection. A `Data` upload: the second request on it, which the server drops; libcurl
    /// sends the body again on a new connection (the answer says `retried`, with the length and the SHA-256 of what
    /// arrived). Then a stream upload, the same way on the next connection.
    /// [CN] 先发一个请求建立连接；`Data` 上传是该连接上的第二个请求，被服务器丢弃，libcurl 在新连接上重发
    /// （应答为 `retried`，附带收到内容的长度与 SHA-256）；随后流式上传在下一个连接上同样处理。
    func testUploadsArriveWholeAfterAReusedConnectionIsDropped() throws {
        let client = session(try configuration(mapped: "127.0.0.1"))
        let id = UUID().uuidString
        XCTAssertEqual(answer(probe("probe-warm-\(id)"), client).status, 200)

        let data = uploadBody(300_000)
        var post = probe("probe-data-\(id)")
        post.httpMethod = "POST"
        post.httpBody = data
        let first = answer(post, client)
        XCTAssertEqual(first.status, 200, first.body)
        XCTAssertEqual(first.body, "probe:retried:\(data.count):\(sha256(data))",
                       "the Data upload did not arrive whole on the new connection")

        let streamed = uploadBody(200_000)
        var put = probe("probe-stream-\(id)")
        put.httpMethod = "PUT"
        put.httpBodyStream = InputStream(data: streamed)
        put.setValue(String(streamed.count), forHTTPHeaderField: "Content-Length")
        let second = answer(put, client)
        XCTAssertEqual(second.status, 200, second.body)
        XCTAssertEqual(second.body, "probe:retried:\(streamed.count):\(sha256(streamed))",
                       "the stream upload did not arrive whole on the new connection")
    }

    /// [EN] The server drops the reused connection while the client is still sending the body (`/probe-cut`): libcurl
    /// does not send that again by itself (curl 55), so CYLCurl does. Every upload must arrive whole on a new
    /// connection.
    /// [CN] 客户端仍在发送请求体时服务器丢弃复用连接：libcurl 自己不重发（curl 55），由 CYLCurl 重发，每次上传都应完整到达。
    func testUploadsArriveWholeWhenTheConnectionIsCutWhileTheBodyIsSent() throws {
        let client = session(try configuration(mapped: "127.0.0.1"))
        let id = UUID().uuidString
        XCTAssertEqual(answer(probe("probe-cut-warm-\(id)"), client).status, 200)
        // Large enough that the connection is cut before libcurl has read the body to its end.
        let data = uploadBody(4_000_000)
        nonisolated(unsafe) var again = 0
        let lock = NSLock()
        CYLCurlProtocol.setLogLevel(.info)
        CYLCurlProtocol.setLogHandler { _, _, message in
            if message.hasPrefix("The reused connection failed while the body was sent") {
                lock.withLock { again += 1 }
            }
        }
        defer {
            CYLCurlProtocol.setLogHandler(nil)
            CYLCurlProtocol.setLogLevel(.error)
        }
        for round in 0..<40 {
            var post = probe("probe-cut-\(id)-\(round)")
            post.httpMethod = "POST"
            post.httpBody = data
            let result = answer(post, client)
            XCTAssertEqual(result.status, 200, "upload \(round): \(result.body)")
            XCTAssertEqual(result.body, "probe:retried:\(data.count):\(sha256(data))", "upload \(round)")
            if result.status != 200 { break }
        }
        XCTAssertGreaterThan(lock.withLock { again }, 0, "no upload was cut while it was sent: the resend did not run")
    }

    /// [EN] Opt-in (env CYL_TEST_SLOW=1, `TEST_RUNNER_CYL_TEST_SLOW` with xcodebuild; it takes about 70 s): a mapping
    /// to several addresses, a reused connection that the server holds for 65 s and then drops. libcurl connects
    /// again after the 60 s of a temporary DNS entry: the generated name of the mapping must still resolve (a
    /// permanent entry).
    /// [CN] 选择性运行（环境变量 CYL_TEST_SLOW=1，约 70 秒）：多地址映射，复用连接被服务器扣住 65 秒后丢弃，libcurl 在
    /// 临时 DNS 条目（60 秒）过期后重新连接：映射生成的名称必须仍能解析（永久条目）。
    func testAMappingToSeveralAddressesStillResolvesAfterSixtySeconds() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CYL_TEST_SLOW"] == "1",
                          "slow (70 s): set CYL_TEST_SLOW=1")
        let client = session(try configuration(mapped: "::1,127.0.0.1"))
        let id = UUID().uuidString
        XCTAssertEqual(answer(probe("probe-warm-\(id)"), client).status, 200)
        let late = answer(probe("probe-late-\(id)"), client, wait: 150)
        XCTAssertEqual(late.status, 200,
                       "a new connection after 65 s did not find the mapped addresses (error \(late.status))")
        XCTAssertTrue(late.body.hasPrefix("probe:retried:"), late.body)
    }
}
#endif
