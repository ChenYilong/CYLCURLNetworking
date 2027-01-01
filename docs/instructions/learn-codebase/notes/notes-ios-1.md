> Commit read: ab4ca52. Date: 2026-12-17. Status: **unverified** (AI-generated; not reviewed by the maintainer). Nothing was built or run in the ab4ca52 pass. The libcurl and engine layer is in [notes-ios-2.md](notes-ios-2.md).

# Notes: iOS area (Swift package, Cronet wrapper, Alamofire-style API, local proxy, demo app)

## 1. Overview

The iOS side is one Swift package (`Package.swift`, swift-tools-version 6.1, platforms `.iOS(.v15)`, `.macOS(.v10_15)`, `swiftLanguageModes: [.v5]`) with six library products, the traits `libcurl` (default) and `Cronet`, and two test targets (`CYLCurlTests`, `CYLLocalProxyTests`). The products `CYLNetworkEngine` and `CYLCurl` and the targets `CYLCurlShim` and binary `libcurl` are new since 5d34ac7 (notes-ios-2.md). The Cronet wrapper, Alamofire-style, proxy and demo sources are unchanged since 5d34ac7 (checked with `git diff --stat`); they were read again in full. The table below covers the older products.

| Product / target | Path | Depends on | What it is |
|---|---|---|---|
| `CYLCURLNetworking` | `ios/Sources/CYLCURLNetworking` | `CYLCronet` | Alamofire-named API (`AF`, `Session`, `DataRequest`, ...) on Cronet. No Alamofire, no `URLSession`. |
| `CYLCronet` | `ios/Sources/CYLCronet` | `Cronet` | Small request API (`CYLCronet.start/request/setHostMappings`), engine management, cookies, redirects, per-request `resolve`/`connectTo` rules. Also exposes an SPI (`@_spi(CYLCURLNetworking)`) used by the Alamofire-style module. |
| `Cronet` | `Binaries/ios/Cronet.xcframework` (binary target) | - | Self-built Cronet 154.0.8037.49, C API only (`Cronet_*`). Not read (vendored binary). |
| `CYLLocalProxy` | `ios/Sources/CYLLocalProxy` | none | Local HTTP CONNECT proxy on 127.0.0.1 for WKWebView HTTPDNS (iOS 17+ `proxyConfigurations`). No Cronet. |
| `CYLLocalProxyTests` | `ios/Tests/CYLLocalProxyTests` | `CYLLocalProxy` | 8 XCTest cases (request-head parser, host table). |

The demo app `CYLCURLNetworkingDemo/` is an Xcode project (SwiftUI) that uses the published package.

## 2. File-by-file map

### Package.swift
Declares the products and traits above (notes-ios-2.md, section 2). Comment on the proxy product: "iOS 17+ proxyConfigurations. No Cronet dependency." The `Cronet` binary target is a path-based XCFramework (`Binaries/ios/Cronet.xcframework`, slices `ios-arm64` and `ios-arm64_x86_64-simulator` per its `Info.plist`).

