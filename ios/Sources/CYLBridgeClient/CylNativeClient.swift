// The native side of one CylHttpClient on iOS, shared by the React Native and Flutter bridges (packages/). It is not
// library API: everything public here is `@_spi(CylBridge)`, so only `@_spi(CylBridge) import CYLBridgeClient` sees it.
//
// One client holds its own settings and nothing global changes, except cookies: both engines keep them in
// `HTTPCookieStorage.shared`, so clients and the app share them (as `CylCronet` does; Android keeps none).
//  - libcurl: its own `URLSession`, made with `CYLNetworkEngine.current.install(into:configuration:)`. The host mappings,
//    the redirect setting and the connect timeout belong to that session, so clients and the host app do not meet.
//  - Cronet: `CYLCronet.request`. Cronet itself is started by the app (`CylCronet.start`), as on Android; a client never
//    starts it and never calls `configure` (Cronet accepts its options once). Host mappings go with each request in the
//    `resolve` header (CYLSNI), which maps that request only.
// The engine is the Swift package trait (`libcurl` or `Cronet`), read from `CYLNetworkEngine.name`, not a runtime choice.
//
// Limits: Cronet always follows redirects (a client with followRedirects=false fails with `unsupported`), has no connect
// timeout and reports no protocol (`protocol` is empty). cancel() and the call timeout stop the transfer.
import CYLCronet
import CYLNetworkEngine
import Foundation

/// An error with one of the codes of `CylErrorCode`.
@_spi(CylBridge) public struct CylNativeError: Error {
    public let code: String
    public let message: String
}

@_spi(CylBridge) public struct CylNativeResponse {
    public let code: Int
    public let message: String
    public let url: String
    public let proto: String
    public let engine: String
    public let headers: [[String]]
    public let body: Data
}

@_spi(CylBridge) public final class CylNativeClient: NSObject, URLSessionTaskDelegate {
    public typealias Completion = (Result<CylNativeResponse, CylNativeError>) -> Void

    private final class Resolver: CYLNetworkDNSResolving {
        let mappings: [String: String]
        init(_ mappings: [String: String]) { self.mappings = mappings }
        func resolve(domain: String) -> [String]? { mappings[domain.lowercased()].map { [$0] } }
    }

    /// One call that has not settled. All fields are read and written under `lock`.
    private final class Call {
        let callId: Int
        let token: Int
        let completion: Completion
        var task: URLSessionTask?
        var cronet: CYLCronetTask?
        var canceled = false
        var settled = false
        var finalURL: String?
        var proto = ""
        init(callId: Int, token: Int, completion: @escaping Completion) {
            self.callId = callId
            self.token = token
            self.completion = completion
        }
    }

    private static let tokenKey = "CylNativeClientCall"
    private let isCronet: Bool
    private let followRedirects: Bool
    private let mappings: [String: String]
    private var session: URLSession?
    private let lock = NSLock()
    private var calls: [Int: Call] = [:]        // by the call ID of the bridge, for cancel
    private var tokens: [Int: Call] = [:]       // by this client's own number, which the transaction metrics carry
    private var tasks: [Int: Call] = [:]        // by URLSessionTask.taskIdentifier, for the redirect delegate
    private var nextToken = 1

    /// Throws `unsupported` for an engine this build does not have, or a setting it cannot honour.
    public init(config: [String: Any]) throws {
        let current = CYLNetworkEngine.name.lowercased()   // "libcurl" or "cronet"; "urlsession" without a trait
        let engine = (config["engine"] as? String ?? "default").lowercased()
        guard current == "libcurl" || current == "cronet", engine == "default" || engine == current else {
            throw CylNativeError(code: "unsupported",
                                 message: "this build has the \(current) engine only; the engine is chosen by the Swift package trait")
        }
        isCronet = current == "cronet"
        followRedirects = config["followRedirects"] as? Bool ?? true
        mappings = (config["hostMappings"] as? [String: String] ?? [:])
            .reduce(into: [String: String]()) { $0[$1.key.lowercased()] = $1.value }
        super.init()
        if isCronet {
            guard followRedirects else {
                throw CylNativeError(code: "unsupported", message: "the Cronet engine always follows redirects: followRedirects=false is not possible")
            }
            return   // connectTimeoutMs: Cronet has no connect timeout, as documented for createClient
        }
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.dnsResolver = Resolver(mappings)
        configuration.isBuiltInRedirectionEnabled = followRedirects
        configuration.isCacheEnabled = false   // the response cache is process-wide: another client could be served from it
        if let ms = (config["connectTimeoutMs"] as? NSNumber)?.doubleValue, ms > 0 {
            configuration.connectTimeoutInterval = ms / 1000
        }
        configuration.transactionMetricsObserver = { [weak self] request, _, _, metrics in
            self?.record(request, metrics)
        }
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        do {
            try CYLNetworkEngine.current.install(into: sessionConfiguration, configuration: configuration)
        } catch {
            throw CylNativeError(code: "unsupported", message: "\(error)")
        }
        session = URLSession(configuration: sessionConfiguration, delegate: self, delegateQueue: nil)
    }

