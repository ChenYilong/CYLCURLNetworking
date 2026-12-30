// The forwarder of the dead connection tests of CYLCurlHTTP2Tests (libcurl engine only).

#if libcurl && !Cronet

import XCTest

/// A TCP forwarder on a free port. `stall` stops forwarding the connections open then, without closing them.
final class StallingProxy: @unchecked Sendable {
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
