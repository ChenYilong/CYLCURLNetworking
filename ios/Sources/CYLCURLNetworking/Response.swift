import Foundation

public struct DataResponse<Success, Failure: Error> {
    public let request: URLRequest?
    public let response: HTTPURLResponse?
    public let data: Data?
    public let result: Result<Success, Failure>

    public var value: Success? { try? result.get() }

    public var error: Failure? {
        if case let .failure(error) = result { return error }
        return nil
    }
}

public struct DownloadResponse<Success, Failure: Error> {
    public let request: URLRequest?
    public let response: HTTPURLResponse?
    public let fileURL: URL?
    public let result: Result<Success, Failure>

    public var value: Success? { try? result.get() }

    public var error: Failure? {
        if case let .failure(error) = result { return error }
        return nil
    }
}

public typealias AFDataResponse<Success> = DataResponse<Success, AFError>
public typealias AFDownloadResponse<Success> = DownloadResponse<Success, AFError>

/// Anything that decodes a value from data; `JSONDecoder` and `PropertyListDecoder` do.
public protocol DataDecoder {
    func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value
}

extension JSONDecoder: DataDecoder {}
extension PropertyListDecoder: DataDecoder {}

/// Turns a response body into a value.
struct Serializer<Value> {
    let serialize: (HTTPURLResponse?, Data?) throws -> Value

    static func data(emptyResponseCodes: Set<Int>) -> Serializer<Data> {
        Serializer<Data> { response, data in
            if let data = data, !data.isEmpty { return data }
            guard let status = response?.statusCode, emptyResponseCodes.contains(status) else {
                throw AFError.responseSerializationFailed(reason: .inputDataNilOrZeroLength)
            }
            return Data()
        }
    }

    static func string(encoding: String.Encoding?, emptyResponseCodes: Set<Int>) -> Serializer<String> {
        let bytes = Serializer.data(emptyResponseCodes: emptyResponseCodes)
        return Serializer<String> { response, data in
            let body = try bytes.serialize(response, data)
            let used = encoding ?? response?.textEncodingName.map(Serializer.encoding) ?? .utf8
            guard let text = String(data: body, encoding: used) else {
                throw AFError.responseSerializationFailed(reason: .stringSerializationFailed(encoding: used))
            }
            return text
        }
    }

    static func decodable<Item: Decodable>(_ type: Item.Type, decoder: DataDecoder,
                                           emptyResponseCodes: Set<Int>) -> Serializer<Item> {
        let bytes = Serializer.data(emptyResponseCodes: emptyResponseCodes)
        return Serializer<Item> { response, data in
            let body = try bytes.serialize(response, data)
            do {
                return try decoder.decode(type, from: body)
            } catch {
                throw AFError.responseSerializationFailed(reason: .decodingFailed(error: error))
            }
        }
    }

    private static func encoding(named name: String) -> String.Encoding {
        let found = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(found))
    }

    func result(_ response: HTTPURLResponse?, _ data: Data?, _ error: AFError?) -> Result<Value, AFError> {
        if let error = error { return .failure(error) }
        do {
            return .success(try serialize(response, data))
        } catch {
            return .failure(error.asAFError(or: .responseSerializationFailed(reason: .decodingFailed(error: error))))
        }
    }
}

public let defaultEmptyResponseCodes: Set<Int> = [204, 205]

/// The `async` form of a response. `automaticallyCancelling` cancels the request with the awaiting task.
public struct DataTask<Value> {
    private let request: Request
    private let task: Task<AFDataResponse<Value>, Never>
    private let automaticallyCancelling: Bool

    init(request: Request, automaticallyCancelling: Bool,
         start: @escaping (@escaping (AFDataResponse<Value>) -> Void) -> Void) {
        self.request = request
        self.automaticallyCancelling = automaticallyCancelling
        task = Task { await withCheckedContinuation { continuation in start { continuation.resume(returning: $0) } } }
    }

    public var response: AFDataResponse<Value> {
        get async {
            await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                if automaticallyCancelling { request.cancel() }
            }
        }
    }

    public var result: Result<Value, AFError> {
        get async { await response.result }
    }

    public var value: Value {
        get async throws { try await result.get() }
    }

    public func cancel() {
        request.cancel()
    }
}

/// The `async` form of a download's response.
public struct DownloadTask<Value> {
    private let request: Request
    private let task: Task<AFDownloadResponse<Value>, Never>

    init(request: Request, start: @escaping (@escaping (AFDownloadResponse<Value>) -> Void) -> Void) {
        self.request = request
        task = Task { await withCheckedContinuation { continuation in start { continuation.resume(returning: $0) } } }
    }

    public var response: AFDownloadResponse<Value> {
        get async { await task.value }
    }

    public var result: Result<Value, AFError> {
        get async { await response.result }
    }

    public var value: Value {
        get async throws { try await result.get() }
    }

    public func cancel() {
        request.cancel()
    }
}
