import Foundation

public typealias Parameters = [String: Any]

public protocol ParameterEncoding {
    func encode(_ urlRequest: URLRequestConvertible, with parameters: Parameters?) throws -> URLRequest
}

private let formContentType = "application/x-www-form-urlencoded; charset=utf-8"

/// Query and form encoding in Alamofire's default style: keys sorted, `key[]` for arrays, `key[sub]` for
/// dictionaries, `1` / `0` for booleans.
public struct URLEncoding: ParameterEncoding {
    public enum Destination {
        case methodDependent, queryString, httpBody
    }

    public static var `default`: URLEncoding { URLEncoding() }
    public static var queryString: URLEncoding { URLEncoding(destination: .queryString) }
    public static var httpBody: URLEncoding { URLEncoding(destination: .httpBody) }

    public let destination: Destination

    public init(destination: Destination = .methodDependent) {
        self.destination = destination
    }

    public func encode(_ urlRequest: URLRequestConvertible, with parameters: Parameters?) throws -> URLRequest {
        var request = try urlRequest.asURLRequest()
        guard let parameters = parameters else { return request }
        let query = URLEncoding.query(parameters)
        if inQuery(request.method ?? .get) {
            guard let url = request.url else { throw AFError.parameterEncodingFailed(reason: .missingURL) }
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let existing = components?.percentEncodedQuery.map { $0 + "&" } ?? ""
            if !query.isEmpty { components?.percentEncodedQuery = existing + query }
            request.url = components?.url
        } else {
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue(formContentType, forHTTPHeaderField: "Content-Type")
            }
            request.httpBody = Data(query.utf8)
        }
        return request
    }

    private func inQuery(_ method: HTTPMethod) -> Bool {
        switch destination {
        case .queryString: return true
        case .httpBody: return false
        case .methodDependent: return [.get, .head, .delete].contains(method)
        }
    }

    static func query(_ parameters: Parameters) -> String {
        parameters.sorted { $0.key < $1.key }.flatMap { components(key: $0.key, value: $0.value) }
            .map { "\($0)=\($1)" }.joined(separator: "&")
    }

    private static func components(key: String, value: Any) -> [(String, String)] {
        switch value {
        case let dictionary as [String: Any]:
            return dictionary.sorted { $0.key < $1.key }.flatMap { components(key: "\(key)[\($0.key)]", value: $0.value) }
        case let array as [Any]:
            return array.flatMap { components(key: "\(key)[]", value: $0) }
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID():
            return [(escape(key), number.boolValue ? "1" : "0")]
        default:
            return [(escape(key), escape("\(value)"))]
        }
    }

    private static func escape(_ text: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: ":#[]@!$&'()*+,;=")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

public struct JSONEncoding: ParameterEncoding {
    public static var `default`: JSONEncoding { JSONEncoding() }
    public static var prettyPrinted: JSONEncoding { JSONEncoding(options: .prettyPrinted) }

    public let options: JSONSerialization.WritingOptions

    public init(options: JSONSerialization.WritingOptions = []) {
        self.options = options
    }

    public func encode(_ urlRequest: URLRequestConvertible, with parameters: Parameters?) throws -> URLRequest {
        var request = try urlRequest.asURLRequest()
        guard let parameters = parameters else { return request }
        do {
            // An invalid object would raise an Objective-C exception, so check first.
            guard JSONSerialization.isValidJSONObject(parameters) else { throw CocoaError(.propertyListWriteInvalid) }
            request.httpBody = try JSONSerialization.data(withJSONObject: parameters, options: options)
        } catch {
            throw AFError.parameterEncodingFailed(reason: .jsonEncodingFailed(error: error))
        }
        if request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}

public protocol ParameterEncoder {
    func encode<Value: Encodable>(_ parameters: Value?, into request: URLRequest) throws -> URLRequest
}

public struct JSONParameterEncoder: ParameterEncoder {
    public static var `default`: JSONParameterEncoder { JSONParameterEncoder() }
    public static var prettyPrinted: JSONParameterEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        return JSONParameterEncoder(encoder: encoder)
    }

    public let encoder: JSONEncoder

    public init(encoder: JSONEncoder = JSONEncoder()) {
        self.encoder = encoder
    }

    public func encode<Value: Encodable>(_ parameters: Value?, into request: URLRequest) throws -> URLRequest {
        guard let parameters = parameters else { return request }
        var request = request
        do {
            request.httpBody = try encoder.encode(parameters)
        } catch {
            throw AFError.parameterEncoderFailed(reason: .encoderFailed(error: error))
        }
        if request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}

public struct URLEncodedFormParameterEncoder: ParameterEncoder {
    public static var `default`: URLEncodedFormParameterEncoder { URLEncodedFormParameterEncoder() }

    public let destination: URLEncoding.Destination

    public init(destination: URLEncoding.Destination = .methodDependent) {
        self.destination = destination
    }

    public func encode<Value: Encodable>(_ parameters: Value?, into request: URLRequest) throws -> URLRequest {
        guard let parameters = parameters else { return request }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(parameters), options: .fragmentsAllowed)
        } catch {
            throw AFError.parameterEncoderFailed(reason: .encoderFailed(error: error))
        }
        guard let dictionary = object as? Parameters else {
            throw AFError.parameterEncoderFailed(reason: .encoderFailed(error: CocoaError(.coderInvalidValue)))
        }
        return try URLEncoding(destination: destination).encode(request, with: dictionary)
    }
}
