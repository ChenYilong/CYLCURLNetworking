import Foundation

/// The counterpart of Alamofire's `AF`.
public let AF = Session.default

/// Creates requests and holds what they share. From the configuration it uses `timeoutIntervalForRequest`,
/// `httpAdditionalHeaders`, `httpShouldSetCookies` and `httpCookieStorage`; nothing else applies to Cronet.
public class Session {
    public static let `default` = Session()

    public let configuration: URLSessionConfiguration
    public let interceptor: RequestInterceptor?
    public let redirectHandler: RedirectHandler?

    public init(configuration: URLSessionConfiguration = .default, interceptor: RequestInterceptor? = nil,
                redirectHandler: RedirectHandler? = nil) {
        self.configuration = configuration
        self.interceptor = interceptor
        self.redirectHandler = redirectHandler
    }

    var defaultHeaders: HTTPHeaders {
        var headers = HTTPHeaders.default
        for (name, value) in configuration.httpAdditionalHeaders ?? [:] {
            headers.update(name: "\(name)", value: "\(value)")
        }
        return headers
    }

    // MARK: Data requests

    public func request(_ convertible: URLConvertible, method: HTTPMethod = .get, parameters: Parameters? = nil,
                        encoding: ParameterEncoding = URLEncoding.default, headers: HTTPHeaders? = nil,
                        interceptor: RequestInterceptor? = nil, requestModifier: RequestModifier? = nil) -> DataRequest {
        data(interceptor) { [configuration] in
            let base = try Session.base(convertible, method, headers, configuration)
            return try Session.modified(encoding.encode(base, with: parameters), requestModifier)
        }
    }

    public func request<Body: Encodable>(_ convertible: URLConvertible, method: HTTPMethod = .get,
                                         parameters: Body? = nil,
                                         encoder: ParameterEncoder = URLEncodedFormParameterEncoder.default,
                                         headers: HTTPHeaders? = nil, interceptor: RequestInterceptor? = nil,
                                         requestModifier: RequestModifier? = nil) -> DataRequest {
        data(interceptor) { [configuration] in
            let base = try Session.base(convertible, method, headers, configuration)
            return try Session.modified(encoder.encode(parameters, into: base), requestModifier)
        }
    }

    public func request(_ convertible: URLRequestConvertible, interceptor: RequestInterceptor? = nil) -> DataRequest {
        data(interceptor) { try convertible.asURLRequest() }
    }

    // MARK: Uploads

    public func upload(_ data: Data, to convertible: URLConvertible, method: HTTPMethod = .post,
                       headers: HTTPHeaders? = nil, interceptor: RequestInterceptor? = nil,
                       requestModifier: RequestModifier? = nil) -> UploadRequest {
        uploading(convertible, method, headers, interceptor, requestModifier) { ($0, data) }
    }

    /// The file is mapped, not copied into memory.
    public func upload(_ fileURL: URL, to convertible: URLConvertible, method: HTTPMethod = .post,
                       headers: HTTPHeaders? = nil, interceptor: RequestInterceptor? = nil,
                       requestModifier: RequestModifier? = nil) -> UploadRequest {
        uploading(convertible, method, headers, interceptor, requestModifier) { request in
            do {
                return (request, try Data(contentsOf: fileURL, options: .mappedIfSafe))
            } catch {
                throw AFError.createUploadableFailed(error: error)
            }
        }
    }

    public func upload(multipartFormData: @escaping (MultipartFormData) -> Void, to convertible: URLConvertible,
                       method: HTTPMethod = .post, headers: HTTPHeaders? = nil,
                       interceptor: RequestInterceptor? = nil,
                       requestModifier: RequestModifier? = nil) -> UploadRequest {
        uploading(convertible, method, headers, interceptor, requestModifier) { request in
            let form = MultipartFormData()
            multipartFormData(form)
            var request = request
            request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
            return (request, try form.encode())
        }
    }

    // MARK: Downloads

    public func download(_ convertible: URLConvertible, method: HTTPMethod = .get, parameters: Parameters? = nil,
                         encoding: ParameterEncoding = URLEncoding.default, headers: HTTPHeaders? = nil,
                         interceptor: RequestInterceptor? = nil, requestModifier: RequestModifier? = nil,
                         to destination: DownloadRequest.Destination? = nil) -> DownloadRequest {
        downloading(interceptor, destination) { [configuration] in
            let base = try Session.base(convertible, method, headers, configuration)
            return try Session.modified(encoding.encode(base, with: parameters), requestModifier)
        }
    }

    public func download(_ convertible: URLRequestConvertible, interceptor: RequestInterceptor? = nil,
                         to destination: DownloadRequest.Destination? = nil) -> DownloadRequest {
        downloading(interceptor, destination) { try convertible.asURLRequest() }
    }

    // MARK: Building

    private func data(_ interceptor: RequestInterceptor?, make: @escaping () throws -> URLRequest) -> DataRequest {
        let request = DataRequest(session: self, interceptor: interceptor, make: make)
        request.resumeOnCreation()
        return request
    }

    private func downloading(_ interceptor: RequestInterceptor?, _ destination: DownloadRequest.Destination?,
                             make: @escaping () throws -> URLRequest) -> DownloadRequest {
        let request = DownloadRequest(session: self, interceptor: interceptor, destination: destination, make: make)
        request.resumeOnCreation()
        return request
    }

    private func uploading(_ convertible: URLConvertible, _ method: HTTPMethod, _ headers: HTTPHeaders?,
                           _ interceptor: RequestInterceptor?, _ modifier: RequestModifier?,
                           body: @escaping (URLRequest) throws -> (URLRequest, Data)) -> UploadRequest {
        let request = UploadRequest(session: self, interceptor: interceptor) { [configuration] in
            var (made, data) = try body(Session.base(convertible, method, headers, configuration))
            made.httpBody = data
            return try Session.modified(made, modifier)
        }
        request.resumeOnCreation()
        return request
    }

    private static func base(_ convertible: URLConvertible, _ method: HTTPMethod, _ headers: HTTPHeaders?,
                             _ configuration: URLSessionConfiguration) throws -> URLRequest {
        var request = URLRequest(url: try convertible.asURL())
        request.method = method
        request.timeoutInterval = configuration.timeoutIntervalForRequest
        for header in headers ?? HTTPHeaders() {
            request.setValue(header.value, forHTTPHeaderField: header.name)
        }
        return request
    }

    private static func modified(_ request: URLRequest, _ modifier: RequestModifier?) throws -> URLRequest {
        var request = request
        try modifier?(&request)
        return request
    }
}
