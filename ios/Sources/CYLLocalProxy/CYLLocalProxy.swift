import Foundation

/// Host name to IP addresses for the proxy (for example HTTPDNS answers). Thread-safe; plain Foundation.
public final class CYLProxyHostTable {
    private let lock = NSLock()
    private var table: [String: [String]] = [:]
    private var resolverBlock: ((String) -> [String]?)?

    public init() {}

    /// Replaces the mapping. Keys are matched case-insensitively. Values that are not IP literals are ignored.
    public func set(_ hostAddresses: [String: [String]]) {
        var t: [String: [String]] = [:]
        for (host, ips) in hostAddresses { t[host.lowercased()] = ips.filter(CYLProxyRequestHead.isIPLiteral) }
        lock.lock(); table = t; lock.unlock()
    }

    /// Called when the table has no entry for a host, for example to read an HTTPDNS SDK's cache. May block.
    public var resolver: ((String) -> [String]?)? {
        get { lock.lock(); defer { lock.unlock() }; return resolverBlock }
        set { lock.lock(); resolverBlock = newValue; lock.unlock() }
    }

    /// Mapped IP literals for `host`, from the table, else from the resolver. Empty means "use the system DNS".
    public func addresses(for host: String) -> [String] {
        let key = host.lowercased()
        lock.lock()
        let mapped = table[key]
        let resolver = resolverBlock
        lock.unlock()
        if let mapped = mapped, !mapped.isEmpty { return mapped }
        return (resolver?(key) ?? []).filter(CYLProxyRequestHead.isIPLiteral)
    }
}

#if canImport(Network)
import Network
#if canImport(UIKit)
import UIKit
#endif

/// A local HTTP proxy for WKWebView traffic with IP direct connection (HTTPDNS).
///
/// On iOS 17 and later `apply(to:)` sets the website data store's `proxyConfigurations` to this proxy. For
/// `https://` and `wss://` WebKit sends `CONNECT host:443`; the proxy connects to the IP from `setHostMappings` or
/// `hostTable.resolver` and then only relays bytes. TLS stays between WebKit and the server, so SNI and the
/// certificate check use the real host name, and no certificate is installed. Plain `http://` requests in absolute
/// form are forwarded in origin form with `Connection: close`.
///
/// The proxy listens on 127.0.0.1 only. iOS suspends the app in the background and may tear the listener down; the
/// proxy restarts it when the app returns to the foreground, on the same port when it can. If the port changes,
/// `portDidChange` runs and `apply(to:)` must be called again.
@objc public final class CYLLocalProxy: NSObject {
    @objc public static let shared = CYLLocalProxy()

    public let hostTable = CYLProxyHostTable()

    /// When every mapped address fails, also try the host name with the system DNS. Default true.
    @objc public var fallbackToSystemDNS = true
    @objc public var connectTimeout: TimeInterval = 10
    /// Called on the main queue after a restart moved the proxy to another port.
    @objc public var portDidChange: ((UInt16) -> Void)?
    /// Called on the proxy's queue for each tunnel or request: host, port, the address used (nil on failure), error.
    public var connectionLogger: ((String, UInt16, String?, Error?) -> Void)?

    /// Internal so that a test can suspend it and order the calls made meanwhile.
    let queue = DispatchQueue(label: "com.chenyilong.cyllocalproxy")
    private var listener: NWListener?
    private let portLock = NSLock()
    private var portValue: UInt16 = 0
    /// Written on `queue`; read from any thread through the lock.
    private var currentPort: UInt16 {
        get { portLock.lock(); defer { portLock.unlock() }; return portValue }
        set { portLock.lock(); portValue = newValue; portLock.unlock() }
    }
    private var wantsRunning = false
    // Everything below is used on `queue` only.
    /// Cancelled listeners that have not reported `.cancelled` yet: until then their port is still taken.
    private var retiring: [NWListener] = []
    private var waitingForRelease: [() -> Void] = []
    private static let releaseLimit: TimeInterval = 1
    private var startScheduled = false
    private var stopCount = 0
    private var pendingStarts: [(UInt16, Error?) -> Void] = []
    private var foregroundObserver: NSObjectProtocol?

    /// The listening port, or 0 when stopped. Safe to read from any thread.
    @objc public var port: UInt16 { currentPort }

    /// Replaces the host-to-IP mapping (for example when HTTPDNS answers). Applies to new connections.
    @objc public func setHostMappings(_ hostMappings: [String: String]) {
        hostTable.set(hostMappings.mapValues { [$0] })
    }

    /// Like `setHostMappings`, with several addresses per host, tried in order.
    @objc public func setHostAddresses(_ hostAddresses: [String: [String]]) {
        hostTable.set(hostAddresses)
    }

