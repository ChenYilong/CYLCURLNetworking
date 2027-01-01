// Connections that must not be used again. Part of CYLCurlHTTP2Tests (libcurl engine only).

#if libcurl && !Cronet
import CryptoKit
import XCTest
@_spi(CYLCURLNetworking) import CYLCurl

extension CYLCurlHTTP2Tests {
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
        // It failed on CI only: the failure message says what the library saw of each request, and when.
        let level = CYLCurlLogger.currentLogLevel(), handler = CYLCurlLogger.currentLogHandler()
        defer {
            CYLCurlLogger.setLogHandler(handler)
            CYLCurlLogger.setLogLevel(level)
        }
        let trace = Trace()
        CYLCurlLogger.setLogLevel(.info)
        CYLCurlLogger.setLogHandler { _, _, message in
            let kept = ["Starting request", "Received response", "Transfer failed"]
            if kept.contains(where: message.hasPrefix) { trace.add(message) }
        }
        func answer(_ path: String, timeout: TimeInterval) -> Answer {
            let box = Box()
            let done = DispatchSemaphore(value: 0)
            trace.add("resume /\(path)")
            let url = URL(string: "https://\(host):19448/\(path)")!
            client.dataTask(with: URLRequest(url: url, timeoutInterval: timeout)) { _, response, error in
                box[0] = Answer(status: (response as? HTTPURLResponse)?.statusCode ?? 0, error: (error as NSError?)?.code ?? 0)
                done.signal()
            }.resume()
            XCTAssertEqual(done.wait(timeout: .now() + 60), .success, path)
            trace.add("end /\(path)")
            return box[0]
        }
        XCTAssertEqual(answer("half", timeout: 3).error, NSURLErrorTimedOut)
        let next = answer("hello", timeout: 8)
        XCTAssertEqual(next.status, 200, "the next request, error \(next.error); \(trace.text)")
    }

    private final class Trace: @unchecked Sendable {
        private let lock = NSLock()
        private let start = DispatchTime.now().uptimeNanoseconds
        private var lines: [String] = []
        func add(_ line: String) {
            let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            lock.withLock { lines.append(String(format: "+%.3f ", seconds) + line) }
        }
        var text: String { lock.withLock { lines.joined(separator: " | ") } }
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
}

#endif
