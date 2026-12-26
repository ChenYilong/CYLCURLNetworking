// [EN] The fixed values the tests use. The two hosts that answer are a local server, scripts/verify-ios/httpbin.py
// on port 8080 (scripts/verify-ios/unit.sh starts it and runs the tests). `CYL_TEST_LIVE=1` uses the public hosts
// and also runs the pinning and expired-certificate cases, which have no local stand-in. With xcodebuild, prefix
// each variable with `TEST_RUNNER_`.
// [CN] 测试用到的固定值。两个会应答的主机默认是本机服务器 scripts/verify-ios/httpbin.py（端口 8080，unit.sh 会启动它）。
// `CYL_TEST_LIVE=1` 使用公网主机，并运行没有本机替身的 pinning 与过期证书用例。xcodebuild 下变量名加 `TEST_RUNNER_` 前缀。
import Foundation

enum Fixtures {
    static let isLive = ProcessInfo.processInfo.environment["CYL_TEST_LIVE"] == "1"
    static let example = host("CYL_TEST_EXAMPLE", or: isLive ? "https://example.com" : "http://localhost:8080/")
    static let httpbin = host("CYL_TEST_HTTPBIN", or: isLive ? "https://httpbin.org" : "http://localhost:8080/")
    static let pinnable = URL(string: "https://www.iana.org/")!
    static let unresolvable = URL(string: "https://nonexistent.invalid/")!
    static let expiredCertificate = URL(string: "https://expired.badssl.com/")!
    /// Never contacted: only compared or parsed.
    static let unused = URL(string: "https://a.example")!

    static let caFile = "/ca.pem"
    static let pinnedKeyFile = "/key.pem"
    static let blockedPattern = "/x/**"

    /// A URL on the httpbin host; `path` has no leading slash.
    static func httpbin(_ path: String) -> URL { URL(string: path, relativeTo: httpbin)!.absoluteURL }

    private static func host(_ variable: String, or fallback: String) -> URL {
        URL(string: ProcessInfo.processInfo.environment[variable] ?? fallback)!
    }
}
// Temporary: makes SonarCloud analyze this file in pull request 35; reverted by the next commit.