### ios/Sources/CYLCronet (Cronet wrapper)
- `CYLCronet.swift`: public `CYLCronetOptions` (`enableQuic`, `enableHttp2`, `enableBrotli`, `userAgent`, `hostMappings`), `CYLCronetResponse` (`url`, `status`, `headers`, `body`), and `CYLCronet` (static): `errorDomain` ("CYLCronet"), `networkErrorDomain` ("CYLCronetNetwork"), `netErrorKey`, `start(options:)`, `setHostMappings(_:)`, `engineVersion`, `request(url:method:headers:body:completion:) -> CYLCronetTask?`, `hostResolverRules(for:)`. Internal: `makeExchange` (picks engine), `override` (per-request engine cache, limit 8, LRU), `replaceEngine`. SPI: `stream(...)` used by the Alamofire-style module.
- `CYLEngine.swift`: one `Cronet_Engine`. One shared serial callback queue (`com.chenyilong.cylcronet.callbacks`) and a Cronet executor that posts onto it. Params: QUIC/HTTP2/Brotli flags, HTTP cache disabled, user agent (`Cronet/<version>` when none given), `HostResolverRules` in experimental options JSON. Reference counting (`acquire`/`release`/`retire`); a retired engine with no active request is shut down after 1 s, retried every 1 s until `Cronet_Engine_Shutdown` succeeds.
- `CYLExchange.swift`: public `CYLCronetTask` (`cancel()`); SPI `CYLExchangeEvents` (redirect/response/data/sent/finish closures) and `CYLHead` (url, status, headers; repeated headers joined with ", "); internal `CYLExchange` wraps one `Cronet_UrlRequest`: upload data provider (whole body in memory), 32 KB read buffers, idle timer (restarted on every callback; default 60 s), cancel code kept until the request exists.
- `CYLCall.swift`: one `CYLCronet.request`: follows redirects hop by hop (new exchange per hop), collects the body, builds `CYLCronetResponse`, capitalises all-lower-case header names (HTTP/2) to `Content-Type` style. Completion runs on `DispatchQueue.global()`.
- `CYLHop.swift`: SPI helpers shared by both APIs: `redirectLimit` (20), `headers(of:cookies:)` (drops `Accept-Encoding`, `Content-Length`; adds stored cookies unless a `Cookie` header exists), `response(_:to:cookies:)` (stores `Set-Cookie`; builds `HTTPURLResponse` with version "HTTP/1.1"), `redirected(_:after:to:)` (301/302 on POST and 303 on non-HEAD become GET without body and `Content-Type`; `Authorization` and `Cookie` dropped when the host changes).
- `CYLErrors.swift`: SPI `CYLErrors.urlError`: maps Chromium codes to `NSURLErrorDomain` (for example -105 to CannotFindHost, -200 to ServerCertificateUntrusted, -202 to ServerCertificateHasUnknownRoot, -7/-118 to TimedOut); other -2xx become ServerCertificateUntrusted, others Unknown; keeps the Chromium code under `CYLCronet.netErrorKey` and the original in `NSUnderlyingErrorKey`.
- `CYLSNI.swift`: public `CYLSNI.resolveHeader`/`connectToHeader`; internal `extract` removes both headers (case-insensitive) and turns each comma-separated entry into `MAP host:port address[:port]`; regex-validated; a wrong shape throws `NSURLErrorBadURL`.

