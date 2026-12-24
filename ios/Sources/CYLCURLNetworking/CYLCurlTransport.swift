// [EN] The libcurl side of `SessionConfiguration.engine`: one `URLSession` with `CYLCurlProtocol`, reporting a request
// through the same events as the Cronet side. Redirects are not followed here: `Request` follows them, so cookies, the
// redirect handler and the redirect limit behave as with Cronet.
// [CN] `SessionConfiguration.engine` 的 libcurl 一侧：用安装了 `CYLCurlProtocol` 的 `URLSession` 发送，并以与 Cronet 相同的
// 事件回报。这里不跟随重定向，由 `Request` 处理，所以 Cookie、redirect handler 与次数上限和 Cronet 一致。
#if libcurl
@_spi(CYLCURLNetworking) import CYLCronet
@_spi(CYLCURLNetworking) import CYLCurl
import Foundation

/// [EN] Test hook: runs inside `CYLCurlTransport` after a session was made and before it is stored as the current one.
/// [CN] 测试钩子：在 `CYLCurlTransport` 创建会话之后、存为当前会话之前执行。
@_spi(CYLCURLNetworking) public enum CYLCurlTransportTesting {
    nonisolated(unsafe) public static var afterSessionBuilt: (() -> Void)?
    /// Runs after a request passed the accept check and before its task is made (the race the refusing protocol closes).
    nonisolated(unsafe) public static var afterAcceptCheck: (() -> Void)?
    /// The requests the transport still holds (tests: it must be 0 after every request has ended).
    public static var liveRequests: Int { CYLCurlTransport.shared.liveRequestCount }
}

/// [EN] Takes every request that `CYLCurlProtocol` did not take and fails it: the system loader must never send it.
/// [CN] 接收 `CYLCurlProtocol` 没有接收的所有请求并使其失败：系统加载器绝不能发送它。
final class CYLCurlRefusingProtocol: URLProtocol {
    static var error: URLError {
        URLError(.resourceUnavailable, userInfo: [
            NSLocalizedDescriptionKey: "The libcurl engine does not take this request. Possible reasons: the scheme is not http or https, the URL has no host, the host is outside the domain allow list or on the deny list, the path is on the path block list, the User-Agent contains HttpdnsSDK, interception is switched off, or the device uses a system proxy while isDisabledWhenUsingSystemProxy is on",
        ])
    }
    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: Self.error) }
    override func stopLoading() {
        // Nothing to stop: startLoading() already failed the request and started no work.
    }
}

