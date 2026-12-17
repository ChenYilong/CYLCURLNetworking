// [EN] The fixed values the tests use. The two hosts that answer can be replaced, for example by a local server:
// `TEST_RUNNER_CYL_TEST_HTTPBIN=http://127.0.0.1:8080/ xcodebuild test …`.
// [CN] 测试用到的固定值。两个会应答的主机可用环境变量替换（例如换成本机服务器）。
import Foundation

enum Fixtures {
    static let example = host("CYL_TEST_EXAMPLE", or: "https://example.com") // NOSONAR: test fixture
    static let httpbin = host("CYL_TEST_HTTPBIN", or: "https://httpbin.org") // NOSONAR: test fixture
    static let pinnable = URL(string: "https://www.iana.org/")! // NOSONAR: test fixture
    static let unresolvable = URL(string: "https://nonexistent.invalid/")! // NOSONAR: test fixture
    static let expiredCertificate = URL(string: "https://expired.badssl.com/")! // NOSONAR: test fixture
    /// Never contacted: only compared or parsed.
    static let unused = URL(string: "https://a.example")! // NOSONAR: test fixture

    static let caFile = "/ca.pem" // NOSONAR: test fixture
    static let pinnedKeyFile = "/key.pem" // NOSONAR: test fixture
    static let blockedPattern = "/x/**" // NOSONAR: test fixture

    /// A URL on the httpbin host; `path` has no leading slash.
    static func httpbin(_ path: String) -> URL { URL(string: path, relativeTo: httpbin)!.absoluteURL }

    private static func host(_ variable: String, or fallback: String) -> URL {
        URL(string: ProcessInfo.processInfo.environment[variable] ?? fallback)!
    }
}
