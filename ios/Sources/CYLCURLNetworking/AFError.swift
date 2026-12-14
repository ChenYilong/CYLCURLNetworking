import CYLCronet
import Foundation

/// The errors of this library, with Alamofire's case names.
public enum AFError: LocalizedError {
    public enum ParameterEncodingFailureReason {
        case missingURL
        case jsonEncodingFailed(error: Error)
    }

    public enum ParameterEncoderFailureReason {
        case encoderFailed(error: Error)
    }

    public enum MultipartEncodingFailureReason {
        case bodyPartFileNotReadable(at: URL)
    }

    public enum ResponseValidationFailureReason {
        case unacceptableStatusCode(code: Int)
        case unacceptableContentType(acceptableContentTypes: [String], responseContentType: String)
        case customValidationFailed(error: Error)
    }

    public enum ResponseSerializationFailureReason {
        case inputDataNilOrZeroLength
        case stringSerializationFailed(encoding: String.Encoding)
        case decodingFailed(error: Error)
    }

    case invalidURL(url: URLConvertible)
    case parameterEncodingFailed(reason: ParameterEncodingFailureReason)
    case parameterEncoderFailed(reason: ParameterEncoderFailureReason)
    case multipartEncodingFailed(reason: MultipartEncodingFailureReason)
    case createUploadableFailed(error: Error)
    case createURLRequestFailed(error: Error)
    case requestAdaptationFailed(error: Error)
    case requestRetryFailed(retryError: Error, originalError: Error)
    case explicitlyCancelled
    case sessionTaskFailed(error: Error)
    case responseValidationFailed(reason: ResponseValidationFailureReason)
    case responseSerializationFailed(reason: ResponseSerializationFailureReason)
    case downloadedFileMoveFailed(error: Error, source: URL, destination: URL)

    public var isExplicitlyCancelledError: Bool {
        if case .explicitlyCancelled = self { return true }
        return false
    }

    public var isSessionTaskError: Bool {
        if case .sessionTaskFailed = self { return true }
        return false
    }

    public var isResponseValidationError: Bool {
        if case .responseValidationFailed = self { return true }
        return false
    }

    public var isResponseSerializationError: Bool {
        if case .responseSerializationFailed = self { return true }
        return false
    }

    public var responseCode: Int? {
        if case let .responseValidationFailed(.unacceptableStatusCode(code)) = self { return code }
        return nil
    }

    public var underlyingError: Error? {
        switch self {
        case let .parameterEncodingFailed(.jsonEncodingFailed(error)), let .parameterEncoderFailed(.encoderFailed(error)),
             let .createUploadableFailed(error), let .createURLRequestFailed(error), let .requestAdaptationFailed(error),
             let .requestRetryFailed(error, _), let .sessionTaskFailed(error),
             let .responseValidationFailed(.customValidationFailed(error)),
             let .responseSerializationFailed(.decodingFailed(error)), let .downloadedFileMoveFailed(error, _, _):
            return error
        default:
            return nil
        }
    }

    public var errorDescription: String? {
        switch self {
        case .explicitlyCancelled: return "Request explicitly cancelled."
        case let .invalidURL(url): return "URL is not valid: \(url)"
        case let .responseValidationFailed(.unacceptableStatusCode(code)):
            return "Response status code was unacceptable: \(code)."
        case let .responseValidationFailed(.unacceptableContentType(accepted, received)):
            return "Response Content-Type \(received) is not one of \(accepted)."
        case .responseSerializationFailed(.inputDataNilOrZeroLength): return "The response has no data."
        default: return underlyingError?.localizedDescription ?? "The request failed: \(self)"
        }
    }
}

public extension Error {
    var asAFError: AFError? { self as? AFError }

    func asAFError(orFailWith message: @autoclosure () -> String) -> AFError {
        guard let error = self as? AFError else { fatalError(message()) }
        return error
    }

    func asAFError(or defaultAFError: @autoclosure () -> AFError) -> AFError {
        self as? AFError ?? defaultAFError()
    }
}

/// Cronet's errors as `URLError`, which retry policies and app code understand.
enum CronetErrors {
    /// The `userInfo` key holding Chromium's net error code, for example -202.
    static let chromiumCodeKey = "CYLCronetNetError"

    private static let codes: [Int: Int] = [
        -7: NSURLErrorTimedOut, -21: NSURLErrorNetworkConnectionLost, -100: NSURLErrorNetworkConnectionLost,
        -101: NSURLErrorNetworkConnectionLost, -102: NSURLErrorCannotConnectToHost, -105: NSURLErrorCannotFindHost,
        -106: NSURLErrorNotConnectedToInternet, -107: NSURLErrorSecureConnectionFailed, -118: NSURLErrorTimedOut,
        -200: NSURLErrorServerCertificateUntrusted, -201: NSURLErrorServerCertificateHasBadDate,
        -202: NSURLErrorServerCertificateHasUnknownRoot, -310: NSURLErrorHTTPTooManyRedirects,
        -324: NSURLErrorBadServerResponse
    ]

    static func urlError(_ error: Error, url: URL?) -> Error {
        let error = error as NSError
        guard error.domain == CYLCronet.networkErrorDomain else { return error }
        // Every other -2xx is about the certificate.
        let fallback = (-299 ... -200).contains(error.code) ? NSURLErrorServerCertificateUntrusted : NSURLErrorUnknown
        var info: [String: Any] = [
            NSLocalizedDescriptionKey: error.localizedDescription,
            NSUnderlyingErrorKey: error,
            chromiumCodeKey: error.code
        ]
        info[NSURLErrorFailingURLErrorKey] = url
        return URLError(URLError.Code(rawValue: codes[error.code] ?? fallback), userInfo: info)
    }
}

public extension URLError {
    /// Chromium's net error code, when the failure came from Cronet.
    var chromiumErrorCode: Int? { errorUserInfo[CronetErrors.chromiumCodeKey] as? Int }
}
