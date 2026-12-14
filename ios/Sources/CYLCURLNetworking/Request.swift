@_spi(CYLCURLNetworking) import CYLCronet
import Foundation

public typealias RequestModifier = (inout URLRequest) throws -> Void

/// One request: built, adapted, sent through Cronet, redirected, validated and retried. Subclasses keep the body.
public class Request {
    private static let redirectLimit = 20

    public let session: Session
    let interceptor: RequestInterceptor?
    private let make: () throws -> URLRequest
    let queue = DispatchQueue(label: "com.chenyilong.cylcurlnetworking.request")

    /// The request that was last sent, without the cookies added to it.
    public private(set) var request: URLRequest?
    public internal(set) var response: HTTPURLResponse?
    public private(set) var error: AFError?
    public private(set) var retryCount = 0

    public let uploadProgress = Progress(totalUnitCount: 0)
    public let downloadProgress = Progress(totalUnitCount: 0)
    private var uploadProgressHandler: (queue: DispatchQueue, closure: (Progress) -> Void)?
    private var downloadProgressHandler: (queue: DispatchQueue, closure: (Progress) -> Void)?

    private let lock = NSLock()
    private var validators: [() -> AFError?] = []
    private var redirectHandler: RedirectHandler?
    private var credential: HTTPHeader?

    private var task: CYLCronetTask?
    private var attempt = 0
    private var redirects = 0
    private var finished = false
    private var handlers: [() -> Void] = []

    init(session: Session, interceptor: RequestInterceptor?, make: @escaping () throws -> URLRequest) {
        self.session = session
        self.interceptor = interceptor
        self.make = make
    }

    /// Starts on the next turn of the request's queue. `Session` calls it once, after the initializer.
    func resumeOnCreation() {
        queue.async { self.begin() }
    }

    // MARK: Configuration

    @discardableResult
    public func redirect(using handler: RedirectHandler) -> Self {
        locked { redirectHandler = handler }
        return self
    }

    @discardableResult
    public func authenticate(username: String, password: String) -> Self {
        locked { credential = .authorization(username: username, password: password) }
        return self
    }

    @discardableResult
    public func uploadProgress(queue: DispatchQueue = .main, closure: @escaping (Progress) -> Void) -> Self {
        locked { uploadProgressHandler = (queue, closure) }
        return self
    }

    @discardableResult
    public func downloadProgress(queue: DispatchQueue = .main, closure: @escaping (Progress) -> Void) -> Self {
        locked { downloadProgressHandler = (queue, closure) }
        return self
    }

    @discardableResult
    public func cancel() -> Self {
        queue.async {
            guard !self.finished else { return }
            self.attempt += 1
            self.task?.cancel()
            self.end(.explicitlyCancelled)
        }
        return self
    }

    func addValidator(_ validator: @escaping () -> AFError?) {
        locked { validators.append(validator) }
    }

    /// The transport error, or else what the first failing validator says.
    var validatedError: AFError? {
        if let error = error { return error }
        guard response != nil else { return nil }
        for validator in locked({ validators }) {
            if let failure = validator() { return failure }
        }
        return nil
    }

    /// Runs `block` on the request's queue once the request has ended.
    func whenFinished(_ block: @escaping () -> Void) {
        queue.async {
            if self.finished {
                block()
            } else {
                self.handlers.append(block)
            }
        }
    }

    // MARK: Hooks for subclasses, on `queue`

    func resetBody() {}
    func receive(_: Data) throws {}
    func finalize() {}

    // MARK: Sending

    private func begin() {
        guard !finished else { return }
        redirects = 0
        do {
            var urlRequest = try make()
            for header in session.defaultHeaders where urlRequest.value(forHTTPHeaderField: header.name) == nil {
                urlRequest.setValue(header.value, forHTTPHeaderField: header.name)
            }
            if let credential = locked({ credential }) {
                urlRequest.setValue(credential.value, forHTTPHeaderField: credential.name)
            }
            adapt(urlRequest)
        } catch {
            end(error.asAFError(or: .createURLRequestFailed(error: error)))
        }
    }

    private func adapt(_ urlRequest: URLRequest) {
        let adapters: [RequestAdapter] = [interceptor, session.interceptor].compactMap { $0 }
        Interceptor(adapters: adapters).adapt(urlRequest, for: session) { result in
            self.queue.async {
                switch result {
                case let .success(adapted): self.send(adapted)
                case let .failure(error): self.complete(.requestAdaptationFailed(error: error))
                }
            }
        }
    }

    private func send(_ urlRequest: URLRequest) {
        guard !finished else { return }
        request = urlRequest
        response = nil
        attempt += 1
        resetBody()
        downloadProgress.completedUnitCount = 0
        guard let url = urlRequest.url else { return complete(.invalidURL(url: "")) }
        var headers = urlRequest.allHTTPHeaderFields ?? [:]
        // Cronet sets these itself, and only decodes what it asked for.
        for name in headers.keys where ["accept-encoding", "content-length"].contains(name.lowercased()) {
            headers[name] = nil
        }
        if let cookies = cookies(for: urlRequest), urlRequest.value(forHTTPHeaderField: "Cookie") == nil {
            headers.merge(HTTPCookie.requestHeaderFields(with: cookies)) { _, new in new }
        }
        do {
            task = try CYLCronet.stream(url: url.absoluteString, method: urlRequest.httpMethod ?? "GET",
                                        headers: headers, body: Request.body(of: urlRequest),
                                        idleTimeout: urlRequest.timeoutInterval, events: events(for: attempt, url: url))
        } catch {
            complete(.sessionTaskFailed(error: CronetErrors.urlError(error, url: url)))
        }
    }