    /// Starts listening on 127.0.0.1 and calls `completion` on the main queue with the port, or with an error.
    /// `preferredPort` 0 lets the system choose; a taken preferred port falls back to a free one. Right after `stop()`
    /// the listener starts once the old one has released its port (at most 1 s later), so the same port can be taken
    /// again. A `stop()` before the port is reported ends this start with `completion(0, NWError.posix(.ECANCELED))`.
    @objc public func start(preferredPort: UInt16 = 0, completion: @escaping (UInt16, Error?) -> Void) {
        queue.async {
            self.wantsRunning = true
            self.observeForeground()
            if self.listener != nil, self.currentPort != 0 {
                let p = self.currentPort
                DispatchQueue.main.async { completion(p, nil) }
                return
            }
            // While a start is under way, a second call only waits for its result.
            self.pendingStarts.append(completion)
            if self.listener == nil, !self.startScheduled { self.scheduleStart(preferredPort: preferredPort) }
        }
    }

    /// Stops listening. Tunnels already open keep running until either side closes.
    @objc public func stop() {
        queue.async {
            self.wantsRunning = false
            self.stopCount += 1
            self.startScheduled = false
            self.retireListener()
            self.currentPort = 0
            self.finishStarts(0, NWError.posix(.ECANCELED))
        }
    }

    // MARK: Listener

    private func finishStarts(_ port: UInt16, _ error: Error?) {
        let completions = pendingStarts
        pendingStarts = []
        guard !completions.isEmpty else { return }
        DispatchQueue.main.async { completions.forEach { $0(port, error) } }
    }

    private func retireListener() {
        guard let old = listener else { return }
        listener = nil
        retiring.append(old)
        old.cancel()
        queue.asyncAfter(deadline: .now() + Self.releaseLimit) { [weak self, weak old] in
            if let old = old { self?.released(old) }
        }
    }

    private func released(_ old: NWListener) {
        retiring.removeAll { $0 === old }
        guard retiring.isEmpty else { return }
        let work = waitingForRelease
        waitingForRelease = []
        work.forEach { $0() }
    }

    /// Starts a listener once the cancelled ones have released their ports, unless `stop()` is called first.
    private func scheduleStart(preferredPort: UInt16) {
        startScheduled = true
        let stops = stopCount
        let start = { [weak self] in
            guard let self = self, self.stopCount == stops else { return }
            self.startScheduled = false
            self.startListener(preferredPort: preferredPort, allowFallback: true)
        }
        if retiring.isEmpty { start() } else { waitingForRelease.append(start) }
    }

