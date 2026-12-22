import Foundation

/// What the requests of a `Session` share. It takes the place of Alamofire's session configuration, with the
/// same property names for the settings that apply to Cronet.
public struct SessionConfiguration {
    public static var `default`: SessionConfiguration { SessionConfiguration() }

    /// What carries the requests. `.cronet` is the default and the only choice before this setting existed.
    public enum Engine: Sendable {
        /// Chromium's network stack: HTTP/3, QUIC.
        case cronet
        /// libcurl (CYLCurl), the same engine `CYLNetworkEngine` uses with the `libcurl` trait. It needs that trait, which is
        /// on by default; without it a request fails with `NSURLErrorUnsupportedURL`. It follows the settings made with
        /// `CYLNetworkEngine.configure(_:)` (host mapping, CA file, pinning, proxy).
        case libcurl
    }

    public var engine: Engine = .cronet
    /// Without any progress for this long, a request fails with `NSURLErrorTimedOut`.
    public var timeoutIntervalForRequest: TimeInterval = 60
    /// Sent with every request unless the request names the header itself.
    public var httpAdditionalHeaders: [String: String]?
    public var httpShouldSetCookies = true
    public var httpCookieStorage: HTTPCookieStorage? = .shared

    public init() {}
}
