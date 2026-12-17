// [EN] One entry point over the two engines. The package trait picks which one is built in: `libcurl` (default) or `Cronet`.
// The engines conform to `CYLNetworkEngineProtocol`; write against `CYLNetworkEngine.current` or `CYLNetworkEngineCurrent`.
// [CN] 两个网络引擎的统一入口。由 SwiftPM trait 决定编入哪一个：`libcurl`（默认）或 `Cronet`。
// 引擎遵循 `CYLNetworkEngineProtocol`；请通过 `CYLNetworkEngine.current` 或 `CYLNetworkEngineCurrent` 调用。
import Foundation

#if Cronet
public typealias CYLNetworkEngineCurrent = CYLCronetEngine
#elseif libcurl
public typealias CYLNetworkEngineCurrent = CYLCurlEngine
#else
public typealias CYLNetworkEngineCurrent = CYLURLSessionEngine
#endif

public enum CYLNetworkEngine {
    /// [EN] The engine the trait built in. / [CN] trait 编入的引擎。
    public static var current: any CYLNetworkEngineProtocol.Type { CYLNetworkEngineCurrent.self }

    public static var name: String { CYLNetworkEngineCurrent.name }

    /// Sends one request. With Cronet, `configure(_:)` (or `CYLCronet.start(options:)`) must have been called first.
    public static func data(for request: URLRequest,
                            completion: @escaping @Sendable (Data?, Int, Error?) -> Void) {
        CYLNetworkEngineCurrent.data(for: request, completion: completion)
    }
}

#if !Cronet && !libcurl
/// [EN] No engine trait: plain `URLSession`, which only sends. / [CN] 未选 trait 时使用 `URLSession`，只支持发送请求。
public enum CYLURLSessionEngine: CYLNetworkEngineProtocol {
    public static let name = "URLSession"
    private static let session = URLSession(configuration: .ephemeral)

    public static func makeConfiguration() -> any CYLNetworkEngineConfiguration { CYLNetworkConfiguration() }
    public static func configure(_ configuration: any CYLNetworkEngineConfiguration) throws { throw unsupported("configure(_:)") }
    public static func install(into sessionConfiguration: URLSessionConfiguration,
                               configuration: any CYLNetworkEngineConfiguration) throws {
        throw unsupported("install(into:configuration:)")
    }
    public static func registerSharedSession() throws { throw unsupported("registerSharedSession()") }
    public static func unregisterSharedSession() {}
    public static var isInterceptEnabled: Bool { false }
    public static func setInterceptEnabled(_ enabled: Bool) throws { throw unsupported("setInterceptEnabled(_:)") }
    public static func setInterceptEnabled(_ enabled: Bool, for request: NSMutableURLRequest) throws {
        throw unsupported("setInterceptEnabled(_:for:)")
    }
    public static func isInterceptEnabled(for request: URLRequest) -> Bool { false }
    public static var isBuiltInCookieStorageEnabled: Bool { true }
    public static func setBuiltInCookieStorageEnabled(_ enabled: Bool) throws {
        if !enabled { throw unsupported("setBuiltInCookieStorageEnabled(false)") }
    }
    public static func setUploadProgress(_ handler: @escaping CYLNetworkUploadProgressHandler,
                                         for request: NSMutableURLRequest) throws {
        throw unsupported("setUploadProgress(_:for:)")
    }
    public static var logLevel: CYLNetworkLogLevel { .off }
    public static func setLogLevel(_ level: CYLNetworkLogLevel) throws {
        if level != .off { throw unsupported("setLogLevel(_:)") }
    }
    public static func setLogHandler(_ handler: CYLNetworkLogHandler?) throws {
        if handler != nil { throw unsupported("setLogHandler(_:)") }
    }
    public static func data(for request: URLRequest, completion: @escaping @Sendable (Data?, Int, Error?) -> Void) {
        session.dataTask(with: request) { data, response, error in
            completion(data, (response as? HTTPURLResponse)?.statusCode ?? 0, error)
        }.resume()
    }
}
#endif