    private func startListener(preferredPort: UInt16, allowFallback: Bool) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: preferredPort) ?? .any)
        parameters.allowLocalEndpointReuse = true
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            if allowFallback && preferredPort != 0 {
                startListener(preferredPort: 0, allowFallback: false)
            } else if !pendingStarts.isEmpty {
                // A failed restart keeps the old port, so the next one still reports a change.
                currentPort = 0
                finishStarts(0, error)
            }
            return
        }
        var wasReady = false
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self = self, let listener = listener else { return }
            if case .cancelled = state { self.released(listener); return }
            guard self.listener === listener else { return }
            switch state {
            case .ready:
                wasReady = true
                let old = self.currentPort
                let p = listener.port?.rawValue ?? 0
                self.currentPort = p
                self.finishStarts(p, nil)
                if old != 0, old != p, let change = self.portDidChange {
                    DispatchQueue.main.async { change(p) }
                }
            case .failed(let error):
                self.retireListener()
                if !wasReady, allowFallback, preferredPort != 0 {
                    self.startListener(preferredPort: 0, allowFallback: false)
                } else if !wasReady, !self.pendingStarts.isEmpty {
                    self.currentPort = 0
                    self.finishStarts(0, error)
                } else if self.wantsRunning {
                    // Torn down while running (for example after a suspension): listen again, on the same port if possible.
                    self.scheduleStart(preferredPort: self.currentPort)
                }
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func observeForeground() {
        #if canImport(UIKit) && !os(watchOS)
        guard foregroundObserver == nil else { return }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self = self else { return }
            self.queue.async {
                guard self.wantsRunning else { return }
                if let listener = self.listener, case .ready = listener.state { return }
                // A first start or a restart that is still under way reports its own port.
                if self.startScheduled || (self.listener != nil && self.currentPort == 0) { return }
                self.retireListener()
                self.scheduleStart(preferredPort: self.currentPort)
            }
        }
        #endif
    }

    // MARK: Connections

    private func accept(_ client: NWConnection) {
        client.start(queue: queue)
        readHead(client, buffer: [])
    }

    private func readHead(_ client: NWConnection, buffer: [UInt8]) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else { client.cancel(); return }
            var bytes = buffer
            if let data = data { bytes.append(contentsOf: data) }
            if let end = CYLProxyRequestHead.headEnd(in: bytes) {
                let head = Array(bytes[..<end])
                let extra = Array(bytes[end...])
                self.handle(client, head: head, extra: extra)
            } else if error != nil || isComplete || bytes.count > CYLProxyRequestHead.maxHeadLength {
                client.cancel()
            } else {
                self.readHead(client, buffer: bytes)
            }
        }
    }

    private func handle(_ client: NWConnection, head: [UInt8], extra: [UInt8]) {
        guard let request = CYLProxyRequestHead(head: head) else {
            respondAndClose(client, CYLProxyRequestHead.errorResponse(400, "Bad Request"))
            return
        }
        var endpoints: [(NWEndpoint, String)] = []
        let mapped = hostTable.addresses(for: request.host)
        let port = NWEndpoint.Port(rawValue: request.port)!
        for ip in mapped {
            let literal = ip.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            endpoints.append((.hostPort(host: NWEndpoint.Host(literal), port: port), literal))
        }
        if mapped.isEmpty || fallbackToSystemDNS {
            endpoints.append((.hostPort(host: NWEndpoint.Host(request.host), port: port), request.host))
        }
        connect(endpoints, request: request, lastError: nil) { [weak self] upstream in
            guard let self = self else { return }
            guard let upstream = upstream else {
                self.respondAndClose(client, CYLProxyRequestHead.errorResponse(502, "Bad Gateway"))
                return
            }
            var first: [UInt8] = request.isConnect ? [] : request.originFormHead(from: head)
            first.append(contentsOf: extra)
            if request.isConnect {
                client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { error in
                    if error != nil { client.cancel(); upstream.cancel() } else { self.startRelay(client, upstream, sending: first) }
                })
            } else {
                self.startRelay(client, upstream, sending: first)
            }
        }
    }

    /// Sends what is already buffered for the server, then pipes both directions.
    private func startRelay(_ client: NWConnection, _ upstream: NWConnection, sending first: [UInt8]) {
        if !first.isEmpty {
            upstream.send(content: Data(first), completion: .contentProcessed { _ in
                // A failed send also fails the upstream connection, which `relay` handles.
            })
        }
        relay(client, upstream)
    }

    /// Tries the endpoints in order; calls `done` with the first connection that becomes ready, or nil.
    private func connect(_ endpoints: [(NWEndpoint, String)], request: CYLProxyRequestHead, lastError: Error?,
                         done: @escaping (NWConnection?) -> Void) {
        guard let (endpoint, label) = endpoints.first else {
            connectionLogger?(request.host, request.port, nil, lastError)
            done(nil)
            return
        }
        let rest = Array(endpoints.dropFirst())
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = max(1, Int(connectTimeout))
        let connection = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
        var finished = false
        let finish: (Bool, Error?) -> Void = { [weak self] ok, error in
            guard !finished else { return }
            finished = true
            connection.stateUpdateHandler = nil
            if ok {
                self?.connectionLogger?(request.host, request.port, label, nil)
                done(connection)
            } else {
                connection.cancel()
                self?.connect(rest, request: request, lastError: error, done: done)
            }
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready: finish(true, nil)
            case .failed(let error), .waiting(let error): finish(false, error)
            case .cancelled: finish(false, nil)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + connectTimeout + 1) { finish(false, nil) }
    }

    /// Relays both directions. End of stream on one side half-closes the other; the second to finish cancels both.
    private func relay(_ a: NWConnection, _ b: NWConnection) {
        var finishedDirections = 0
        let directionDone: (Bool) -> Void = { failed in
            finishedDirections += 1
            if failed || finishedDirections == 2 {
                a.cancel()
                b.cancel()
            }
        }
        pump(from: a, to: b, done: directionDone)
        pump(from: b, to: a, done: directionDone)
    }

    private func pump(from: NWConnection, to: NWConnection, done: @escaping (Bool) -> Void) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            let halfClose = {
                to.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
            }
            if let data = data, !data.isEmpty {
                to.send(content: data, completion: .contentProcessed { sendError in
                    if sendError != nil { done(true); return }
                    if isComplete { halfClose(); done(false) } else { self?.pump(from: from, to: to, done: done) }
                })
            } else if error != nil {
                done(true)
            } else if isComplete {
                halfClose()
                done(false)
            } else {
                self?.pump(from: from, to: to, done: done)
            }
        }
    }

    private func respondAndClose(_ client: NWConnection, _ bytes: [UInt8]) {
        client.send(content: Data(bytes), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            client.cancel()
        })
    }
}

#if canImport(WebKit)
import WebKit

@available(iOS 17.0, macOS 14.0, *)
extension CYLLocalProxy {
    /// Sends the data store's network traffic (every WKWebView that uses it) through this proxy. Call after `start`
    /// has reported a port, and again from `portDidChange`.
    @objc public func apply(to dataStore: WKWebsiteDataStore) {
        let p = port
        guard p != 0, let nwPort = NWEndpoint.Port(rawValue: p) else { return }
        dataStore.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: nwPort))]
    }

    /// Removes the proxy from the data store.
    @objc public func remove(from dataStore: WKWebsiteDataStore) {
        dataStore.proxyConfigurations = []
    }
}
#endif
#endif
