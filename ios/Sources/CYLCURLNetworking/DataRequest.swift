import Foundation

/// A request whose response body is kept in memory.
public final class DataRequest: Request {
    private var received = Data()

    public var data: Data? { received }

    override func resetBody() {
        received = Data()
    }

    override func receive(_ data: Data) throws {
        received.append(data)
    }

    private func respond<Value>(_ serializer: Serializer<Value>, on queue: DispatchQueue,
                                _ completionHandler: @escaping (AFDataResponse<Value>) -> Void) {
        whenFinished { [self] in
            let result = serializer.result(response, data, validatedError)
            let made = AFDataResponse<Value>(request: request, response: response, data: data, result: result)
            queue.async { completionHandler(made) }
        }
    }

    /// The body as it arrived; an empty body is not an error.
    @discardableResult
    public func response(queue: DispatchQueue = .main,
                         completionHandler: @escaping (AFDataResponse<Data?>) -> Void) -> Self {
        respond(Serializer<Data?> { _, data in data }, on: queue, completionHandler)
        return self
    }

    @discardableResult
    public func responseData(queue: DispatchQueue = .main, emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes,
                             completionHandler: @escaping (AFDataResponse<Data>) -> Void) -> Self {
        respond(.data(emptyResponseCodes: emptyResponseCodes), on: queue, completionHandler)
        return self
    }

    @discardableResult
    public func responseString(queue: DispatchQueue = .main, encoding: String.Encoding? = nil,
                               emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes,
                               completionHandler: @escaping (AFDataResponse<String>) -> Void) -> Self {
        respond(Serializer<String>.string(encoding: encoding, emptyResponseCodes: emptyResponseCodes), on: queue,
                completionHandler)
        return self
    }

    @discardableResult
    public func responseDecodable<Value: Decodable>(of type: Value.Type = Value.self, queue: DispatchQueue = .main,
                                                    decoder: DataDecoder = JSONDecoder(),
                                                    emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes,
                                                    completionHandler: @escaping (AFDataResponse<Value>) -> Void) -> Self {
        respond(Serializer<Value>.decodable(type, decoder: decoder, emptyResponseCodes: emptyResponseCodes), on: queue,
                completionHandler)
        return self
    }

    private func serializing<Value>(_ serializer: Serializer<Value>, _ automaticallyCancelling: Bool) -> DataTask<Value> {
        DataTask(request: self, automaticallyCancelling: automaticallyCancelling) { [self] done in
            respond(serializer, on: .global(), done)
        }
    }

    public func serializingData(automaticallyCancelling: Bool = false,
                                emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes) -> DataTask<Data> {
        serializing(.data(emptyResponseCodes: emptyResponseCodes), automaticallyCancelling)
    }

    public func serializingString(automaticallyCancelling: Bool = false, encoding: String.Encoding? = nil,
                                  emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes) -> DataTask<String> {
        serializing(Serializer<String>.string(encoding: encoding, emptyResponseCodes: emptyResponseCodes),
                    automaticallyCancelling)
    }

    public func serializingDecodable<Value: Decodable>(
        _ type: Value.Type = Value.self, automaticallyCancelling: Bool = false, decoder: DataDecoder = JSONDecoder(),
        emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes
    ) -> DataTask<Value> {
        serializing(Serializer<Value>.decodable(type, decoder: decoder, emptyResponseCodes: emptyResponseCodes),
                    automaticallyCancelling)
    }
}

/// A request that sends a body; its response is read like any `DataRequest`.
public typealias UploadRequest = DataRequest