final class CYLCurlTransport: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = CYLCurlTransport()

    private final class State {
        let events: CYLExchangeEvents
        /// `timeoutIntervalForRequest`: the request ends with `NSURLErrorTimedOut` when nothing happens for this long.
        let idle: TimeInterval
        var redirected = false
        var task: URLSessionTask?          // under `lock`; nil again when the request has ended
        var timer: DispatchWorkItem?       // under `lock`; the one timer of the request
        var lastActivity = DispatchTime.now()  // under `lock`
        var markTimedOut: (@Sendable () -> Void)?  // tells CYLCurl that the cancel to come is a timeout
        init(_ events: CYLExchangeEvents, idle: TimeInterval) {
            self.events = events
            self.idle = idle
        }
    }

    var liveRequestCount: Int { locked { states.count } }

    private let timerQueue = DispatchQueue(label: "com.chenyilong.cylcurlnetworking.curl.timer")

    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "com.chenyilong.cylcurlnetworking.curl"
        return queue
    }()
    private let lock = NSLock()
    private var states: [ObjectIdentifier: State] = [:]
    /// The session and the `CYLCurlProtocol` default configuration it was made from.
    private var current: (session: URLSession, base: CYLCurlConfiguration, configID: String)?
    /// The configuration ID each live session installed, removed when the session is invalid (no task is left that could need it).
    private var configIDs: [ObjectIdentifier: String] = [:]

    /// The session for the settings in force now. The default configuration is never changed in place: a `CYLCurlProtocol`
    /// setter or `CYLNetworkEngine.configure(_:)` replaces it, so a session is current exactly while the default
    /// configuration is the object it was made from. Nothing is compared, so nothing is read while a setter writes, and
    /// the session is made from the very object that is remembered: a setter cannot fall between the two.
    /// Call with `lock` held.
    private func sessionLocked() -> (session: URLSession, configID: String) {
        let base = CYLCurlProtocol.defaultConfiguration()
        if let current = current, current.base === base {
            return (current.session, current.configID)
        }
        // What `Request` does itself: redirects, cookies. No cache: the Cronet side has none.
        let curl = (base.copy(with: nil) as? CYLCurlConfiguration) ?? CYLCurlConfiguration.defaultConfiguration()
        curl.enableBuiltInRedirection = false
        curl.cacheEnabled = false
        curl.useBuiltInCookieStorage = false
        // CYLCurl's own default connect timeout is 2.5 s, short for a general client; the Cronet side has none that short.
        // A value that was assigned (also through CYLNetworkEngine.configure) is kept; an untouched default becomes 30 s.
        if !curl.connectTimeoutIsExplicit { curl.connectTimeoutInterval = 30 }
        let configuration = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: configuration, with: curl)
        // A request CYLCurl no longer takes (a setter changed the lists between the check and the task) fails
        // here instead of going to the system loader, which knows neither the engine's CA, pinning nor host mapping.
        // It must stand right behind CYLCurlProtocol: the system's own HTTP protocol, which comes before anything appended,
        // would take the request first.
        var classes = (configuration.protocolClasses ?? []).filter { $0 != CYLCurlRefusingProtocol.self }
        classes.insert(CYLCurlRefusingProtocol.self, at: (classes.firstIndex { $0 == CYLCurlProtocol.self } ?? -1) + 1)
        configuration.protocolClasses = classes
        let configID = (configuration.httpAdditionalHeaders?["X-CYLCurl-Config-ID"] as? String) ?? ""
        let made = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        configIDs[ObjectIdentifier(made)] = configID
        CYLCurlTransportTesting.afterSessionBuilt?()
        current?.session.finishTasksAndInvalidate()
        current = (made, base, configID)
        return (made, configID)
    }

    func urlSession(_ session: URLSession, didBecomeInvalidWithError _: Error?) {
        let configID = locked { configIDs.removeValue(forKey: ObjectIdentifier(session)) }
        if let configID, !configID.isEmpty { CYLCurlProtocol.removeConfiguration(forID: configID) }
    }

    /// Starts the request; the result cancels it.
    func start(_ request: URLRequest, events: CYLExchangeEvents) -> () -> Void {
        // The app's log handler runs after the lock of this object is released.
        CYLCurlLogger.holdingLogs { begin(request, events: events) }
    }

    private func begin(_ request: URLRequest, events: CYLExchangeEvents) -> () -> Void {
        var request = request
        // The idle time is kept here (one timer per request, see `timerFired`): the URL loading system would time a task
        // out when its protocol makes no client call for `timeoutInterval`, and an upload makes none, so the task gets a
        // long limit. The timer also covers what happens before libcurl runs the transfer: a resolver of the app that
        // blocks, requests queued behind it, the connect.
        let state = State(events, idle: request.timeoutInterval > 0 ? request.timeoutInterval : 60)
        // CYLCurl reports upload progress through a block on the request; the session delegate gets none for a URL protocol.
        if let mutable = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest {
            CYLCurlProtocol.setUploadProgressUpdateBlockFor(mutable) { [weak self, weak state] _, _, totalSent, totalExpected in
                // Weak: this block lives as long as the request, which the task keeps; a strong state would keep itself.
                events.sent(totalSent, totalExpected)
                if let state { self?.noteActivity(state) }
            }
            state.markTimedOut = CYLCurlProtocol.timeoutMarkFor(mutable)
            CYLCurlProtocol.setActivityBlockFor(mutable) { [weak self, weak state] in
                if let state { self?.noteActivity(state) }
            }
            mutable.timeoutInterval = 7 * 24 * 3600
            request = mutable as URLRequest
        }
        // One lock for the session, the accept check and the task: a `configure` in between cannot invalidate the session or
        // change what is checked. The check runs against the configuration the session itself carries.
        lock.lock()
        let (session, configID) = sessionLocked()
        var checked = request
        checked.setValue(configID, forHTTPHeaderField: "X-CYLCurl-Config-ID")
        // A request CYLCurl does not take (allow or deny list, intercept switch, a system proxy with
        // `isDisabledWhenUsingSystemProxy`) would go to the system loader, which knows neither the engine's CA, pinning nor
        // host mapping. Fail it instead of sending it around those.
        guard CYLCurlProtocol.canInit(with: checked) else {
            lock.unlock()
            let error = CYLCurlRefusingProtocol.error
            queue.addOperation { events.finish(error) }
            return { /* nothing started, so nothing to cancel */ }
        }
        CYLCurlTransportTesting.afterAcceptCheck?()
        let task = session.dataTask(with: request)
        state.task = task
        states[ObjectIdentifier(task)] = state
        state.lastActivity = .now()
        let item = DispatchWorkItem { [weak self, weak state] in
            if let self, let state { self.timerFired(state) }
        }
        state.timer = item
        timerQueue.asyncAfter(deadline: .now() + state.idle, execute: item)
        lock.unlock()
        task.resume()
        return { task.cancel() }
    }

    /// Something happened on the request (upload progress, the response, data): only the time is stored. One timer per
    /// request looks at it when it fires.
    private func noteActivity(_ state: State) {
        lock.lock()
        state.lastActivity = .now()
        lock.unlock()
    }

    /// The timer of a request fired: the request ends if the idle time is really over, otherwise the timer is set again for
    /// the rest. Removing the state is what decides who ends the request (this timer, or `didCompleteWithError`), so a timer
    /// that fires next to a normal end changes nothing.
    private func timerFired(_ state: State) {
        lock.lock()
        guard let task = state.task, states[ObjectIdentifier(task)] === state else {
            lock.unlock()
            return
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - state.lastActivity.uptimeNanoseconds) / 1e9
        if elapsed < state.idle - 0.001 {
            let item = DispatchWorkItem { [weak self, weak state] in
                if let self, let state { self.timerFired(state) }
            }
            state.timer = item
            timerQueue.asyncAfter(deadline: .now() + (state.idle - elapsed), execute: item)
            lock.unlock()
            return
        }
        removeLocked(task)
        lock.unlock()
        // Cancelled before the caller hears of the timeout: the transfer is then ended before the next request starts.
        state.markTimedOut?()
        task.cancel()
        state.events.finish(URLError(.timedOut))
    }

    /// Takes the request out: nothing of it stays behind (the task, the timer). Call with `lock` held.
    @discardableResult
    private func removeLocked(_ task: URLSessionTask) -> State? {
        guard let state = states.removeValue(forKey: ObjectIdentifier(task)) else { return nil }
        state.timer?.cancel()
        state.timer = nil
        state.task = nil
        return state
    }

    private static func head(of response: HTTPURLResponse, fallback: URL?) -> CYLHead {
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            headers["\(name)"] = "\(value)"
        }
        return CYLHead(url: response.url?.absoluteString ?? fallback?.absoluteString ?? "", status: response.statusCode,
                       headers: headers)
    }

    private func state(_ task: URLSessionTask) -> State? { locked { states[ObjectIdentifier(task)] } }

    private func locked<Value>(_ work: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let state = state(dataTask), let http = response as? HTTPURLResponse else { return completionHandler(.cancel) }
        let head = Self.head(of: http, fallback: dataTask.originalRequest?.url)
        let headers = head.headers
        // What `Request` follows: these five statuses with a Location. Another 3xx (300, 304, 305) is the response itself.
        if [301, 302, 303, 307, 308].contains(head.status),
           let location = headers.first(where: { $0.key.lowercased() == "location" })?.value, !location.isEmpty {
            state.redirected = true
            _ = state.events.redirect(head, location)
            return completionHandler(.cancel)
        }
        noteActivity(state)
        state.events.response(head)
        completionHandler(.allow)
    }

    /// CYLCurl hands a redirect to the session when it does not follow it itself. `Request` follows it (or not), so
    /// the redirect is reported and the session is told to stop here.
    func urlSession(_: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
        guard let state = state(task), !state.redirected else { return }
        let head = Self.head(of: response, fallback: task.originalRequest?.url)
        guard [301, 302, 303, 307, 308].contains(head.status),
              let raw = head.headers.first(where: { $0.key.lowercased() == "location" })?.value, !raw.isEmpty else { return }
        // The system has made a URL of the Location (spaces and non-ASCII escaped; iOS 15 and 16 fail on the raw text).
        let location = newRequest.url?.absoluteString ?? raw
        state.redirected = true
        _ = state.events.redirect(head, location)
        task.cancel()
    }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let state = state(dataTask) else { return }
        noteActivity(state)
        state.events.data(data)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let state = locked({ removeLocked(task) }) else { return }
        if !state.redirected { state.events.finish(error) }
    }
}
#endif
