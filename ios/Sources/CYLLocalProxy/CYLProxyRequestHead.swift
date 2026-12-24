import Foundation

/// A parsed proxy request head: a `CONNECT host:port`, or a plain-HTTP request in absolute form.
/// Plain Foundation, so it is tested on every platform; the proxy itself (CYLLocalProxy.swift) needs Network.framework.
public struct CYLProxyRequestHead: Equatable {
    public let isConnect: Bool
    public let method: String
    /// Host without IPv6 brackets.
    public let host: String
    public let port: UInt16
    /// Origin-form target (`/path?query`) for plain HTTP; empty for CONNECT.
    public let path: String
    public let version: String

    static let maxHeadLength = 64 * 1024
    static let terminator: [UInt8] = [13, 10, 13, 10]

    /// The end of the head (index just past the blank line) in `bytes`, or nil if it has not arrived yet.
    public static func headEnd(in bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        for i in 0...(bytes.count - 4) where bytes[i] == 13 && bytes[i + 1] == 10 && bytes[i + 2] == 13 && bytes[i + 3] == 10 {
            return i + 4
        }
        return nil
    }

    /// Parses a head (up to and including the blank line). Nil for anything the proxy does not handle.
    public init?(head: [UInt8]) {
        guard let text = String(bytes: head, encoding: .isoLatin1) else { return nil }
        let requestLine = text.components(separatedBy: "\r\n").first ?? ""
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return nil }
        let method = parts[0]
        let target = parts[1]
        let version = parts[2]

        if method.uppercased() == "CONNECT" {
            guard let (host, port) = Self.splitHostPort(target, defaultPort: nil) else { return nil }
            self.init(isConnect: true, method: "CONNECT", host: host, port: port, path: "", version: version)
            return
        }
        guard target.lowercased().hasPrefix("http://") else { return nil }
        let rest = String(target.dropFirst(7))
        let slash = rest.firstIndex(where: { $0 == "/" || $0 == "?" }) ?? rest.endIndex
        var authority = String(rest[..<slash])
        if let at = authority.lastIndex(of: "@") { authority = String(authority[authority.index(after: at)...]) }
        var path = String(rest[slash...])
        // `rest[slash...]` is empty or starts with `/` or `?`.
        if !path.hasPrefix("/") { path = "/\(path)" }
        guard let (host, port) = Self.splitHostPort(authority, defaultPort: 80) else { return nil }
        self.init(isConnect: false, method: method, host: host, port: port, path: path, version: version)
    }

    init(isConnect: Bool, method: String, host: String, port: UInt16, path: String, version: String) {
        self.isConnect = isConnect
        self.method = method
        self.host = host
        self.port = port
        self.path = path
        self.version = version
    }

    /// `host:port`, `[v6]:port`, or (with a default port) a bare host.
    static func splitHostPort(_ authority: String, defaultPort: UInt16?) -> (String, UInt16)? {
        guard !authority.isEmpty else { return nil }
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            let host = String(authority[authority.index(after: authority.startIndex)..<close])
            let after = authority[authority.index(after: close)...]
            let port: UInt16?
            if after.isEmpty { port = defaultPort } else if after.hasPrefix(":") { port = UInt16(after.dropFirst()) } else { return nil }
            guard !host.isEmpty, let p = port, p > 0 else { return nil }
            return (host, p)
        }
        guard let colon = authority.lastIndex(of: ":") else {
            guard let p = defaultPort else { return nil }
            return (authority, p)
        }
        let host = String(authority[..<colon])
        guard !host.isEmpty, !host.contains(":"), let p = UInt16(authority[authority.index(after: colon)...]), p > 0 else { return nil }
        return (host, p)
    }

    private static let hopByHop: Set<String> = ["proxy-connection", "proxy-authorization", "connection", "keep-alive"]

    /// The head with the request line in origin form, hop-by-hop headers removed and `Connection: close` added.
    public func originFormHead(from head: [UInt8]) -> [UInt8] {
        let text = String(bytes: head, encoding: .isoLatin1) ?? ""
        var lines = text.components(separatedBy: "\r\n")
        while lines.last == "" { lines.removeLast() }
        var out = "\(method) \(path) \(version)\r\n"
        for line in lines.dropFirst() {
            let name = line.split(separator: ":", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            if Self.hopByHop.contains(name) { continue }
            out += line + "\r\n"
        }
        out += "Connection: close\r\n\r\n"
        return Array(out.utf8)
    }

    /// True for an IPv4 or IPv6 literal (with or without brackets); such a string never needs DNS.
    public static func isIPLiteral(_ s: String) -> Bool {
        var v = s.trimmingCharacters(in: .whitespaces)
        if v.hasPrefix("[") && v.hasSuffix("]") { v = String(v.dropFirst().dropLast()) }
        let octets = v.split(separator: ".", omittingEmptySubsequences: false)
        if octets.count == 4, octets.allSatisfy({ !$0.isEmpty && $0.count <= 3 && $0.allSatisfy(\.isNumber) && (Int($0) ?? 256) <= 255 }) {
            return true
        }
        let core = v.split(separator: "%", maxSplits: 1).first.map(String.init) ?? ""
        guard core.contains(":") else { return false }
        let hex = CharacterSet(charactersIn: "0123456789abcdefABCDEF:.")
        return core.unicodeScalars.allSatisfy { hex.contains($0) } && core.components(separatedBy: "::").count <= 2
    }

    /// A plain response with a short text body, for errors.
    static func errorResponse(_ status: Int, _ reason: String) -> [UInt8] {
        let body = "\(status) \(reason)\n"
        return Array("HTTP/1.1 \(status) \(reason)\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8)
    }
}
