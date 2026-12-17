// [EN] What the engines that only send share (Cronet and the URLSession fallback): no `URLProtocol`, per-request
// switches or logging hook, so those requirements throw `unsupported`.
// [CN] 只支持发送请求的引擎（Cronet 与 URLSession 兜底）的共同实现：没有 `URLProtocol`、单请求开关与日志接口，
// 这些要求抛出 `unsupported`。
import Foundation

public protocol CYLSendOnlyNetworkEngine: CYLNetworkEngineProtocol {}

extension CYLSendOnlyNetworkEngine {
    public static func install(into _: URLSessionConfiguration,
                               configuration _: any CYLNetworkEngineConfiguration) throws {
        throw unsupported("install(into:configuration:)")
    }

    public static func registerSharedSession() throws { throw unsupported("registerSharedSession()") }
    /// [EN] Nothing to undo: `registerSharedSession()` never succeeds. / [CN] 无需撤销。
    public static func unregisterSharedSession() {
        // Empty on purpose: no registration ever happened.
    }

    public static var isInterceptEnabled: Bool { false }
    public static func setInterceptEnabled(_: Bool) throws { throw unsupported("setInterceptEnabled(_:)") }
    public static func setInterceptEnabled(_: Bool, for _: NSMutableURLRequest) throws {
        throw unsupported("setInterceptEnabled(_:for:)")
    }
    public static func isInterceptEnabled(for _: URLRequest) -> Bool { false }

    /// [EN] Cookies are always kept in `HTTPCookieStorage`. / [CN] Cookie 总是存在 `HTTPCookieStorage`。
    public static var isBuiltInCookieStorageEnabled: Bool { true }
    public static func setBuiltInCookieStorageEnabled(_ enabled: Bool) throws {
        if !enabled { throw unsupported("setBuiltInCookieStorageEnabled(false)") }
    }

    public static func setUploadProgress(_: @escaping CYLNetworkUploadProgressHandler,
                                         for _: NSMutableURLRequest) throws {
        throw unsupported("setUploadProgress(_:for:)")
    }

    public static var logLevel: CYLNetworkLogLevel { .off }
    public static func setLogLevel(_ level: CYLNetworkLogLevel) throws {
        if level != .off { throw unsupported("setLogLevel(_:)") }
    }
    public static func setLogHandler(_ handler: CYLNetworkLogHandler?) throws {
        if handler != nil { throw unsupported("setLogHandler(_:)") }
    }
}
