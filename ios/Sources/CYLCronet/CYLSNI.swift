import Foundation

/// Per-request IP direct connection, written as request headers the way zhtut/SSURLSession and curl do it:
///
///     resolve: api.example.com:443:203.0.113.10
///     connectTo: api.example.com:443:203.0.113.10:8443
///
/// The TLS handshake (SNI) and the certificate check keep using `api.example.com`; only the address changes, so the
/// server at that address needs a certificate for that name. An IPv6 address goes in brackets. Several entries are
/// separated by commas. The headers are never sent to the server.
public enum CYLSNI {
    public static let resolveHeader = "resolve"
    public static let connectToHeader = "connectTo"

    private static let entry = "^([A-Za-z0-9.*-]+):([0-9]{1,5}):(\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9.-]+)(?::([0-9]{1,5}))?$"

    /// The headers without the two above, and the Chromium mapping rules they ask for.
    static func extract(from headers: [String: String]) throws -> (headers: [String: String], rules: [String]) {
        var sent: [String: String] = [:]
        var rules: [String] = []
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            let isResolve = name.caseInsensitiveCompare(resolveHeader) == .orderedSame
            let isConnectTo = name.caseInsensitiveCompare(connectToHeader) == .orderedSame
            guard isResolve || isConnectTo else {
                sent[name] = value
                continue
            }
            for item in value.split(separator: ",") {
                rules.append(try rule(item.trimmingCharacters(in: .whitespaces), hasTargetPort: isConnectTo))
            }
        }
        return (sent, rules)
    }

    /// `MAP host:port address[:port]` for one `host:port:address[:port]` entry.
    static func rule(_ text: String, hasTargetPort: Bool) throws -> String {
        let expression = try NSRegularExpression(pattern: entry)
        let range = NSRange(text.startIndex..., in: text)
        guard let match = expression.firstMatch(in: text, range: range) else { throw invalid(text) }
        let parts = (1..<match.numberOfRanges).map { index -> String? in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
        guard let host = parts[0], let port = parts[1], let address = parts[2], (parts[3] != nil) == hasTargetPort
        else { throw invalid(text) }
        let target = parts[3].map { "\(address):\($0)" } ?? address
        return "MAP \(host):\(port) \(target)"
    }

    private static func invalid(_ text: String) -> NSError {
        NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL, userInfo: [
            NSLocalizedDescriptionKey: "invalid resolve / connectTo entry: \(text)"
        ])
    }
}
