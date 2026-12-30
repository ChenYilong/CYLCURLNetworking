import XCTest
@testable import CYLLocalProxy

final class CYLProxyRequestHeadTests: XCTestCase {
    private func parse(_ text: String) -> CYLProxyRequestHead? { CYLProxyRequestHead(head: Array(text.utf8)) }

    func testConnect() throws {
        let request = try XCTUnwrap(parse("CONNECT api.example.com:443 HTTP/1.1\r\nHost: api.example.com:443\r\n\r\n"))
        XCTAssertTrue(request.isConnect)
        XCTAssertEqual(request.host, "api.example.com")
        XCTAssertEqual(request.port, 443)
    }

    func testConnectIPv6() throws {
        let request = try XCTUnwrap(parse("CONNECT [2001:db8::1]:8443 HTTP/1.1\r\n\r\n"))
        XCTAssertEqual(request.host, "2001:db8::1")
        XCTAssertEqual(request.port, 8443)
    }

    func testAbsoluteForm() throws {
        let request = try XCTUnwrap(parse("GET http://Example.com:8080/a?c=1 HTTP/1.1\r\nHost: example.com\r\n\r\n"))
        XCTAssertFalse(request.isConnect)
        XCTAssertEqual(request.host, "Example.com")
        XCTAssertEqual(request.port, 8080)
        XCTAssertEqual(request.path.split(separator: "/", omittingEmptySubsequences: false), ["", "a?c=1"])
        let query = try XCTUnwrap(parse("GET http://example.com?x HTTP/1.1\r\n\r\n"))
        XCTAssertEqual(query.port, 80)
        XCTAssertEqual(query.path, "/?x")
    }

    func testRejects() {
        XCTAssertNil(parse("GET /origin-form HTTP/1.1\r\n\r\n"))
        XCTAssertNil(parse("GET https://example.com/ HTTP/1.1\r\n\r\n"))
        XCTAssertNil(parse("CONNECT example.com HTTP/1.1\r\n\r\n"))
        XCTAssertNil(parse("CONNECT example.com:0 HTTP/1.1\r\n\r\n"))
        XCTAssertNil(parse("CONNECT example.com:70000 HTTP/1.1\r\n\r\n"))
        XCTAssertNil(parse("CONNECT example.com:443 SPDY/3\r\n\r\n"))
        XCTAssertNil(parse("garbage\r\n\r\n"))
    }

    func testHeadEnd() {
        XCTAssertNil(CYLProxyRequestHead.headEnd(in: Array("CONNECT a:1 HTTP/1.1\r\n".utf8)))
        XCTAssertEqual(CYLProxyRequestHead.headEnd(in: Array("A\r\n\r\nrest".utf8)), 5)
    }

    func testOriginFormDropsHopByHopHeaders() throws {
        let head = "POST http://example.com/x HTTP/1.1\r\nHost: example.com\r\nProxy-Connection: keep-alive\r\n" +
            "Connection: keep-alive\r\nContent-Length: 3\r\n\r\n"
        let request = try XCTUnwrap(parse(head))
        let rewritten = request.originFormHead(from: Array(head.utf8))
        let out = try XCTUnwrap(String(bytes: rewritten, encoding: .utf8))
        XCTAssertEqual(out, "POST /x HTTP/1.1\r\nHost: example.com\r\nContent-Length: 3\r\nConnection: close\r\n\r\n")
    }

    func testIPLiterals() {
        XCTAssertTrue(CYLProxyRequestHead.isIPLiteral("192.0.2.4"))
        XCTAssertTrue(CYLProxyRequestHead.isIPLiteral("[::1]"))
        XCTAssertTrue(CYLProxyRequestHead.isIPLiteral("fe80::1%en0"))
        XCTAssertFalse(CYLProxyRequestHead.isIPLiteral("256.1.1.1"))
        XCTAssertFalse(CYLProxyRequestHead.isIPLiteral("example.com"))
        XCTAssertFalse(CYLProxyRequestHead.isIPLiteral("evil.com:80"))
        XCTAssertFalse(CYLProxyRequestHead.isIPLiteral("1::2::3"))
        // A full-width 4 (U+FF14) is a number to `isNumber` and not to `Int`: not an address, and no crash.
        XCTAssertFalse(CYLProxyRequestHead.isIPLiteral("1.2.3.\u{FF14}"))
    }

    func testHostTable() {
        let table = CYLProxyHostTable()
        table.set(["API.example.test": ["127.0.0.9", "not-an-ip"]])
        XCTAssertEqual(table.addresses(for: "api.EXAMPLE.test"), ["127.0.0.9"])
        table.resolver = { $0 == "other.test" ? ["192.0.2.1", "bad"] : nil }
        XCTAssertEqual(table.addresses(for: "other.test"), ["192.0.2.1"])
        XCTAssertEqual(table.addresses(for: "unknown.test"), [])
    }
}
