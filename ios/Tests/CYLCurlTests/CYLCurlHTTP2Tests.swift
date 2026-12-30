// libcurl engine only. Needs scripts/verify-ios/h2_server.js, which unit.sh starts (env CYL_TEST_TLS_DIR).
#if libcurl && !Cronet
import CryptoKit
import XCTest
@_spi(CYLCURLNetworking) import CYLCurl

/// [EN] HTTP/2 over the shipped libcurl and nghttp2: negotiation, large bodies, streams of one connection.
/// [CN] 发布的 libcurl 与 nghttp2 上的 HTTP/2：协商、大请求体与响应体、同一连接上的多个流。
final class CYLCurlHTTP2Tests: XCTestCase {
    private struct Answer {
        var status = 0, error = 0, body = Data()
        var session = "", sha256 = "", resets = 0
        var text: String { String(decoding: body, as: UTF8.self) }
    }

    private var client: URLSession!
    private var host = "localhost"
    private let protocols = Protocols()

    private final class Protocols: @unchecked Sendable {
        private let lock = NSLock()
        private var names: Set<String> = []
        func add(_ name: String) { lock.withLock { _ = names.insert(name) } }
        var all: Set<String> { lock.withLock { names } }
    }

    override func setUpWithError() throws {
        let folder = ProcessInfo.processInfo.environment["CYL_TEST_TLS_DIR"]
        try XCTSkipIf(folder == nil, "needs unit.sh")
        let configuration = CYLCurlConfiguration.defaultConfiguration()
        configuration.connectTimeoutInterval = 20
        configuration.cacheEnabled = false
        configuration.caFilePath = folder! + "/ca.pem"
        configuration.transactionMetricsObserver = { [protocols] _, success, _, metrics in
            if success { protocols.add(metrics.networkProtocolName ?? "") }
        }
        let session = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: session, with: configuration)
        client = URLSession(configuration: session)
    }

    private func start(_ path: String, upload: Data? = nil, _ answer: @escaping @Sendable (Answer) -> Void) -> URLSessionDataTask {
        var request = URLRequest(url: URL(string: "https://\(host):19448/\(path)")!)
        if let upload {
            request.httpMethod = "POST"
            request.httpBody = upload
        }
        let done = expectation(description: path)
        let task = client.dataTask(with: request) { data, response, error in
            let http = response as? HTTPURLResponse
            answer(Answer(status: http?.statusCode ?? 0, error: (error as NSError?)?.code ?? 0, body: data ?? Data(),
                          session: http?.value(forHTTPHeaderField: "x-session") ?? "",
                          sha256: http?.value(forHTTPHeaderField: "x-sha256") ?? "",
                          resets: Int(http?.value(forHTTPHeaderField: "x-resets") ?? "") ?? 0))
            done.fulfill()
        }
        task.resume()
        return task
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [Int: Answer] = [:]
        subscript(index: Int) -> Answer {
            get { lock.withLock { answers[index] ?? Answer() } }
            set { lock.withLock { answers[index] = newValue } }
        }
    }

    private func load(_ path: String, upload: Data? = nil) -> Answer {
        let box = Box()
        _ = start(path, upload: upload) { box[0] = $0 }
        waitForExpectations(timeout: 60)
        return box[0]
    }

    private func body(_ count: Int, seed: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 13 &+ seed) }) }

    private func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// What the server answers to a whole upload.
    private func report(_ data: Data) -> String { "\(data.count) \(hex(data))" }

    func testHTTP2IsNegotiated() {
        let answer = load("hello")
        XCTAssertEqual(answer.text, "h2 GET", "error \(answer.error)")
        // The observer runs on its own queue, before or right after the completion.
        let deadline = Date().addingTimeInterval(5)
        while protocols.all.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(protocols.all, ["http/2"])
    }

    /// 24 MiB, more than twice the 10 MiB that curl's receive window of a stream grows to.
    func testDownloadLargerThanTheWindow() {
        let answer = load("bytes?count=25165824")
        XCTAssertEqual(answer.body.count, 25_165_824, "error \(answer.error)")
        XCTAssertEqual(hex(answer.body), answer.sha256)
    }

    /// 4 MiB, 64 times the 65 535 byte window the server starts a stream with.
    func testUploadLargerThanTheWindow() {
        let data = body(4_194_304, seed: 1)
        XCTAssertEqual(load("upload", upload: data).text, report(data))
    }

    /// The server answers none of them until all eight are open, all on the connection the first request made.
    func testRequestsAtOnceShareOneConnection() {
        let session = load("hello").session
        let box = Box()
        let bodies = (0..<8).map { body(200_000, seed: $0) }
        for (index, data) in bodies.enumerated() { _ = start("gate?count=8", upload: data) { box[index] = $0 } }
        waitForExpectations(timeout: 60)
        for (index, data) in bodies.enumerated() {
            XCTAssertEqual(box[index].text, report(data), "stream \(index), error \(box[index].error)")
            XCTAssertEqual(box[index].session, session, "stream \(index) went to another connection")
        }
    }

    /// Waits until the server holds `count` requests. It asks with its own blocking request, outside XCTest's
    /// expectations: the requests under test are still waiting on those.
    private func pollHeld(_ count: Int) {
        let deadline = Date().addingTimeInterval(30)
        let box = Box()
        repeat {
            let answered = DispatchSemaphore(value: 0)
            client.dataTask(with: URL(string: "https://\(host):19448/held")!) { data, _, _ in
                box[0] = Answer(body: data ?? Data())
                answered.signal()
            }.resume()
            _ = answered.wait(timeout: .now() + 10)
        } while box[0].text != String(count) && Date() < deadline
        XCTAssertEqual(box[0].text, String(count), "the streams never were open at the server together")
    }

    /// The server resets one upload (INTERNAL_ERROR) while other uploads are open on the same connection.
    func testResetStreamLeavesTheOthersCorrect() {
        let session = load("hello").session
        let resetsBefore = load("upload", upload: Data("x".utf8)).resets
        let box = Box()
        let bodies = (0..<4).map { body(1_000_000, seed: $0 + 10) }
        for (index, data) in bodies.enumerated() { _ = start("hold", upload: data) { box[index] = $0 } }
        // These four wait at the server until `release`, so they are open while the fifth is reset.
        pollHeld(4)
        let reset = DispatchSemaphore(value: 0)
        var request = URLRequest(url: URL(string: "https://\(host):19448/reset")!)
        request.httpMethod = "POST"
        request.httpBody = body(4_194_304, seed: 99)
        client.dataTask(with: request) { _, response, error in
            box[4] = Answer(status: (response as? HTTPURLResponse)?.statusCode ?? 0, error: (error as NSError?)?.code ?? 0)
            reset.signal()
        }.resume()
        XCTAssertEqual(reset.wait(timeout: .now() + 60), .success)
        XCTAssertNotEqual(box[4].error, 0, "the reset upload must fail, status \(box[4].status)")
        XCTAssertNotEqual(box[4].error, NSURLErrorTimedOut)
        _ = start("release") { _ in }
        waitForExpectations(timeout: 60)
        for (index, data) in bodies.enumerated() {
            XCTAssertEqual(box[index].text, report(data), "stream \(index), error \(box[index].error)")
            XCTAssertEqual(box[index].session, session, "stream \(index) went to another connection")
            XCTAssertEqual(box[index].resets, resetsBefore + 1, "the server did not reset the fifth stream")
        }
    }

    /// Like `load`, but outside XCTest's expectations: other requests are still waiting on those.
    private func blocking(_ path: String, upload: Data? = nil) -> Answer {
        var request = URLRequest(url: URL(string: "https://\(host):19448/\(path)")!)
        if let upload {
            request.httpMethod = "POST"
            request.httpBody = upload
        }
        let answered = DispatchSemaphore(value: 0)
        let box = Box()
        client.dataTask(with: request) { data, response, error in
            box[0] = Answer(status: (response as? HTTPURLResponse)?.statusCode ?? 0, error: (error as NSError?)?.code ?? 0,
                            body: data ?? Data())
            answered.signal()
        }.resume()
        XCTAssertEqual(answered.wait(timeout: .now() + 60), .success, path)
        return box[0]
    }

    /// REFUSED_STREAM and HTTP_1_1_REQUIRED, the codes of CVE-2026-92392: the refused upload is sent again and arrives
    /// complete, the other uploads on the connection are unharmed. These tests do not reproduce CVE-2026-92392: this one
    /// passes on curl 8.17.0 too, and the same reset round run with the curl tool built with AddressSanitizer (about 20
    /// runs per code) shows no memory error and the same answers on 8.17.0 and 8.24.0. They check the behaviour on
    /// 8.24.0, not the fix.
    func testRefusedUploadsArriveCompleteAndTheOthersAreUnharmed() {
        // Its own origin: the HTTP/1.1 connection that HTTP_1_1_REQUIRED leaves in the pool must not serve other tests.
        host = "127.0.0.1"
        for code in [7, 13] {
            let session = load("hello").session
            let box = Box()
            let bodies = (0..<4).map { body(1_000_000, seed: $0 + 40 + code) }
            for (index, data) in bodies.enumerated() { _ = start("hold", upload: data) { box[index] = $0 } }
            pollHeld(4)
            let refused = body(1_000_000, seed: 50 + code)
            let id = UUID().uuidString
            let answer = blocking("reset?code=\(code)&id=\(id)", upload: refused)
            XCTAssertEqual(answer.text, report(refused), "code \(code), error \(answer.error)")
            XCTAssertEqual(blocking("seen?of=\(id)").text, "2", "code \(code): once refused, once sent again")
            _ = start("release") { _ in }
            waitForExpectations(timeout: 60)
            for (index, data) in bodies.enumerated() {
                XCTAssertEqual(box[index].text, report(data), "code \(code), stream \(index), error \(box[index].error)")
                XCTAssertEqual(box[index].session, session, "code \(code), stream \(index)")
            }
        }
    }

    /// GOAWAY for a request the server did not process: with an error code it fails, without one it is sent again.
    func testGoAway() {
        for (code, sent, status) in [(0, "2", 200), (2, "1", NSURLErrorBadServerResponse)] {
            _ = load("hello")
            let id = UUID().uuidString
            let answer = load("goaway?code=\(code)&id=\(id)")
            XCTAssertEqual(code == 0 ? (answer.text == "h2 GET" ? 200 : answer.error) : answer.error, status,
                           "code \(code): \(answer.text)")
            XCTAssertEqual(load("seen?of=\(id)").text, sent, "code \(code)")
        }
    }

    /// The connection dies without a reset, as after a change from Wi-Fi to mobile data. The request on it times out
    /// (libcurl's idle time); the next one must not take the same connection.
    func testADeadConnectionIsNotReusedAfterATimeout() throws {
        try checkDeadConnection { request in
            request.timeoutInterval = 60
            CYLCurlProtocol.setIdleTimeout(2, for: request)
        }
    }

    /// The same when the URL loading system times the task out, which reaches the protocol as a cancel.
    func testADeadConnectionIsNotReusedAfterTheLoadersTimeout() throws {
        try checkDeadConnection { $0.timeoutInterval = 3 }
    }

    /// The loader's timer runs from before the request reaches libcurl: a late start (a slow machine, here a slow log
    /// handler) must not make its timeout look like the app's own cancel, which leaves the connection in the pool.
    func testADeadConnectionIsNotReusedWhenTheRequestStartedLate() throws {
        let level = CYLCurlLogger.currentLogLevel(), handler = CYLCurlLogger.currentLogHandler()
        defer {
            CYLCurlLogger.setLogHandler(handler)
            CYLCurlLogger.setLogLevel(level)
        }
        CYLCurlLogger.setLogLevel(.info)
        CYLCurlLogger.setLogHandler { _, _, message in
            if message.hasPrefix("Starting request"), message.contains("late=1") { Thread.sleep(forTimeInterval: 1) }
        }
        try checkDeadConnection {
            $0.url = URL(string: $0.url!.absoluteString + "?late=1")
            $0.timeoutInterval = 3
        }
    }

    private func checkDeadConnection(_ limit: (NSMutableURLRequest) -> Void) throws {
        try XCTSkipIf(Fixtures.isLive || Fixtures.httpbin.host != "localhost", "needs the local server")
        let proxy = StallingProxy(to: 19448)
        defer { proxy.stop() }
        let url = URL(string: "https://127.0.0.1:\(proxy.port)/hello")!
        func answer(_ request: URLRequest) -> Answer {
            let box = Box()
            let done = DispatchSemaphore(value: 0)
            client.dataTask(with: request) { data, response, error in
                box[0] = Answer(status: (response as? HTTPURLResponse)?.statusCode ?? 0, error: (error as NSError?)?.code ?? 0,
                                body: data ?? Data(),
                                session: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "x-session") ?? "")
                done.signal()
            }.resume()
            XCTAssertEqual(done.wait(timeout: .now() + 60), .success)
            return box[0]
        }
        let first = answer(URLRequest(url: url))
        XCTAssertEqual(first.status, 200, "error \(first.error)")
        // A transfer to another server that runs across the timeout must end as usual.
        let other = expectation(description: "other server")
        client.dataTask(with: Fixtures.httpbin("delay/10")) { _, response, error in
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, String(describing: error))
            other.fulfill()
        }.resume()
        proxy.stall()
        let request = NSMutableURLRequest(url: url)
        limit(request)
        XCTAssertEqual(answer(request as URLRequest).error, NSURLErrorTimedOut)
        let second = answer(URLRequest(url: url, timeoutInterval: 8))
        XCTAssertEqual(second.status, 200, "the next request, error \(second.error)")
        XCTAssertNotEqual(second.session, first.session, "it must have a new connection")
        wait(for: [other], timeout: 30)
    }

    /// The same when the connection dies in the middle of a body, in an app's own session.
    func testAConnectionThatDiesInABodyIsNotReused() throws {
        // Its own origin: without the fix the dead connection stays in the pool and must not serve other tests.
        host = "127.0.0.1"
        func answer(_ path: String, timeout: TimeInterval) -> Answer {
            let box = Box()
            let done = DispatchSemaphore(value: 0)
            client.dataTask(with: URLRequest(url: URL(string: "https://\(host):19448/\(path)")!, timeoutInterval: timeout)) { _, response, error in
                box[0] = Answer(status: (response as? HTTPURLResponse)?.statusCode ?? 0, error: (error as NSError?)?.code ?? 0)
                done.signal()
            }.resume()
            XCTAssertEqual(done.wait(timeout: .now() + 60), .success, path)
            return box[0]
        }
        XCTAssertEqual(answer("half", timeout: 3).error, NSURLErrorTimedOut)
        let next = answer("hello", timeout: 8)
        XCTAssertEqual(next.status, 200, "the next request, error \(next.error)")
    }

    /// Two streams of one connection are reset one after the other: the second says nothing new, the connection that was
    /// opened in between stays.
    func testASecondResetOfOneConnectionLeavesTheNewOne() {
        let first = load("hello").session
        let answered = [expectation(description: "first reset"), expectation(description: "second reset")]
        for (index, delay) in [1000, 6000].enumerated() {
            client.dataTask(with: URL(string: "https://\(host):19448/later-reset?ms=\(delay)")!) { _, _, error in
                XCTAssertNotNil(error)
                answered[index].fulfill()
            }.resume()
        }
        wait(for: [answered[0]], timeout: 30)
        let between = blockingSession("hello")
        XCTAssertNotEqual(between, first, "a reset connection is not used again")
        wait(for: [answered[1]], timeout: 30)
        XCTAssertEqual(blockingSession("hello"), between, "the new connection was dropped with the old one")
    }

    /// An owner's timeout mark counts only for a transfer that it cancels and that had started before it: not for one
    /// that completes, nor when the time went by before the transfer began (the app's resolver).
    func testAnOwnersTimeoutMarkThatSaysNothingAboutTheConnectionLeavesThePool() {
        let session = load("hello").session
        func start(_ path: String, _ done: XCTestExpectation) -> (mark: () -> Void, task: URLSessionDataTask) {
            let request = NSMutableURLRequest(url: URL(string: "https://\(host):19448/\(path)")!)
            let mark = CYLCurlProtocol.timeoutMarkFor(request)
            return (mark, client.dataTask(with: request as URLRequest) { _, _, _ in done.fulfill() })
        }
        let completed = expectation(description: "completed")
        let held = start("hold", completed)
        held.task.resume()
        pollHeld(1)
        held.mark()
        XCTAssertEqual(blockingSession("release"), session)
        wait(for: [completed], timeout: 30)
        XCTAssertEqual(blockingSession("hello"), session, "a completed transfer dropped the connection")

        let cancelled = expectation(description: "cancelled")
        let early = start("hold", cancelled)
        early.mark()
        early.task.resume()
        pollHeld(1)
        early.task.cancel()
        wait(for: [cancelled], timeout: 30)
        XCTAssertEqual(blockingSession("hello"), session, "a mark from before the transfer dropped the connection")
    }

    /// The upload is paused when a 303 moves the request on: the GET has no body, so its timeout counts against the
    /// connection like any other.
    func testAPauseOfTheBodyEndsWithTheRequestThatSentIt() {
        let session = load("hello").session
        var input: InputStream?
        var output: OutputStream?
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &input, outputStream: &output)
        output!.open()
        defer { output!.close() }
        let request = NSMutableURLRequest(url: URL(string: "https://\(host):19448/see-other")!)
        request.httpMethod = "POST"
        request.httpBodyStream = input
        request.timeoutInterval = 60
        CYLCurlProtocol.setIdleTimeout(2, for: request)
        let done = expectation(description: "redirected")
        client.dataTask(with: request as URLRequest) { _, _, error in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorTimedOut)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 30)
        XCTAssertNotEqual(blockingSession("hello"), session, "the connection of the silent GET was kept")
    }

    /// The same pause ended by the URL loading system's timer says nothing about the connection either.
    func testTheLoadersTimeoutOfAPausedUploadKeepsTheConnection() {
        let session = load("hello").session
        var input: InputStream?
        var output: OutputStream?
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &input, outputStream: &output)
        output!.open()
        defer { output!.close() }
        let request = NSMutableURLRequest(url: URL(string: "https://\(host):19448/upload")!)
        request.httpMethod = "POST"
        request.httpBodyStream = input
        request.timeoutInterval = 3
        CYLCurlProtocol.setIdleTimeout(60, for: request)
        let done = expectation(description: "timed out")
        client.dataTask(with: request as URLRequest) { _, _, error in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorTimedOut)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 30)
        XCTAssertEqual(blockingSession("hello"), session, "the connection was dropped for the app's silence")
    }

    /// A pause after an answer has arrived is not the app's alone: its timeout counts against the connection.
    func testAPausedUploadThatWasAnsweredLeavesItsConnectionOnTimeout() {
        let session = load("hello").session
        var input: InputStream?
        var output: OutputStream?
        Stream.getBoundStreams(withBufferSize: 4096, inputStream: &input, outputStream: &output)
        output!.open()
        defer { output!.close() }
        let request = NSMutableURLRequest(url: URL(string: "https://\(host):19448/refuse")!)
        request.httpMethod = "POST"
        request.httpBodyStream = input
        request.timeoutInterval = 60
        CYLCurlProtocol.setIdleTimeout(2, for: request)
        let done = expectation(description: "timed out")
        client.dataTask(with: request as URLRequest) { _, _, error in
            XCTAssertEqual((error as NSError?)?.code, NSURLErrorTimedOut)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 30)
        XCTAssertNotEqual(blockingSession("hello"), session, "the connection of the unfinished answer was kept")
    }

    private func blockingSession(_ path: String) -> String {
        let answered = DispatchSemaphore(value: 0)
        let box = Box()
        client.dataTask(with: URL(string: "https://\(host):19448/\(path)")!) { _, response, _ in
            box[0] = Answer(session: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "x-session") ?? "")
            answered.signal()
        }.resume()
        XCTAssertEqual(answered.wait(timeout: .now() + 60), .success, path)
        return box[0].session
    }

    /// One stream is cancelled while others wait for their answers on the same connection.
    func testCancelledStreamLeavesTheOthersCorrect() {
        let session = load("hello").session
        let box = Box()
        let bodies = (0..<4).map { body(100_000, seed: $0 + 20) }
        for (index, data) in bodies.enumerated() { _ = start("hold", upload: data) { box[index] = $0 } }
        let cancelled = start("hold", upload: body(100_000, seed: 30)) { box[4] = $0 }
        pollHeld(5)
        cancelled.cancel()
        pollHeld(4)  // the server saw the stream reset
        _ = start("release") { _ in }
        waitForExpectations(timeout: 60)
        XCTAssertEqual(box[4].error, NSURLErrorCancelled)
        for (index, data) in bodies.enumerated() {
            XCTAssertEqual(box[index].text, report(data), "stream \(index), error \(box[index].error)")
            XCTAssertEqual(box[index].session, session, "stream \(index) went to another connection")
        }
        XCTAssertEqual(load("hello").session, session, "the connection did not survive the cancel")
    }
}