    /// Events of an attempt that has been replaced or has ended are dropped.
    private func events(for id: Int, url: URL) -> CYLExchangeEvents {
        let onQueue = { (work: @escaping () -> Void) in
            self.queue.async {
                if id == self.attempt && !self.finished { work() }
            }
        }
        return CYLExchangeEvents(
            redirect: { head, location in
                onQueue { self.follow(head, to: location) }
                return false
            },
            response: { head in onQueue { self.accept(head) } },
            data: { data in onQueue { self.collect(data) } },
            sent: { done, total in
                onQueue { self.report(self.uploadProgress, done, total, to: self.locked { self.uploadProgressHandler }) }
            },
            finish: { error in
                onQueue {
                    self.complete(error.map { .sessionTaskFailed(error: CronetErrors.urlError($0, url: url)) })
                }
            })
    }

    private func accept(_ head: CYLHead) {
        response = urlResponse(head)
        let length = head.headers.first { $0.key.lowercased() == "content-length" }?.value
        let encoded = head.headers.contains { $0.key.lowercased() == "content-encoding" }
        // The length is of the encoded body, so it says nothing about the bytes that arrive.
        downloadProgress.totalUnitCount = encoded ? -1 : length.flatMap { Int64($0) } ?? -1
    }

    private func collect(_ data: Data) {
        do {
            try receive(data)
        } catch {
            attempt += 1
            task?.cancel()
            return complete(.sessionTaskFailed(error: error))
        }
        report(downloadProgress, downloadProgress.completedUnitCount + Int64(data.count),
               downloadProgress.totalUnitCount, to: locked { downloadProgressHandler })
    }

    private func report(_ progress: Progress, _ done: Int64, _ total: Int64,
                        to handler: (queue: DispatchQueue, closure: (Progress) -> Void)?) {
        progress.totalUnitCount = total
        progress.completedUnitCount = done
        if let handler = handler {
            handler.queue.async { handler.closure(progress) }
        }
    }

    // MARK: Redirects and cookies

    private func follow(_ head: CYLHead, to location: String) {
        guard let current = request else { return }
        let redirected = urlResponse(head)
        redirects += 1
        guard redirects <= Request.redirectLimit,
              let target = URL(string: location, relativeTo: redirected.url)?.absoluteURL else {
            return complete(.sessionTaskFailed(error: URLError(.httpTooManyRedirects)))
        }
        var next = current
        next.url = target
        let method = current.httpMethod ?? "GET"
        if head.status == 303 && method != "HEAD" || (head.status == 301 || head.status == 302) && method == "POST" {
            next.httpMethod = "GET"
            next.httpBody = nil
            next.httpBodyStream = nil
            next.setValue(nil, forHTTPHeaderField: "Content-Type")
        }
        if target.host != redirected.url?.host {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        let id = attempt
        let decide: (URLRequest?) -> Void = { chosen in
            self.queue.async {
                guard id == self.attempt, !self.finished else { return }
                if let chosen = chosen {
                    self.send(chosen)
                } else {
                    self.response = redirected
                    self.complete(nil)
                }
            }
        }
        if let handler = locked({ redirectHandler }) ?? session.redirectHandler {
            handler.redirect(for: self, to: next, response: redirected, completion: decide)
        } else {
            decide(next)
        }
    }

    private func cookies(for urlRequest: URLRequest) -> [HTTPCookie]? {
        guard session.configuration.httpShouldSetCookies, urlRequest.httpShouldHandleCookies, let url = urlRequest.url,
              let cookies = session.configuration.httpCookieStorage?.cookies(for: url), !cookies.isEmpty
        else { return nil }
        return cookies
    }

    /// The response of one hop, after its cookies are stored.
    private func urlResponse(_ head: CYLHead) -> HTTPURLResponse {
        let url = URL(string: head.url) ?? request!.url!
        if session.configuration.httpShouldSetCookies && request?.httpShouldHandleCookies == true {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: head.headers, for: url)
            session.configuration.httpCookieStorage?.setCookies(cookies, for: url,
                                                               mainDocumentURL: request?.mainDocumentURL)
        }
        return HTTPURLResponse(url: url, statusCode: head.status, httpVersion: "HTTP/1.1", headerFields: head.headers)!
    }

    // MARK: Ending

    /// The attempt is over: ask the retriers about a failure, or end.
    private func complete(_ failure: AFError?) {
        guard !finished else { return }
        error = failure
        let retriers: [RequestRetrier] = [interceptor, session.interceptor].compactMap { $0 }
        guard let problem = validatedError, !retriers.isEmpty else { return end(validatedError) }
        let id = attempt
        Interceptor(retriers: retriers).retry(self, for: session, dueTo: problem) { result in
            self.queue.async {
                guard id == self.attempt, !self.finished else { return }
                self.apply(result, to: problem)
            }
        }
    }

    private func apply(_ result: RetryResult, to problem: AFError) {
        var delay: TimeInterval = 0
        switch result {
        case .doNotRetry: return end(problem)
        case let .doNotRetryWithError(retryError):
            return end(.requestRetryFailed(retryError: retryError, originalError: problem))
        case let .retryWithDelay(seconds): delay = seconds
        case .retry: break
        }
        retryCount += 1
        error = nil
        let id = attempt
        queue.asyncAfter(deadline: .now() + delay) {
            if id == self.attempt { self.begin() }
        }
    }

    private func end(_ failure: AFError?) {
        finished = true
        error = failure
        task = nil
        finalize()
        handlers.forEach { $0() }
        handlers = []
    }

    /// `URLRequestConvertible` may give the body as a stream.
    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = stream.read(&chunk, maxLength: chunk.count)
            if count <= 0 { break }
            data.append(chunk, count: count)
        }
        return data
    }

    private func locked<Value>(_ work: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }
}
