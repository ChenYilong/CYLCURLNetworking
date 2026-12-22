// [EN] The libcurl side of `SessionConfiguration.engine`: one `URLSession` with `CYLCurlProtocol`, reporting a request
// through the same events as the Cronet side. Redirects are not followed here: `Request` follows them, so cookies, the
// redirect handler and the redirect limit behave as with Cronet.
// [CN] `SessionConfiguration.engine` 的 libcurl 一侧：用安装了 `CYLCurlProtocol` 的 `URLSession` 发送，并以与 Cronet 相同的
// 事件回报。这里不跟随重定向，由 `Request` 处理，所以 Cookie、redirect handler 与次数上限和 Cronet 一致。
#if libcurl
@_spi(CYLCURLNetworking) import CYLCronet
import CYLCurl
import Foundation

final class CYLCurlTransport: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = CYLCurlTransport()

    private final class State {
        let events: CYLExchangeEvents
        var redirected = false
        init(_ events: CYLExchangeEvents) { self.events = events }
    }

    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "com.chenyilong.cylcurlnetworking.curl"
        return queue
    }()
    private let lock = NSLock()
    private var states: [Int: State] = [:]
    private lazy var session: URLSession = {
        // The app's settings (host mapping, CA, pinning), except what `Request` does itself.
        let curl = (CYLCurlProtocol.defaultConfiguration().copy(with: nil) as? CYLCurlConfiguration)
            ?? CYLCurlConfiguration.defaultConfiguration()
        curl.enableBuiltInRedirection = false
        curl.cacheEnabled = false
        let configuration = URLSessionConfiguration.ephemeral
        CYLCurlProtocol.install(into: configuration, with: curl)
        return URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }()

    /// Starts the request; the result cancels it.
    func start(_ request: URLRequest, events: CYLExchangeEvents) -> () -> Void {
        let task = session.dataTask(with: request)
        locked { states[task.taskIdentifier] = State(events) }
        task.resume()
        return { task.cancel() }
    }

    private static func head(of response: HTTPURLResponse, fallback: URL?) -> CYLHead {
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            headers["\(name)"] = "\(value)"
        }
        return CYLHead(url: response.url?.absoluteString ?? fallback?.absoluteString ?? "", status: response.statusCode,
                       headers: headers)
    }

    private func state(_ task: URLSessionTask) -> State? { locked { states[task.taskIdentifier] } }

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
        if (300..<400).contains(head.status),
           let location = headers.first(where: { $0.key.lowercased() == "location" })?.value {
            state.redirected = true
            _ = state.events.redirect(head, location)
            return completionHandler(.cancel)
        }
        state.events.response(head)
        completionHandler(.allow)
    }

    /// CYLCurl hands a redirect to the session when it does not follow it itself. `Request` follows it (or not), so
    /// the redirect is reported and the session is told to stop here.
    func urlSession(_: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
        guard let state = state(task), !state.redirected else { return }
        let head = Self.head(of: response, fallback: task.originalRequest?.url)
        guard let location = head.headers.first(where: { $0.key.lowercased() == "location" })?.value else { return }
        state.redirected = true
        _ = state.events.redirect(head, location)
        task.cancel()
    }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        state(dataTask)?.events.data(data)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didSendBodyData _: Int64, totalBytesSent: Int64,
                    totalBytesExpectedToSend: Int64) {
        state(task)?.events.sent(totalBytesSent, totalBytesExpectedToSend)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let state = locked({ states.removeValue(forKey: task.taskIdentifier) }) else { return }
        if !state.redirected { state.events.finish(error) }
    }
}
#endif