### ios/Sources/CYLCURLNetworking (Alamofire-style)
- `Exports.swift`: `@_exported import CYLCronet` and `Foundation`, so `CYLCronetOptions`/`CYLCronet` are visible after `import CYLCURLNetworking`.
- `Session.swift`: `AF = Session.default`; `Session(configuration:interceptor:redirectHandler:)`; `request` (dictionary parameters, `Encodable` parameters, `URLRequestConvertible`), `upload` (Data, file URL mapped, multipart), `download` (parameters or convertible, `to:`). Adds `HTTPHeaders.default` (only `Accept-Language`) and `httpAdditionalHeaders` unless the request sets the header.
- `SessionConfiguration.swift`: struct with `timeoutIntervalForRequest` (60), `httpAdditionalHeaders`, `httpShouldSetCookies`, `httpCookieStorage` (.shared).
- `Request.swift`: `Request` base class (own serial queue): build (`make`), default headers, `authenticate` (Basic), adapters, send via `CYLCronet.stream`, attempt counter that drops events of replaced attempts, redirects through `RedirectHandler`, validators, retriers (`RetryResult`), progress (`uploadProgress`, `downloadProgress`; total -1 for encoded bodies), `cancel()`, `whenFinished`. Reads an `httpBodyStream` fully into memory.
- `DataRequest.swift`: in-memory body; `response`, `responseData`, `responseString`, `responseDecodable`, `serializingData/String/Decodable`; `typealias UploadRequest = DataRequest`.
- `DownloadRequest.swift`: writes to a temp file `CYLCURLNetworking-<UUID>.tmp` in the temporary directory, then `Destination` closure and `Options` (`createIntermediateDirectories`, `removePreviousFile`); `fileURL`; `response`, `responseData`, `serializingDownloadedFileURL`, `serializingData`.
- `Response.swift`: `DataResponse`/`DownloadResponse`, `AFDataResponse`/`AFDownloadResponse`, `DataDecoder`, internal `Serializer`, `defaultEmptyResponseCodes` ([204, 205]), `DataTask`/`DownloadTask` (async; `automaticallyCancelling` only on `DataTask`).
- `Validation.swift`: `validate()` (200..<300 and content type vs the request's `Accept` header; no `Accept` means no content-type check), `validate(statusCode:)`, `validate(contentType:)`, custom `validate` on `DataRequest`.
- `Interceptors.swift`: `RequestAdapter`, `RequestRetrier`, `RequestInterceptor` (default no-ops), `Interceptor` (chains), `RetryPolicy` (limit 2, backoff 2^n*0.5 s, idempotent methods, statuses 408/500/502/503/504, URL error codes), `RedirectHandler`, `Redirector` (`follow`, `doNotFollow`, `modify`).
- `AFError.swift`: `AFError` with Alamofire's case names but fewer reasons; helpers; `URLError.chromiumErrorCode`.
- `HTTPTypes.swift`: `HTTPMethod` (includes QUERY), `HTTPHeader` (static builders, `.resolve(host:port:ip:)`, `.connectTo(host:port:ip:ipPort:)`), `HTTPHeaders`, `URLConvertible`, `URLRequestConvertible`, `URLRequest.method/headers`.
- `ParameterEncoding.swift`: `URLEncoding` (sorted keys, `key[]` arrays, `1`/`0` booleans), `JSONEncoding`, `JSONParameterEncoder`, `URLEncodedFormParameterEncoder`.
- `MultipartFormData.swift`: in-memory multipart body; boundary `cyl.boundary.<UUID>`; names/file names escape quotes and line breaks; uses `UniformTypeIdentifiers` for MIME types.

### ios/Sources/CYLLocalProxy and tests
- `CYLLocalProxy.swift`: `CYLProxyHostTable` (plain Foundation; `set`, `resolver`, `addresses(for:)`: table first, then resolver; non-IP values filtered) and, under `#if canImport(Network)`, `CYLLocalProxy` (@objc): `shared`, `hostTable`, `fallbackToSystemDNS`, `connectTimeout` (10 s), `portDidChange`, `connectionLogger`, `port`, `setHostMappings`, `setHostAddresses`, `start(preferredPort:completion:)`, `stop()`; extension (`#if canImport(WebKit)`, iOS 17 / macOS 14) `apply(to:)`, `remove(from:)`.
- `CYLProxyRequestHead.swift`: parser for `CONNECT host:port` and absolute-form `http://` requests; `headEnd`, `originFormHead` (drops proxy-connection, proxy-authorization, connection, keep-alive; adds `Connection: close`), `isIPLiteral`, `errorResponse`; head limit 64 KB.
- `ios/Tests/CYLLocalProxyTests/CYLProxyRequestHeadTests.swift`: connect, IPv6, absolute form, rejects, head end, hop-by-hop, IP literals, host table.

### CYLCURLNetworkingDemo (demo app)
- `CYLCURLNetworkingDemo.xcodeproj/project.pbxproj`: objectVersion 77, one app target with a file-system-synchronized group `App`, iOS deployment target 15.0, Swift 5, bundle id `com.chenyilong.CYLCURLNetworkingDemo`. The package dependency is a **remote** `XCRemoteSwiftPackageReference` (`https://github.com/ChenYilong/CYLCURLNetworking.git`, up to next minor from 0.3.0), product `CYLCURLNetworking`.
- `.../xcshareddata/swiftpm/Package.resolved`: pins the package at version 0.3.0.
- `App/DemoApp.swift`: SwiftUI `DemoApp` and `RequestView`: URL field, optional `resolve` field (sent as the `resolve` header), `AF.request(...).validate().responseString`; launch arguments `-url` and `-resolve` preset the fields (read via `UserDefaults`); prints `CYLDEMO ...`; auto-sends on appear.
- `App/LaunchScreen.storyboard`, `App/Assets.xcassets/**` (Contents.json files read; the two PNGs `LaunchPicture@2x.png`, `LaunchPicture@3x.png` are images, not read as text).

### Docs of the area
`docs/CYLCURLNetworking.md` (API map, SNI headers, differences from Alamofire) and `docs/cronet-ios.md` (Cronet 154 build facts, usage, rebuild steps, 107 history). I also read `docs/cyllocalproxy.md` for the proxy skill.

### Skipped (not read, with reason)
- `Binaries/ios/Cronet.xcframework` (vendored binary; only its `Info.plist` slice list was read), `Binaries/ios/Cronet-Static.xcframework.zip`, `checksums.txt` (old 107 package, unused by `Package.swift`).
- `CYLCURLNetworkingDemo/App/Assets.xcassets/LaunchPicture.imageset/*.png` (binary images).
- `scripts/verify-ios/*` (VerifyTests, VerifySessionTests, VerifyObjCTests, run.sh, server.py): belong to the scripts area; they are where the Alamofire-style and Cronet tests live.
- `Binaries/ios/libcurl-HTTP2.xcframework` (vendored static library; only its `Info.plist`, size and embedded curl version string 8.24.0 were looked at), `ios/Sources/CYLCurl/Resources/cacert.pem` (CA bundle data), `ios/Sources/CYLCurl/LICENSE-EMASCurl` and `third-party-licenses/` (license texts).

## 3. Data and control flow

**Alamofire-style request.** `AF.request` creates a `DataRequest`, which starts on its own queue: `make` the `URLRequest` (encoding, headers) -> add session default headers -> Basic credential -> adapters (request's, then session's) -> `CYLHop.headers` (cookies from `HTTPCookieStorage`) -> `CYLCronet.stream` (starts a default engine if none; extracts `resolve`/`connectTo` into rules; picks the engine; `CYLExchange.start`) -> Cronet callbacks on the shared callback queue -> events hop to the request queue (dropped if the attempt id changed) -> redirects: `CYLHop.redirected` + `RedirectHandler`, then a new `send` -> on finish: `complete` asks retriers (only if a validation or transport error exists), else `end` -> response handlers run via `whenFinished` and the serializer.

**Small API.** `CYLCronet.request` -> `CYLCall.send` (needs a started engine) -> `CYLExchange`; redirects are followed inside `CYLCall`; cookies stored per hop; completion on a global queue.

**Engines.** One base engine from `start(options:)`; each distinct set of request-level rules (plus global mapping) gets its own engine (max 8, least recently used retired). `setHostMappings` and a real `start` after a default start replace the base engine and retire all override engines; retired engines shut down once their last request ends.

**Proxy.** `start` -> `NWListener` on 127.0.0.1 -> per client connection: read head (max 64 KB) -> parse -> addresses from `hostTable` (mapped IPs first, then the host name via system DNS when `fallbackToSystemDNS` or nothing mapped) -> try endpoints in order -> CONNECT answers `200 Connection Established` and relays bytes both ways; plain HTTP sends the origin-form head, then relays. Errors answer 400 or 502. On `willEnterForegroundNotification` the listener is rebuilt if not ready.

## 4. Platform requirements (from manifests)
- SwiftPM tools 6.1 (5.6 at tag 0.3.0); `.iOS(.v15)`, `.macOS(.v10_15)` in `Package.swift`; demo project deployment target iOS 15.0, Swift 5.
- Cronet XCFramework: iOS only (`ios-arm64`, `ios-arm64_x86_64-simulator`), per its `Info.plist` and `docs/cronet-ios.md` (Cronet 154.0.8037.49, minimum iOS 15, dynamic framework about 20 MB).
- Proxy: `apply(to:)`/`remove(from:)` are `@available(iOS 17.0, macOS 14.0, *)`; the rest of the proxy needs Network.framework only.
- `MultipartFormData` imports `UniformTypeIdentifiers`.

## 5. How an integrator uses it
See `skills/cylcurlnetworking/references/ios.md` and `webview-proxy.md` (updated in this run). In short: add the package product (`CYLCURLNetworking`, `CYLCronet` or `CYLLocalProxy`), optionally `CYLCronet.start(options:)` with `hostMappings`, use `AF.request(...)` or `CYLCronet.request(...)`; for WebViews use `CYLLocalProxy.shared` and `apply(to:)` on iOS 17+.

## 6. Gotchas (checked in the source unless marked)
- `CYLCronet.request` needs a real `start`; `AF` requests start Cronet with defaults. A `start` after a default start still applies; the doc comment "Later calls do nothing" is only true after a real `start`.
- An invalid host mapping makes `hostResolverRules` return nil: `setHostMappings` is silently ignored, and `start(options:)` starts with no mapping at all, with no error.
- Per-request rules create engines and new connections (max 8 cached).
- `CYLCronet.request` returns nil and calls back an error before `start`.
- Uploads are in memory; downloads cannot resume; no cache, no pinning, no `URLCredential` challenges.
- `HTTPURLResponse.allHeaderFields` and `Content-Length`: the response always reports HTTP/1.1 as version, whatever protocol Cronet used.
- `stop()` of the proxy does not clear data stores' `proxyConfigurations`.
- The proxy resolver runs on the proxy's single queue.

## 7. Leads
Each lead is labelled: **read-only** (from reading, not run), **checked-in-source** (verified by reading the checked-in files, with the place named), **reproduced** (run).

1. **reproduced in the 5d34ac7 run, not re-run at ab4ca52** (proxy sources unchanged): `CYLLocalProxyTests` pass: 8 tests, 0 failures, on macOS (Apple Swift 6.4.2). Run in a temporary package copy that contains only `CYLLocalProxy`, its tests and a copy of the manifest without the Cronet target (the real manifest was not run: swift manifest compilation is blocked in the sandbox, and the Cronet binary is not needed for these tests). This also shows the proxy target (including the Network/WebKit parts) compiles for macOS.
2. **resolved at ab4ca52** (was: `docs/CYLCURLNetworking.md` named the removed root libcurl directory as if present): lines 6-7 now say it was removed. (checked-in-source)
3. **resolved at ab4ca52** (was: `AGENTS.md` said the demo uses the local package): it now says the released package from GitHub, which matches `project.pbxproj` (up to next minor from 0.3.0) and `Package.resolved` (0.3.0). The demo still does not exercise the working tree. (checked-in-source)
4. **fixed by this run's uncommitted skill edit** (at ab4ca52 `skills/cylcurlnetworking/references/ios.md` says "from 0.2.0" in prose and 0.3.0 in code). (checked-in-source)
5. **checked-in-source** (manifest and `Info.plist`) plus **read-only** (build result): `Package.swift` lists `.macOS(.v10_15)`, but `Cronet.xcframework` has no macOS slice, so `CYLCronet`/`CYLCURLNetworking` cannot link for macOS. Not built. Separately, `MultipartFormData` uses `UTType` (macOS 11+), which would also fail against a 10.15 deployment target (**read-only**).
6. **read-only**: `DownloadRequest.finalize` moves the file to the destination whenever there is no transport error, because validators are only evaluated when the response handler runs; a failed `validate()` (for example 404) may still leave a file at the destination. Not run.
7. **read-only**: `CYLEngine.shutDown` retries every second without a limit if `Cronet_Engine_Shutdown` keeps failing.
8. **read-only**: `CYLLocalProxy` adds a `willEnterForegroundNotification` observer on the first `start` and never removes it (guarded by `wantsRunning`, so harmless but not cleaned up).
9. **checked-in-source**: the doc comment of `CYLCronet.networkErrorDomain` says -202 means "a certificate that does not match"; `CYLErrors` maps -202 to `NSURLErrorServerCertificateHasUnknownRoot` and -200 to `NSURLErrorServerCertificateUntrusted` (-1202), which is what `docs/cronet-ios.md` calls the name mismatch. Consistent with the docs, but the code comment is imprecise.
10. **checked-in-source**: `ios/Tests` now also has `CYLCurlTests` (libcurl engine and wrapper protocols, mostly against public hosts). The Network.framework parts of the proxy and `CYLCronet`/`CYLCURLNetworking` still have no test under `ios/Tests`; they are tested through `scripts/verify-ios` (not read) and by hand.

## 8. Skill edits of the 5d34ac7 run
- `skills/cylcurlnetworking/references/ios.md`: macOS slice note; `resolve`/`connectTo` shapes and precedence; `SessionConfiguration`; upload/download limits; `CYLCronetOptions` fields and `engineVersion`; `start` rules (nil task and error code 1 before `start`, default start by `AF`); `setHostMappings` new engine; silent drop of invalid mappings. Verified by reading the code named in section 2.
- `skills/cylcurlnetworking/references/webview-proxy.md`: additional API (`setHostAddresses`, `fallbackToSystemDNS`, `connectTimeout`, `start(preferredPort:)`, `port`, `remove(from:)`), resolver runs on the proxy queue, `apply(to:)` needs a port, `stop()` does not clear data stores, availability iOS 17 / macOS 14. Verified by reading the code; the parser and host table by the test run in lead 1.

## 9. Hand-offs
- HAND-OFF: docs/instructions/skills/cylcurlnetworking/references/troubleshooting.md: `Binaries/ios/Cronet.xcframework` has only `ios-arm64` and `ios-arm64_x86_64-simulator` slices (verified by reading its `Info.plist`); a macOS or Catalyst build of `CYLCronet` has nothing to link against (build not run).
- HAND-OFF: docs/instructions/skills/cylcurlnetworking/SKILL.md or docs/instructions/skills/README.md: the demo app is pinned to the published 0.3.0 tag, so a release bump must also change the demo's `Package.resolved` / minimum version (verified by reading the demo project files).
- No Android proxy facts were received for `webview-proxy.md`; its Android section is unchanged.

## 10. Skill edits of the ab4ca52 run
- `references/ios.md`: master-only `CYLNetworkEngine` / `CYLCurl`, trait choice, wrapper example (not compiled), HTTPDNS, unsupported list, Swift tools 6.1; the old "Not available" section scoped to Cronet.
- `references/webview-proxy.md`: the proxy is separate from both engines; tools 6.1 on `master`.
- The same file: the "from 0.2.0" prose now says 0.3.0; the engine example pins commit 4135ac9 with `revision:` (the iOS sources and `Package.swift` there equal those of ab4ca52; only two test files differ).
