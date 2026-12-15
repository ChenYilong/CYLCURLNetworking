import Foundation

/// A request whose response body is written to a file as it arrives.
public final class DownloadRequest: Request {
    public struct Options: OptionSet {
        public static let createIntermediateDirectories = Options(rawValue: 1 << 0)
        public static let removePreviousFile = Options(rawValue: 1 << 1)

        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }
    }

    public typealias Destination = (_ temporaryURL: URL, _ response: HTTPURLResponse) -> (destinationURL: URL, options: Options)

    private let destination: Destination?
    private let temporaryURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("CYLCURLNetworking-\(UUID().uuidString).tmp")
    private var handle: FileHandle?
    private var moveFailure: AFError?

    /// Where the body was saved; nil until the download has succeeded.
    public private(set) var fileURL: URL?

    init(session: Session, interceptor: RequestInterceptor?, destination: Destination?,
         make: @escaping () throws -> URLRequest) {
        self.destination = destination
        super.init(session: session, interceptor: interceptor, make: make)
    }

    override func resetBody() {
        try? handle?.close()
        handle = nil
        try? FileManager.default.removeItem(at: temporaryURL)
    }

    override func receive(_ data: Data) throws {
        if handle == nil {
            try Data().write(to: temporaryURL)
            handle = try FileHandle(forWritingTo: temporaryURL)
        }
        try handle?.write(contentsOf: data)
    }

    override func finalize() {
        guard error == nil, let response = response else { return resetBody() }
        if handle == nil { try? receive(Data()) }
        try? handle?.close()
        handle = nil
        let target = destination?(temporaryURL, response) ?? (temporaryURL, [])
        do {
            if target.0 != temporaryURL { try move(to: target.0, options: target.1) }
            fileURL = target.0
        } catch {
            moveFailure = .downloadedFileMoveFailed(error: error, source: temporaryURL, destination: target.0)
        }
    }

    private func move(to url: URL, options: Options) throws {
        let files = FileManager.default
        if options.contains(.removePreviousFile) && files.fileExists(atPath: url.path) {
            try files.removeItem(at: url)
        }
        if options.contains(.createIntermediateDirectories) {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try files.moveItem(at: temporaryURL, to: url)
    }

    private func respond<Value>(_ serializer: Serializer<Value>?, on queue: DispatchQueue,
                                value: @escaping (URL) -> Value?,
                                _ completionHandler: @escaping (AFDownloadResponse<Value>) -> Void) {
        whenFinished { [self] in
            let result: Result<Value, AFError>
            if let failure = validatedError ?? moveFailure {
                result = .failure(failure)
            } else if let serializer = serializer {
                let data = fileURL.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
                result = serializer.result(response, data, nil)
            } else if let made = fileURL.flatMap(value) {
                result = .success(made)
            } else {
                result = .failure(.responseSerializationFailed(reason: .inputDataNilOrZeroLength))
            }
            let made = AFDownloadResponse<Value>(request: request, response: response, fileURL: fileURL, result: result)
            queue.async { completionHandler(made) }
        }
    }

    @discardableResult
    public func response(queue: DispatchQueue = .main,
                         completionHandler: @escaping (AFDownloadResponse<URL?>) -> Void) -> Self {
        respond(nil, on: queue, value: { .some($0) }, completionHandler)
        return self
    }

    @discardableResult
    public func responseData(queue: DispatchQueue = .main, emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes,
                             completionHandler: @escaping (AFDownloadResponse<Data>) -> Void) -> Self {
        respond(.data(emptyResponseCodes: emptyResponseCodes), on: queue, value: { _ in nil }, completionHandler)
        return self
    }

    public func serializingDownloadedFileURL() -> DownloadTask<URL> {
        DownloadTask(request: self) { [self] done in respond(nil, on: .global(), value: { $0 }, done) }
    }

    public func serializingData(emptyResponseCodes: Set<Int> = defaultEmptyResponseCodes) -> DownloadTask<Data> {
        DownloadTask(request: self) { [self] done in
            respond(.data(emptyResponseCodes: emptyResponseCodes), on: .global(), value: { _ in nil }, done)
        }
    }
}
