import Foundation

/// Changes a request before it is sent, for example to add a token.
public protocol RequestAdapter {
    func adapt(_ urlRequest: URLRequest, for session: Session, completion: @escaping (Result<URLRequest, Error>) -> Void)
}

public enum RetryResult {
    case retry
    case retryWithDelay(TimeInterval)
    case doNotRetry
    case doNotRetryWithError(Error)
}

/// Decides whether a failed request is sent again.
public protocol RequestRetrier {
    func retry(_ request: Request, for session: Session, dueTo error: Error, completion: @escaping (RetryResult) -> Void)
}

public protocol RequestInterceptor: RequestAdapter, RequestRetrier {}

public extension RequestInterceptor {
    func adapt(_ urlRequest: URLRequest, for _: Session, completion: @escaping (Result<URLRequest, Error>) -> Void) {
        completion(.success(urlRequest))
    }

    func retry(_: Request, for _: Session, dueTo _: Error, completion: @escaping (RetryResult) -> Void) {
        completion(.doNotRetry)
    }
}

/// Several adapters, applied in order, and retriers, asked in order until one wants a retry.
public final class Interceptor: RequestInterceptor {
    public let adapters: [RequestAdapter]
    public let retriers: [RequestRetrier]

    public init(adapters: [RequestAdapter] = [], retriers: [RequestRetrier] = [],
                interceptors: [RequestInterceptor] = []) {
        self.adapters = adapters + interceptors.map { $0 as RequestAdapter }
        self.retriers = retriers + interceptors.map { $0 as RequestRetrier }
    }

    public func adapt(_ urlRequest: URLRequest, for session: Session,
                      completion: @escaping (Result<URLRequest, Error>) -> Void) {
        adapt(urlRequest, for: session, from: 0, completion: completion)
    }

    private func adapt(_ urlRequest: URLRequest, for session: Session, from index: Int,
                       completion: @escaping (Result<URLRequest, Error>) -> Void) {
        guard index < adapters.count else { return completion(.success(urlRequest)) }
        adapters[index].adapt(urlRequest, for: session) { result in
            switch result {
            case let .success(adapted):
                self.adapt(adapted, for: session, from: index + 1, completion: completion)
            case .failure:
                completion(result)
            }
        }
    }

    public func retry(_ request: Request, for session: Session, dueTo error: Error,
                      completion: @escaping (RetryResult) -> Void) {
        retry(request, for: session, dueTo: error, from: 0, completion: completion)
    }

    private func retry(_ request: Request, for session: Session, dueTo error: Error, from index: Int,
                       completion: @escaping (RetryResult) -> Void) {
        guard index < retriers.count else { return completion(.doNotRetry) }
        retriers[index].retry(request, for: session, dueTo: error) { result in
            if case .doNotRetry = result {
                self.retry(request, for: session, dueTo: error, from: index + 1, completion: completion)
            } else {
                completion(result)
            }
        }
    }
}

/// Retries idempotent requests after connection errors and 408, 500, 502, 503 and 504, with exponential backoff.
/// A status code only counts when the request is validated, as in Alamofire.
public final class RetryPolicy: RequestInterceptor {
    public static let defaultRetryLimit: UInt = 2
    public static let defaultRetryableHTTPMethods: Set<HTTPMethod> = [.delete, .get, .head, .options, .put, .trace]
    public static let defaultRetryableHTTPStatusCodes: Set<Int> = [408, 500, 502, 503, 504]
    public static let defaultRetryableURLErrorCodes: Set<URLError.Code> = [
        .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed,
        .notConnectedToInternet, .secureConnectionFailed, .badServerResponse
    ]

    public let retryLimit: UInt
    public let exponentialBackoffBase: UInt
    public let exponentialBackoffScale: Double
    public let retryableHTTPMethods: Set<HTTPMethod>
    public let retryableHTTPStatusCodes: Set<Int>
    public let retryableURLErrorCodes: Set<URLError.Code>

    public init(retryLimit: UInt = RetryPolicy.defaultRetryLimit, exponentialBackoffBase: UInt = 2,
                exponentialBackoffScale: Double = 0.5,
                retryableHTTPMethods: Set<HTTPMethod> = RetryPolicy.defaultRetryableHTTPMethods,
                retryableHTTPStatusCodes: Set<Int> = RetryPolicy.defaultRetryableHTTPStatusCodes,
                retryableURLErrorCodes: Set<URLError.Code> = RetryPolicy.defaultRetryableURLErrorCodes) {
        self.retryLimit = retryLimit
        self.exponentialBackoffBase = exponentialBackoffBase
        self.exponentialBackoffScale = exponentialBackoffScale
        self.retryableHTTPMethods = retryableHTTPMethods
        self.retryableHTTPStatusCodes = retryableHTTPStatusCodes
        self.retryableURLErrorCodes = retryableURLErrorCodes
    }

    public func retry(_ request: Request, for _: Session, dueTo error: Error,
                      completion: @escaping (RetryResult) -> Void) {
        guard request.retryCount < Int(retryLimit), let method = request.request?.method,
              retryableHTTPMethods.contains(method), isRetryable(request, error) else {
            return completion(.doNotRetry)
        }
        completion(.retryWithDelay(pow(Double(exponentialBackoffBase), Double(request.retryCount))
                * exponentialBackoffScale))
    }

    private func isRetryable(_ request: Request, _ error: Error) -> Bool {
        if let status = request.response?.statusCode, retryableHTTPStatusCodes.contains(status) { return true }
        let underlying = (error as? AFError)?.underlyingError ?? error
        return (underlying as? URLError).map { retryableURLErrorCodes.contains($0.code) } ?? false
    }
}

/// Decides what to do with a redirect. Call `completion` with the request to send, or nil to keep the 3xx response.
public protocol RedirectHandler {
    func redirect(for request: Request, to newRequest: URLRequest, response: HTTPURLResponse,
                  completion: @escaping (URLRequest?) -> Void)
}

public struct Redirector: RedirectHandler {
    public enum Behavior {
        case follow
        case doNotFollow
        case modify((Request, URLRequest, HTTPURLResponse) -> URLRequest?)
    }

    public static let follow = Redirector(behavior: .follow)
    public static let doNotFollow = Redirector(behavior: .doNotFollow)

    public let behavior: Behavior

    public init(behavior: Behavior) {
        self.behavior = behavior
    }

    public func redirect(for request: Request, to newRequest: URLRequest, response: HTTPURLResponse,
                         completion: @escaping (URLRequest?) -> Void) {
        switch behavior {
        case .follow: completion(newRequest)
        case .doNotFollow: completion(nil)
        case let .modify(modify): completion(modify(request, newRequest, response))
        }
    }
}
