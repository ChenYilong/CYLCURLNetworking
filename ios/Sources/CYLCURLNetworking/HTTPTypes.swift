import CYLCronet
import Foundation

public struct HTTPMethod: RawRepresentable, Equatable, Hashable {
    public static let connect = HTTPMethod(rawValue: "CONNECT")
    public static let delete = HTTPMethod(rawValue: "DELETE")
    public static let get = HTTPMethod(rawValue: "GET")
    public static let head = HTTPMethod(rawValue: "HEAD")
    public static let options = HTTPMethod(rawValue: "OPTIONS")
    public static let patch = HTTPMethod(rawValue: "PATCH")
    public static let post = HTTPMethod(rawValue: "POST")
    public static let put = HTTPMethod(rawValue: "PUT")
    public static let query = HTTPMethod(rawValue: "QUERY")
    public static let trace = HTTPMethod(rawValue: "TRACE")

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public struct HTTPHeader: Equatable, Hashable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }

    public static func accept(_ value: String) -> HTTPHeader { HTTPHeader(name: "Accept", value: value) }
    public static func acceptLanguage(_ value: String) -> HTTPHeader { HTTPHeader(name: "Accept-Language", value: value) }
    public static func authorization(_ value: String) -> HTTPHeader { HTTPHeader(name: "Authorization", value: value) }
    public static func authorization(bearerToken: String) -> HTTPHeader { authorization("Bearer \(bearerToken)") }
    public static func authorization(username: String, password: String) -> HTTPHeader {
        authorization("Basic \(Data("\(username):\(password)".utf8).base64EncodedString())")
    }
    public static func contentType(_ value: String) -> HTTPHeader { HTTPHeader(name: "Content-Type", value: value) }
    public static func userAgent(_ value: String) -> HTTPHeader { HTTPHeader(name: "User-Agent", value: value) }

    /// Connects to `ip` for this request only, keeping `host` for SNI and the certificate (see `CYLSNI`).
    public static func resolve(host: String, port: Int = 443, ip: String) -> HTTPHeader {
        HTTPHeader(name: CYLSNI.resolveHeader, value: "\(host):\(port):\(bracketed(ip))")
    }

    /// Like `resolve`, connecting to another port as well.
    public static func connectTo(host: String, port: Int = 443, ip: String, ipPort: Int) -> HTTPHeader {
        HTTPHeader(name: CYLSNI.connectToHeader, value: "\(host):\(port):\(bracketed(ip)):\(ipPort)")
    }

    private static func bracketed(_ ip: String) -> String {
        ip.contains(":") && !ip.hasPrefix("[") ? "[\(ip)]" : ip
    }
}

/// Headers in order; names are compared without regard to case.
public struct HTTPHeaders: Sequence, Equatable, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral {
    private var headers: [HTTPHeader] = []

    public init() {}

    public init(_ headers: [HTTPHeader]) {
        headers.forEach { update($0) }
    }

    public init(_ dictionary: [String: String]) {
        dictionary.sorted { $0.key < $1.key }.forEach { update(name: $0.key, value: $0.value) }
    }

    public init(dictionaryLiteral elements: (String, String)...) {
        elements.forEach { update(name: $0.0, value: $0.1) }
    }

    public init(arrayLiteral elements: HTTPHeader...) {
        self.init(elements)
    }

    /// Sent with every request of a session unless the request names the header itself. The `User-Agent` is left to
    /// Cronet, so that `CYLCronetOptions.userAgent` applies.
    public static var `default`: HTTPHeaders {
        let languages = Locale.preferredLanguages.prefix(6).enumerated()
            .map { "\($0.element);q=\(1.0 - Double($0.offset) * 0.1)" }.joined(separator: ", ")
        return [.acceptLanguage(languages)]
    }

    public var dictionary: [String: String] {
        Dictionary(headers.map { ($0.name, $0.value) }) { _, last in last }
    }

    public mutating func add(name: String, value: String) { update(name: name, value: value) }
    public mutating func add(_ header: HTTPHeader) { update(header) }
    public mutating func update(name: String, value: String) { update(HTTPHeader(name: name, value: value)) }

    public mutating func update(_ header: HTTPHeader) {
        if let index = index(of: header.name) {
            headers[index] = header
        } else {
            headers.append(header)
        }
    }

    public mutating func remove(name: String) {
        if let index = index(of: name) { headers.remove(at: index) }
    }

    public func value(for name: String) -> String? {
        index(of: name).map { headers[$0].value }
    }

    public subscript(_ name: String) -> String? {
        get { value(for: name) }
        set {
            if let value = newValue {
                update(name: name, value: value)
            } else {
                remove(name: name)
            }
        }
    }

    public func makeIterator() -> IndexingIterator<[HTTPHeader]> { headers.makeIterator() }

    private func index(of name: String) -> Int? {
        headers.firstIndex { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

public protocol URLConvertible {
    func asURL() throws -> URL
}

extension String: URLConvertible {
    public func asURL() throws -> URL {
        guard let url = URL(string: self), url.scheme != nil else { throw AFError.invalidURL(url: self) }
        return url
    }
}

extension URL: URLConvertible {
    public func asURL() throws -> URL { self }
}

extension URLComponents: URLConvertible {
    public func asURL() throws -> URL {
        guard let url = url else { throw AFError.invalidURL(url: self) }
        return url
    }
}

public protocol URLRequestConvertible {
    func asURLRequest() throws -> URLRequest
}

extension URLRequest: URLRequestConvertible {
    public func asURLRequest() throws -> URLRequest { self }
}

public extension URLRequest {
    var method: HTTPMethod? {
        get { httpMethod.map(HTTPMethod.init(rawValue:)) }
        set { httpMethod = newValue?.rawValue }
    }

    var headers: HTTPHeaders {
        get { HTTPHeaders(allHTTPHeaderFields ?? [:]) }
        set { allHTTPHeaderFields = newValue.dictionary }
    }
}
