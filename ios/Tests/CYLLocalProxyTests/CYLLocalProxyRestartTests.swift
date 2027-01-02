#if canImport(Network)
import Network
import XCTest
@testable import CYLLocalProxy

/// [EN] `stop()` followed by `start(preferredPort:)`: the port is kept, a taken port still falls back.
/// [CN] `stop()` 后立即 `start(preferredPort:)`：端口保持不变；被占用的端口仍回退到空闲端口。
final class CYLLocalProxyRestartTests: XCTestCase {
    private let proxy = CYLLocalProxy()

    override func tearDown() {
        proxy.stop()
        super.tearDown()
    }

    private func start(_ preferredPort: UInt16) -> UInt16 {
        let started = expectation(description: "started")
        var port: UInt16 = 0
        proxy.start(preferredPort: preferredPort) { boundPort, error in
            XCTAssertNil(error)
            port = boundPort
            started.fulfill()
        }
        wait(for: [started], timeout: 10)
        return port
    }

    func testQuickRestartsKeepThePort() {
        let first = start(0)
        var moved = 0
        for _ in 0..<60 {
            proxy.stop()
            if start(first) != first { moved += 1 }
        }
        XCTAssertEqual(moved, 0, "restarts that got another port")
    }

    func testPortOfAnotherListenerFallsBack() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let other = try NWListener(using: parameters)
        defer { other.cancel() }
        let ready = expectation(description: "other listener")
        other.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        other.newConnectionHandler = { $0.cancel() }
        other.start(queue: .main)
        wait(for: [ready], timeout: 10)
        let taken = try XCTUnwrap(other.port?.rawValue)
        let port = start(taken)
        XCTAssertNotEqual(port, 0)
        XCTAssertNotEqual(port, taken)
    }

    func testStopWinsOverAStartThatWaits() {
        let first = start(0)
        var results: [(UInt16, Error?)] = []
        let ended = expectation(description: "waiting start ended")
        // Held back, so that the three calls run before the first listener reports `.cancelled`: the start has to wait.
        proxy.queue.suspend()
        proxy.stop()
        proxy.start(preferredPort: first) { port, error in
            results.append((port, error))
            ended.fulfill()
        }
        proxy.stop()
        proxy.queue.resume()
        wait(for: [ended], timeout: 10)
        XCTAssertEqual(results.map { $0.0 }, [0])
        XCTAssertNotNil(results.first?.1)
        // Past the release of the first listener: the cancelled start must not come back.
        let settled = expectation(description: "settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { settled.fulfill() }
        wait(for: [settled], timeout: 10)
        XCTAssertEqual(proxy.port, 0)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(start(first), first)
    }
}
#endif