    // MARK: calls

    public func execute(callId: Int, url: String, method: String, headers: [[String]], body: Data?, completion: @escaping Completion) {
        guard let target = URL(string: url) else {
            return completion(.failure(CylNativeError(code: "invalid_argument", message: "bad url")))
        }
        lock.lock()
        let call = Call(callId: callId, token: nextToken, completion: completion)
        nextToken += 1
        calls[callId] = call
        tokens[call.token] = call
        lock.unlock()
        if isCronet {
            sendWithCronet(call, target, method, headers, body)
        } else {
            sendWithCurl(call, target, method, headers, body)
        }
    }

    /// Stops the transfer of a call; the call settles as `canceled`. Unknown IDs (finished, or another client's) are ignored.
    public func cancel(callId: Int) {
        lock.lock()
        guard let call = calls[callId], !call.canceled else { lock.unlock(); return }
        call.canceled = true
        let task = call.task
        let cronet = call.cronet
        lock.unlock()
        task?.cancel()   // the session then reports NSURLErrorCancelled
        if let cronet {
            cronet.cancel()
        } else if task == nil {
            settle(call, .failure(CylNativeError(code: "canceled", message: "canceled")))   // not started yet
        }
    }

    /// Calls already sent finish; then the session lets go of this client.
    public func close() { session?.finishTasksAndInvalidate() }

    /// The module is going away (a React Native reload): stop everything.
    public func invalidate() { session?.invalidateAndCancel() }

    private func settle(_ call: Call, _ result: Result<CylNativeResponse, CylNativeError>) {
        lock.lock()
        let first = !call.settled
        call.settled = true
        if calls[call.callId] === call { calls[call.callId] = nil }   // a Dart hot restart reuses call IDs
        tokens[call.token] = nil
        if let task = call.task, tasks[task.taskIdentifier] === call { tasks[task.taskIdentifier] = nil }
        lock.unlock()
        if first { call.completion(result) }
    }

    private func failure(_ call: Call, _ error: Error?) -> CylNativeError {
        lock.lock(); let canceled = call.canceled; lock.unlock()
        let nsError = error as NSError?
        if canceled || nsError?.code == NSURLErrorCancelled && nsError?.domain == NSURLErrorDomain {
            return CylNativeError(code: "canceled", message: "canceled")
        }
        if nsError?.domain == CYLCronet.errorDomain && nsError?.code == 1 {
            return CylNativeError(code: "not_started", message: "call CylCronet.start() before using the cronet engine")
        }
        return CylNativeError(code: "network", message: error?.localizedDescription ?? "request failed")
    }

    // MARK: libcurl

    private func sendWithCurl(_ call: Call, _ target: URL, _ method: String, _ headers: [[String]], _ body: Data?) {
        let tagged = NSMutableURLRequest(url: target)
        tagged.httpMethod = method
        for pair in headers where pair.count == 2 { tagged.addValue(pair[1], forHTTPHeaderField: pair[0]) }
        tagged.httpBody = body
        URLProtocol.setProperty(call.token, forKey: CylNativeClient.tokenKey, in: tagged)
        guard let session else {
            return settle(call, .failure(CylNativeError(code: "network", message: "the client is closed")))
        }
        let task = session.dataTask(with: tagged as URLRequest) { [weak self] data, response, error in
            guard let self else { return }
            guard error == nil, let http = response as? HTTPURLResponse else {
                return self.settle(call, .failure(self.failure(call, error)))
            }
            self.lock.lock()
            let finalURL = call.finalURL
            let proto = call.proto
            self.lock.unlock()
            self.settle(call, .success(self.reply(http, body: data ?? Data(), url: finalURL, proto: proto)))
        }
        lock.lock()
        call.task = task
        tasks[task.taskIdentifier] = call
        let canceled = call.canceled
        lock.unlock()
        if canceled { return settle(call, .failure(CylNativeError(code: "canceled", message: "canceled"))) }
        task.resume()
    }

    /// The transaction metrics of libcurl carry the protocol and the URL after the redirects libcurl followed itself.
    private func record(_ request: URLRequest, _ metrics: any CYLNetworkTransactionMetrics) {
        guard let token = URLProtocol.property(forKey: CylNativeClient.tokenKey, in: request) as? Int else { return }
        lock.lock(); defer { lock.unlock() }
        guard let call = tokens[token] else { return }
        call.finalURL = metrics.response?.url?.absoluteString
        switch metrics.networkProtocolName {
        case "http/2": call.proto = "h2"
        case "http/3": call.proto = "h3"
        case let name?: call.proto = name
        default: break
        }
    }

    /// followRedirects=false: libcurl hands the redirect to the session, which asks here. The 3xx answer is the result.
    public func urlSession(_: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        lock.lock(); let call = tasks[task.taskIdentifier]; lock.unlock()
        guard let call, !followRedirects else { return completionHandler(request) }
        settle(call, .success(reply(response, body: Data(), url: nil, proto: "")))
        completionHandler(nil)
        task.cancel()
    }

