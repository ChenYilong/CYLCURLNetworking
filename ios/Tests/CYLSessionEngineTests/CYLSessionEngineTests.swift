// [EN] `SessionConfiguration.engine`: Cronet stays the default; `.libcurl` is opt-in. The requests go to
// scripts/verify-ios/httpbin.py (verify-ios/unit.sh starts it; `TEST_RUNNER_CYL_TEST_HTTPBIN` names it).
// [CN] `SessionConfiguration.engine`：默认仍是 Cronet，`.libcurl` 需主动选择。请求发往本机 httpbin.py（unit.sh 会启动）。
import CYLCURLNetworking
import XCTest

final class CYLSessionEngineTests: XCTestCase {
    private let base = URL(string: ProcessInfo.processInfo.environment["CYL_TEST_HTTPBIN"] ?? "http://localhost:8080/")!

    private func url(_ path: String) -> URL { URL(string: path, relativeTo: base)!.absoluteURL }

    private func session(cookies: Bool = true) -> Session {
        var configuration = SessionConfiguration()
        configuration.engine = .libcurl
        configuration.httpShouldSetCookies = cookies
        configuration.httpCookieStorage = cookies ? .shared : nil
        return Session(configuration: configuration)
    }

    func testCronetIsTheDefault() {
        XCTAssertEqual(SessionConfiguration().engine, .cronet)
        XCTAssertEqual(SessionConfiguration.default.engine, .cronet)
        XCTAssertEqual(Session.default.configuration.engine, .cronet)
    }

    func testLibcurlGet() async {
        let response = await session().request(url("/")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.response?.statusCode, 200)
        XCTAssertEqual(response.value, "<title>Example Domain</title>")
    }

    func testLibcurlPostSendsTheBody() async {
        let uploaded = await session().upload(Data("hello-session-body".utf8), to: url("/post")).serializingString().response
        XCTAssertNil(uploaded.error)
        XCTAssertTrue(uploaded.value?.contains("hello-session-body") == true, uploaded.value ?? "nil")
        let encoded = await session().request(url("/post"), method: .post, parameters: ["a": "b"],
                                              encoding: URLEncoding.httpBody).serializingString().response
        XCTAssertTrue(encoded.value?.contains("a=b") == true, encoded.value ?? "nil")
    }

    func testLibcurlHeaderReachesTheServer() async {
        let response = await session().request(url("/headers"), headers: ["X-Cyl": "engine"]).serializingString().response
        XCTAssertTrue(response.value?.contains("engine") == true, response.value ?? "nil")
    }

    func testLibcurlFollowsARedirectThroughRequest() async {
        let response = await session().request(url("/redirect-to?url=/")).serializingString().response
        XCTAssertNil(response.error)
        XCTAssertEqual(response.response?.statusCode, 200)
        XCTAssertEqual(response.value, "<title>Example Domain</title>")
    }

    func testLibcurlRedirectHandlerCanStopTheRedirect() async {
        let session = session()
        let response = await session.request(url("/redirect-to?url=/"))
            .redirect(using: Redirector.doNotFollow).serializingString(emptyResponseCodes: [302]).response
        XCTAssertEqual(response.response?.statusCode, 302)
    }

    func testLibcurlDecodesGzip() async {
        let response = await session().request(url("/gzip")).serializingString().response
        XCTAssertEqual(response.value, "{\"gzipped\": true}")
    }

    func testLibcurlStoresAndSendsCookies() async {
        let session = session()
        let set = await session.request(url("/cookies/set/cylengine/one")).serializingString().response
        XCTAssertTrue(set.value?.contains("cylengine") == true, set.value ?? "nil")
        let again = await session.request(url("/cookies")).serializingString().response
        XCTAssertTrue(again.value?.contains("cylengine") == true, again.value ?? "nil")
    }

    func testLibcurlSendsNoCookiesWhenTheSessionTurnsThemOff() async {
        _ = await session().request(url("/cookies/set/cyloff/one")).serializingString().response
        let response = await session(cookies: false).request(url("/cookies")).serializingString().response
        XCTAssertFalse(response.value?.contains("cyloff") == true, response.value ?? "nil")
    }

    func testLibcurlFailureIsAnError() async {
        let response = await session().request(URL(string: "http://127.0.0.1:1/")!).serializingString().response
        XCTAssertNotNil(response.error)
    }
}