/// A TCP forwarder on a free port. `stall` stops forwarding the connections open then, without closing them.
private final class StallingProxy: @unchecked Sendable {
    let port: UInt16
    private let listener: Int32
    private let lock = NSLock()
    private var sockets: [Int32] = []
    private var stalled: Set<Int32> = []

    init(to target: UInt16) {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        self.listener = listener
        var address = Self.loopback(0)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                XCTAssertEqual(bind(listener, $0, length), 0)
                XCTAssertEqual(listen(listener, 8), 0)
                XCTAssertEqual(getsockname(listener, $0, &length), 0)
            }
        }
        port = UInt16(bigEndian: address.sin_port)
        Thread.detachNewThread { [self, listener] in
            while case let client = accept(listener, nil, nil), client >= 0 {
                let server = socket(AF_INET, SOCK_STREAM, 0)
                var there = Self.loopback(target)
                _ = withUnsafePointer(to: &there) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                }
                var one: Int32 = 1  // a write to a socket the other side closed must not end the test process
                for socket in [client, server] { setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, 4) }
                lock.withLock { sockets += [client, server] }
                Thread.detachNewThread { self.pump(client, server) }
                Thread.detachNewThread { self.pump(server, client) }
            }
        }
    }

    private static func loopback(_ port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = port.bigEndian
        return address
    }

    private func pump(_ from: Int32, _ to: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while case let count = read(from, &buffer, buffer.count), count > 0 {
            if lock.withLock({ stalled.contains(from) }) { continue }
            _ = buffer.withUnsafeBytes { write(to, $0.baseAddress, count) }
        }
        if !lock.withLock({ stalled.contains(from) }) { shutdown(to, SHUT_WR) }
    }

    func stall() { lock.withLock { stalled.formUnion(sockets) } }

    func stop() {
        lock.withLock { sockets.forEach { shutdown($0, SHUT_RDWR) } }
        close(listener)
    }
}
#endif