    // MARK: Cronet

    private func sendWithCronet(_ call: Call, _ target: URL, _ method: String, _ headers: [[String]], _ body: Data?) {
        guard !CYLCronet.engineVersion.isEmpty else {
            return settle(call, .failure(CylNativeError(code: "not_started", message: "call CylCronet.start() before using the cronet engine")))
        }
        var merged: [String: String] = [:]
        for pair in headers where pair.count == 2 {
            merged[pair[0]] = merged[pair[0]].map { "\($0), \(pair[1])" } ?? pair[1]
        }
        if !mappings.isEmpty, !merged.keys.contains(where: { $0.caseInsensitiveCompare(CYLSNI.resolveHeader) == .orderedSame }) {
            merged[CYLSNI.resolveHeader] = resolveHeader(for: target)
        }
        let task = CYLCronet.request(url: target.absoluteString, method: method, headers: merged, body: body) { [weak self] response, error in
            guard let self else { return }
            guard let response else { return self.settle(call, .failure(self.failure(call, error))) }
            let url = response.url.isEmpty ? target.absoluteString : response.url
            let lines = response.headers.sorted { $0.key.lowercased() < $1.key.lowercased() }.map { [$0.key, $0.value] }
            self.settle(call, .success(CylNativeResponse(
                code: response.status, message: CylNativeClient.reasonPhrase(response.status), url: url, proto: "",
                engine: CYLNetworkEngine.name, headers: lines, body: response.body)))
        }
        lock.lock()
        call.cronet = task
        let canceled = call.canceled
        lock.unlock()
        if canceled { task?.cancel() }
    }

    /// Every mapping on the ports 80, 443 and the URL's own, so that a redirect to another mapped host stays mapped.
    /// The text is the same for the same client and port: Cronet makes one engine for each distinct text.
    private func resolveHeader(for url: URL) -> String {
        var ports = [80, 443]
        if let port = url.port, !ports.contains(port) { ports.append(port) }
        return mappings.sorted { $0.key < $1.key }.flatMap { host, address in
            let target = address.contains(":") ? "[\(address)]" : address
            return ports.map { "\(host):\($0):\(target)" }
        }.joined(separator: ",")
    }

    // MARK: responses

    private func reply(_ http: HTTPURLResponse, body: Data, url: String?, proto: String) -> CylNativeResponse {
        let lines = http.allHeaderFields
            .map { [String(describing: $0.key), String(describing: $0.value)] }
            .sorted { $0[0].lowercased() < $1[0].lowercased() }
        return CylNativeResponse(
            code: http.statusCode, message: CylNativeClient.reasonPhrase(http.statusCode),
            url: url ?? http.url?.absoluteString ?? "", proto: proto, engine: CYLNetworkEngine.name,
            headers: lines, body: body)
    }

    /// The reason phrase of RFC 9110 (HTTP/2 and HTTP/3 carry none, and `HTTPURLResponse.localizedString` is Foundation's
    /// own text: "no error" for 200). An unknown code has an empty message, as on Android.
    static func reasonPhrase(_ code: Int) -> String {
        reasonPhrases[code] ?? ""
    }

    private static let reasonPhrases: [Int: String] = [
        100: "Continue", 101: "Switching Protocols", 102: "Processing", 103: "Early Hints",
        200: "OK", 201: "Created", 202: "Accepted", 203: "Non-Authoritative Information", 204: "No Content",
        205: "Reset Content", 206: "Partial Content", 207: "Multi-Status", 208: "Already Reported", 226: "IM Used",
        300: "Multiple Choices", 301: "Moved Permanently", 302: "Found", 303: "See Other", 304: "Not Modified",
        305: "Use Proxy", 307: "Temporary Redirect", 308: "Permanent Redirect",
        400: "Bad Request", 401: "Unauthorized", 402: "Payment Required", 403: "Forbidden", 404: "Not Found",
        405: "Method Not Allowed", 406: "Not Acceptable", 407: "Proxy Authentication Required", 408: "Request Timeout",
        409: "Conflict", 410: "Gone", 411: "Length Required", 412: "Precondition Failed", 413: "Content Too Large",
        414: "URI Too Long", 415: "Unsupported Media Type", 416: "Range Not Satisfiable", 417: "Expectation Failed",
        418: "I'm a teapot", 421: "Misdirected Request", 422: "Unprocessable Content", 423: "Locked",
        424: "Failed Dependency", 425: "Too Early", 426: "Upgrade Required", 428: "Precondition Required",
        429: "Too Many Requests", 431: "Request Header Fields Too Large", 451: "Unavailable For Legal Reasons",
        500: "Internal Server Error", 501: "Not Implemented", 502: "Bad Gateway", 503: "Service Unavailable",
        504: "Gateway Timeout", 505: "HTTP Version Not Supported", 506: "Variant Also Negotiates",
        507: "Insufficient Storage", 508: "Loop Detected", 510: "Not Extended", 511: "Network Authentication Required",
    ]
}
