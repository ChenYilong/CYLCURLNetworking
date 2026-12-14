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

public extension URLError {
    /// Chromium's net error code, when the failure came from Cronet.
    var chromiumErrorCode: Int? { errorUserInfo[CYLCronet.netErrorKey] as? Int }
}
