import Foundation

/// One `CYLCronet.request`: it follows redirects hop by hop, keeps cookies in `HTTPCookieStorage.shared` and collects
/// the body. After the first `send()`, everything here runs on `CYLEngine.queue`.
final class CYLCall {
    private let completion: (CYLCronetResponse?, Error?) -> Void
    private var request: URLRequest
    private var latest: HTTPURLResponse?
    private var received = Data()
    private var exchange: CYLExchange?
    private var redirects = 0
    private var canceled = false

    init(request: URLRequest, completion: @escaping (CYLCronetResponse?, Error?) -> Void) {
        self.request = request
        self.completion = completion
    }

    func cancel() {
        CYLEngine.queue.async { [self] in
            canceled = true
            exchange?.stop(NSURLErrorCancelled)
        }
    }

    /// Sends the current hop. Throws when there is no request to send it with.
    func send() throws {
        let url = request.url!
        received = Data()
        let made = try CYLCronet.makeExchange(
            url: url.absoluteString, headers: CYLHop.headers(of: request, cookies: .shared),
            idleTimeout: request.timeoutInterval, needsStart: true, events: events(for: url))
        exchange = made.exchange
        made.exchange.start(method: request.httpMethod ?? "GET", headers: made.headers, body: request.httpBody)
    }

    private func events(for url: URL) -> CYLExchangeEvents {
        CYLExchangeEvents(
            redirect: { head, location in
                self.follow(head, to: location)
                return false
            },
            response: { head in self.accept(head) },
            data: { data in self.received.append(data) },
            finish: { error in
                if let error = error {
                    self.end(nil, CYLErrors.urlError(error, url: url))
                } else {
                    self.succeed()
                }
            })
    }

    @discardableResult
    private func accept(_ head: CYLHead) -> HTTPURLResponse {
        let made = CYLHop.response(head, to: request, cookies: .shared)
        latest = made
        return made
    }

    /// A redirect ends this exchange without further events; the next hop is a new one, with the new cookies.
    private func follow(_ head: CYLHead, to location: String) {
        let response = accept(head)
        redirects += 1
        guard redirects <= CYLHop.redirectLimit,
              let next = CYLHop.redirected(request, after: response, to: location) else {
            return fail(NSURLErrorHTTPTooManyRedirects)
        }
        request = next
        // After this callback has canceled the exchange being replaced.
        CYLEngine.queue.async { [self] in
            if canceled { return fail(NSURLErrorCancelled) }
            do {
                try send()
            } catch {
                end(nil, error)
            }
        }
    }

    private func succeed() {
        guard let response = latest else { return }
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            headers[CYLCall.capitalized("\(name)")] = "\(value)"
        }
        end(CYLCronetResponse(url: response.url?.absoluteString ?? "", status: response.statusCode, headers: headers,
                              body: received), nil)
    }

    private func fail(_ code: Int) {
        end(nil, NSError(domain: NSURLErrorDomain, code: code))
    }

    private func end(_ response: CYLCronetResponse?, _ error: Error?) {
        exchange = nil
        let completion = self.completion
        DispatchQueue.global().async { completion(response, error) }
    }

    /// HTTP/2 names arrive in lower case; callers look them up as `Content-Type`.
    private static func capitalized(_ name: String) -> String {
        guard name == name.lowercased() else { return name }
        return name.split(separator: "-", omittingEmptySubsequences: false)
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
    }
}
