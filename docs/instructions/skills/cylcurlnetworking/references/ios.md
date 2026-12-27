# iOS (Swift Package Manager)

**Two generations.** Every release has `CYLCURLNetworking`, `CYLCronet`, `Cronet` and `CYLLocalProxy`. The engine switch, `CYLNetworkEngine` over libcurl or Cronet, is in release 1.101.2 and later (0.3.0 and older do not have it): see [Network engines](#network-engines-release-11012-and-later) below. Use it when the user asks for switchable engines or libcurl, and use the release number (see SKILL.md).

Full documents: [CYLCURLNetworking.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/CYLCURLNetworking.md) (Alamofire-style API), [cronet-ios.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/cronet-ios.md) (`CYLCronet`, the binary).

## Add the package

Xcode: File → Add Package Dependencies → `https://github.com/ChenYilong/CYLCURLNetworking.git`, dependency rule "Up to Next Minor Version" from 1.101.2 (see SKILL.md for the newest). In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", .upToNextMinor(from: "1.101.2")),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "CYLCURLNetworking", package: "CYLCURLNetworking"), // Alamofire-style API
        // or .product(name: "CYLCronet", package: "CYLCURLNetworking"),   // small request API
        // .product(name: "CYLLocalProxy", package: "CYLCURLNetworking"),  // WebView HTTPDNS, see webview-proxy.md
    ]),
]
```

- Swift tools: the manifest of release 1.101.2 and later declares `swift-tools-version:6.1`, so older toolchains cannot use it; the 0.3.0 manifest declares 5.6.
- iOS 15 or later. `Cronet.xcframework` is dynamic (about 20 MB in the repository); SPM embeds it. It has only `ios-arm64` and `ios-arm64_x86_64-simulator` slices: `Package.swift` also lists macOS 10.15, but there is no macOS build of Cronet, so `CYLCURLNetworking` and `CYLCronet` are for iOS. `CYLLocalProxy` has no Cronet dependency.
- The package clone includes the committed binaries; the first resolve takes a while.
- CocoaPods-only apps: there is no podspec for the native library. Add the Swift package in Xcode next to CocoaPods.

### Without the Xcode UI

Edit `<App>.xcodeproj/project.pbxproj`. All five are needed; use new 24-digit hexadecimal ids:

```
<REF> = {isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/ChenYilong/CYLCURLNetworking.git"; requirement = { kind = upToNextMinorVersion; minimumVersion = 1.101.2; }; };
<PRODUCT> = {isa = XCSwiftPackageProductDependency; package = <REF>; productName = CYLCURLNetworking; };
<FILE> = {isa = PBXBuildFile; productRef = <PRODUCT>; };
```

- `PBXProject`: add `<REF>` to `packageReferences`.
- The app's `PBXNativeTarget`: add `<PRODUCT>` to `packageProductDependencies`.
- The target's `PBXFrameworksBuildPhase`: add `<FILE>` to `files`. Without it the product is not linked.

Then resolve and commit the resulting `Package.resolved`:

```bash
xcodebuild -resolvePackageDependencies -project <App>.xcodeproj -scheme <App>
```

## Choose the API

**Alamofire-style (`CYLCURLNetworking`)** — for apps that use or want Alamofire's style. It does not depend on Alamofire. If the app already uses Alamofire, switching means changing `import Alamofire` to `import CYLCURLNetworking` where the supported subset is enough; check the support table in CYLCURLNetworking.md first (no `ServerTrustManager`, no HTTP cache, no WebSocket, no background downloads, no `EventMonitor`). Ask the user before replacing Alamofire.

```swift
import CYLCURLNetworking

let options = CYLCronetOptions()
options.hostMappings = ["api.example.com": "203.0.113.10"]   // engine-wide mapping
CYLCronet.start(options: options)

AF.request("https://api.example.com/user", parameters: ["id": 1])
    .validate()
    .responseDecodable(of: User.self) { response in print(response.result) }

// Response handlers: response, responseData, responseString, responseDecodable, and serializing… for async/await.

// Per request, curl style; never sent to the server. The text form headers: ["resolve": "host:port:IP"] works too:
AF.request("https://api.example.com/", headers: [.resolve(host: "api.example.com", ip: "203.0.113.10")])
```

`resolve` takes `host:port:IP` and `connectTo` takes `host:port:IP:ipPort`; any other shape fails the request with `NSURLErrorBadURL`. A request's rules are tried before the engine-wide mapping. `Session(configuration:)` takes a `SessionConfiguration` (`timeoutIntervalForRequest`, `httpAdditionalHeaders`, `httpShouldSetCookies`, `httpCookieStorage`), not a `URLSessionConfiguration`; the timeout is an idle timeout, 60 s by default. `upload(...)` returns a `DataRequest` (`UploadRequest` is an alias), bodies are held in memory, and `download` cannot resume.

`SessionConfiguration.engine` is `.cronet` by default; `.libcurl` is opt-in per `Session` and needs the `libcurl` trait (per-request `resolve` / `connectTo` are Cronet-only; no HTTP/3 with libcurl on iOS). **In 1.101.2 and later, not in 0.3.0.** A `.libcurl` session uses CYLCurl's default configuration: `CYLNetworkEngine.configure(_:)` (build with `libcurl` and not `Cronet`) or, in a build with both traits, `CYLCurlProtocol.setDefaultConfiguration(_:)` and its setters; a change made later applies to the next request. Its default connect timeout is 30 s unless one was set.

Per-request `resolve` / `connectTo` rules each get their own engine (8 cached), so prefer the engine-wide mapping when IPs change often. A network failure is `AFError.sessionTaskFailed(URLError)`; `URLError.chromiumErrorCode` gives Chromium's code.

**Small API (`CYLCronet`)** — the same calls as the other platforms:

```swift
import CYLCronet

let options = CYLCronetOptions()
options.hostMappings = ["api.example.com": "203.0.113.10"]
CYLCronet.start(options: options)

let task = CYLCronet.request(url: "https://api.example.com/ping", method: "GET", headers: nil, body: nil) { response, error in
    // response?.status, response?.headers, response?.body
}
CYLCronet.setHostMappings(["api.example.com": "203.0.113.11"])   // when HTTPDNS answers change
```

Objective-C: `@import CYLCronet;` with `startWithOptions:`, `setHostMappings:`, `requestWithURL:method:headers:body:completion:`.

`CYLCronetOptions` fields: `enableQuic`, `enableHttp2`, `enableBrotli` (all true by default), `userAgent` (default `Cronet/<version>`), `hostMappings`. `CYLCronet.engineVersion` is empty before the engine runs.

Behaviour to know:
- `request` returns a cancellable `CYLCronetTask`; before `start` it returns nil and `completion` gets an error in domain `CYLCronet`, code 1. `AF` requests do not need `start`: the first one starts Cronet with defaults, and a later `start(options:)` still replaces that engine. A second `start` after a real one does nothing.
- `setHostMappings` builds a new engine: running requests finish on the old one, later requests open new connections. It is ignored before `start`.
- An invalid mapping is dropped without an error: a host may only contain letters, digits, `.`, `-`, `*`, and an address only letters, digits, `.`, `:`, `[`, `]`. With `start(options:)` the engine then starts with no mapping at all.
- Errors are in `NSURLErrorDomain` (`-1202` certificate name mismatch, `-1003` resolve failure, `-999` cancelled, `-1001` no progress for 60 s); `userInfo[CYLCronet.netErrorKey]` holds Chromium's code.
- Cookies go to `HTTPCookieStorage.shared` and are sent back, redirects included. Redirects are followed. There is no HTTP cache.
- All-lower-case response header names (HTTP/2) are rewritten to the usual case (`Content-Type`).

## Network engines (release 1.101.2 and later)

Documents: [Network-Engines.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Network-Engines.md), [Network-Engine-Protocols.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/Network-Engine-Protocols.md). Needs Swift tools 6.1. The libcurl binary has iOS and iOS simulator slices only.

1. Pick the engine with a package trait, in the `dependencies` of a `Package.swift`:

```swift
// libcurl (the default trait)
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", from: "1.101.2"),
// or Cronet
.package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", from: "1.101.2", traits: ["Cronet"]),
```

2. Add the product `CYLNetworkEngine` to the target (`.product(name: "CYLNetworkEngine", package: "CYLCURLNetworking")`). Add `CYLCurl` as well only to call libcurl-specific API.

   In an app project without a `Package.swift`, the choice is the `traits` key of the package's `XCRemoteSwiftPackageReference` in `project.pbxproj`:

   ```
   isa = XCRemoteSwiftPackageReference;
   repositoryURL = "https://github.com/ChenYilong/CYLCURLNetworking.git";
   requirement = { kind = exactVersion; version = 1.101.2; };
   traits = (Cronet, );
   ```

   Run on 2026-12-25 (Xcode 27.2, a scratch app project with the released 1.101.2 and only the product `CYLNetworkEngine`, `xcodebuild build` for the iOS Simulator, arm64, Debug; the apps were not run). All four builds succeeded:

   | `traits` in `project.pbxproj` | What the app links |
   |---|---|
   | no key | libcurl, no Cronet |
   | `(Cronet, )` | Cronet (`Cronet.framework` embedded), no libcurl |
   | `(default, Cronet, )` | the same as `(Cronet, )`: `CYLCurl` was not compiled |
   | `()` | neither: no engine, `CYLNetworkEngine` uses plain `URLSession`, which only sends |

   Xcode 27.2's project library, called without a window, wrote `(default, Cronet, )` when `Cronet` was added to a project with no key, and kept an existing `(Cronet, )`. Where the Xcode window offers this choice was not tried, so add the key by editing the file.

3. Set up once at launch, then send. This example was compiled on 2026-12-25 against the released 1.101.2 in the app project above (its last statement wrapped in a function), with the default libcurl trait and with `traits = (Cronet, );`; it was not run. It uses only settings both engines accept:

```swift
import CYLNetworkEngine
import Foundation

final class HTTPDNS: CYLNetworkDNSResolving {
    // IPv4 and IPv6 literals for the host, or nil for the system DNS. Read a cache; do not block.
    func resolve(domain: String) -> [String]? { domain == "api.example.com" ? ["203.0.113.10"] : nil }
}

func setUpNetworking() throws {
    let engine = CYLNetworkEngine.current              // CYLCurlEngine or CYLCronetEngine
    let configuration = engine.makeConfiguration()     // start here: the engine's own defaults
    configuration.dnsResolver = HTTPDNS()
    try engine.configure(configuration)
}

// after setUpNetworking():
CYLNetworkEngine.data(for: URLRequest(url: URL(string: "https://api.example.com/user")!)) { data, status, error in
    // status is 0 when there is no response
}
```

With libcurl only, the app can also keep its own `URLSession` code: `try engine.install(into: sessionConfiguration, configuration: configuration)` before creating the session, or `try engine.registerSharedSession()` for `URLSession.shared` (it uses the configuration of `configure`).

**HTTPDNS.** The app supplies the answers through `dnsResolver`; TLS keeps the host name of the URL.
- libcurl: the mapping is a `CURLOPT_CONNECT_TO` entry for the request URL's host and port (it is part of the connection key, so it never reaches other clients; the Host header, SNI and certificate check keep the host name). Several addresses: the target is a generated name for that address list (the sorted list is hashed) and only that name gets a `CURLOPT_RESOLVE` entry, so libcurl still tries the next address. The resolver is **not used when the request goes through a proxy** (`proxyServer`, or the system proxy), nor for an IP literal. A redirect goes back to the URL loading system, so every hop asks the resolver; a client with a resolver, CA file or pinning key does not use the shared response cache.
- Cronet: `data(for:)` turns the answer into a `resolve` header for the URL's host (a `resolve` header the request already has is kept). The header has one entry per address, in the resolver's order, and the first matching rule wins, so put the preferred address first. Each new set of answers starts another Cronet engine (8 cached). Calls to `CYLCronet.request` or `AF` do not ask this resolver.

**libcurl defaults:** HTTP/2 (`.http3` falls back: the bundled libcurl is built without HTTP/3), connect timeout 2.5 s, gzip, redirects, HTTP cache (`URLCache.shared`), cookies in `HTTPCookieStorage.shared`, system proxy followed, errors logged with `NSLog`. Every request carries an `x-cylcurl-version` header. `domainAllowList` / `domainBlockList` match the host and its subdomains (`example.com` matches `www.example.com`, not `badexample.com`). A `.libcurl` `Session` fails a request the engine does not take (outside the allow list, on the deny list, interception off, or a system proxy with `isDisabledWhenUsingSystemProxy`) instead of sending it through the system loader.

**Cronet through the wrapper:**
- `configure(_:)` works once. A second call, or a call after Cronet already started (also by an `AF` request), throws `CYLNetworkEngineError.alreadyStarted`. Call it (or `CYLCronet.start(options:)`) before `data(for:)`.
- Default `httpVersion` is `.http2`, which turns QUIC off; set `.http3` for QUIC.
- `data(for:)` sends the URL, method, headers and `httpBody` only: `httpBodyStream`, `timeoutInterval` (the idle timeout stays 60 s) and `httpShouldHandleCookies` are ignored.

**What throws `CYLNetworkEngineError.unsupported` with Cronet:**
- `install(into:configuration:)`, `registerSharedSession()`, `setInterceptEnabled` (global and per request, `true` too), `setUploadProgress`;
- `setBuiltInCookieStorageEnabled(false)` (`true` is accepted), `setLogLevel` other than `.off`, `setLogHandler` with a handler (`nil` is accepted);
- `configure(_:)` with any of: a non-nil `connectTimeoutInterval`, `proxyServer`, `caFilePath`, `publicKeyPinningKeyPath`, `domainAllowList`, `domainBlockList`, `urlPathBlockList` or `transactionMetricsObserver`; gzip, redirects, certificate or domain-name verification switched off; `isDisabledWhenUsingSystemProxy` or `isCacheEnabled` switched on. A plain `CYLNetworkConfiguration()` therefore fails: use `makeConfiguration()`.

`CYLCURLNetworking` (the `AF` API) uses Cronet unless a `Session` sets `SessionConfiguration.engine = .libcurl` (needs the `libcurl` trait, on by default); a `.libcurl` session follows `CYLNetworkEngine.configure(_:)`.

## Not available

These apply to the Cronet APIs (`CYLCURLNetworking`, `CYLCronet`), which are all that 0.3.0 and older have; the libcurl engine of 1.101.2 and later has `URLSession` integration, public key pinning and a cache.

- There is no `URLSession` integration (`install(into:)` was removed with Cronet 107). An app's existing `URLSession` code, and CYLWebViewController's `sessionConfigurationHandler`, cannot be switched to Cronet. Use the APIs above, or `CYLLocalProxy` for traffic that must stay on the system network stack.
- No certificate pinning.
