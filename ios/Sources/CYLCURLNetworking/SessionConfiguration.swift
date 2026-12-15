import Foundation

/// What the requests of a `Session` share. It takes the place of Alamofire's session configuration, with the
/// same property names for the settings that apply to Cronet.
public struct SessionConfiguration {
    public static var `default`: SessionConfiguration { SessionConfiguration() }

    /// Without any progress for this long, a request fails with `NSURLErrorTimedOut`.
    public var timeoutIntervalForRequest: TimeInterval = 60
    /// Sent with every request unless the request names the header itself.
    public var httpAdditionalHeaders: [String: String]?
    public var httpShouldSetCookies = true
    public var httpCookieStorage: HTTPCookieStorage? = .shared

    public init() {}
}
