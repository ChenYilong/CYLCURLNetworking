@_spi(CYLCURLNetworking) import CYLCronet
import Foundation

public typealias RequestModifier = (inout URLRequest) throws -> Void

/// One request: built, adapted, sent through Cronet, redirected, validated and retried. Subclasses keep the body.
public class Request {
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

    /// Cancels the attempt that is running.
    private var cancelTask: (() -> Void)?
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
            self.cancelTask?()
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

    func resetBody() {
        // Nothing to discard: only subclasses keep a body.
    }

    func receive(_: Data) throws {
        // Overridden by every request type that is created.
    }

    func finalize() {
        // Only a download has something left to do.
    }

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

    /// The body of the last request that gave it as a stream.
    private var streamedBody: (stream: InputStream, data: Result<Data, Error>)?

    private func send(_ urlRequest: URLRequest) {
        guard !finished else { return }
        request = urlRequest
        response = nil
        attempt += 1
        resetBody()
        downloadProgress.completedUnitCount = 0
        guard let url = urlRequest.url else { return complete(.invalidURL(url: "")) }
        var headers = CYLHop.headers(of: urlRequest, cookies: cookieStorage)
        // A part of a compressed answer cannot be decoded: with `Range`, ask for what the app asked, or for no encoding
        // (`CYLHop.headers` removes the app's value).
        if urlRequest.value(forHTTPHeaderField: "Range") != nil, session.configuration.engine == .libcurl {
            headers["Accept-Encoding"] = urlRequest.value(forHTTPHeaderField: "Accept-Encoding") ?? "identity"
        }
        // A line break in a name or value would be sent as a header line of its own.
        let unsafeText: (String) -> Bool = { $0.unicodeScalars.contains { $0.value < 32 && $0 != "\t" || $0.value == 127 } }
        if headers.contains(where: { unsafeText($0.key) || unsafeText($0.value) }) {
            return complete(.sessionTaskFailed(error: URLError(.badURL, userInfo: [
                NSLocalizedDescriptionKey: "A header name or value has a control character"])))
        }
        do {
            // A stream can be read once: its bytes are kept for the next hop and for a retry.
            var urlRequest = urlRequest
            if urlRequest.httpBody == nil, let stream = urlRequest.httpBodyStream {
                if streamedBody?.stream !== stream {
                    streamedBody = (stream, Result { try Request.body(of: urlRequest) ?? Data() })
                }
                urlRequest.httpBodyStream = nil
                urlRequest.httpBody = try streamedBody?.data.get()
                request = urlRequest
            }
            switch session.configuration.engine {
            case .cronet:
                let task = try CYLCronet.stream(url: url.absoluteString, method: urlRequest.httpMethod ?? "GET",
                                                headers: headers, body: try Request.body(of: urlRequest),
                                                idleTimeout: urlRequest.timeoutInterval,
                                                events: events(for: attempt, url: url))
                cancelTask = { task.cancel() }
            case .libcurl:
                cancelTask = try Request.sendWithCurl(urlRequest, headers: headers,
                                                      events: events(for: attempt, url: url))
            }
        } catch {
            complete(.sessionTaskFailed(error: CYLErrors.urlError(error, url: url)))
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
            sent: { done, total in onQueue { self.reportSent(done, total) } },
            finish: { error in onQueue { self.finish(error, url: url) } })
    }

    private func reportSent(_ done: Int64, _ total: Int64) {
        report(uploadProgress, done, total, to: locked { uploadProgressHandler })
    }

    private func finish(_ error: Error?, url: URL) {
        guard let error = error else { return complete(nil) }
        complete(.sessionTaskFailed(error: CYLErrors.urlError(error, url: url)))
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
            cancelTask?()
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
        guard redirects <= CYLHop.redirectLimit,
              let next = CYLHop.redirected(current, after: redirected, to: location) else {
            return complete(.sessionTaskFailed(error: URLError(.httpTooManyRedirects)))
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

    private var cookieStorage: HTTPCookieStorage? {
        session.configuration.httpShouldSetCookies ? session.configuration.httpCookieStorage : nil
    }

    private func urlResponse(_ head: CYLHead) -> HTTPURLResponse {
        CYLHop.response(head, to: request!, cookies: cookieStorage)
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
        cancelTask = nil
        finalize()
        handlers.forEach { $0() }
        handlers = []
    }

    /// The libcurl engine (`SessionConfiguration.engine`), when the `libcurl` trait built it in.
    private static func sendWithCurl(_ urlRequest: URLRequest, headers: [String: String],
                                     events: CYLExchangeEvents) throws -> () -> Void {
        #if libcurl
        var curlRequest = urlRequest
        curlRequest.allHTTPHeaderFields = headers
        // Cronet takes these two headers as mapping rules. libcurl has the engine-wide mapping (`CYLNetworkEngine.configure`);
        // sending them on would also tell the server the address.
        for name in [CYLSNI.resolveHeader, CYLSNI.connectToHeader]
        where curlRequest.value(forHTTPHeaderField: name) != nil {
            throw URLError(.unsupportedURL, userInfo: [
                NSLocalizedDescriptionKey: "The `\(name)` header is applied by the Cronet engine only; with libcurl use the engine-wide host mapping."])
        }
        let data = try body(of: urlRequest)
        if let data {
            let method = (curlRequest.httpMethod ?? "GET").uppercased()
            if !data.isEmpty, method == "GET" || method == "HEAD" {
                // CYLCurl sends a GET or HEAD without its body (Cronet would send it). Failing is clearer than losing it.
                throw URLError(.unsupportedURL, userInfo: [
                    NSLocalizedDescriptionKey: "The libcurl engine does not send a body with GET or HEAD: use another method."])
            }
            // As Cronet does: any body without a Content-Type is sent as application/octet-stream (libcurl would say
            // application/x-www-form-urlencoded).
            if !headers.keys.contains(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
                curlRequest.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            }
        }
        curlRequest.httpBody = data
        return CYLCurlTransport.shared.start(curlRequest, events: events)
        #else
        throw URLError(.unsupportedURL, userInfo: [
            NSLocalizedDescriptionKey: "The libcurl engine is not built in: enable the package trait \"libcurl\"."])
        #endif
    }

    /// `URLRequestConvertible` may give the body as a stream.
    private static func body(of request: URLRequest) throws -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = stream.read(&chunk, maxLength: chunk.count)
            if count < 0 {  // a failed read is no end of data: the request must not go out with a cut body
                throw stream.streamError ?? URLError(.requestBodyStreamExhausted)
            }
            if count == 0 { break }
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
