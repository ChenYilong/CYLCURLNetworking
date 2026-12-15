# iOS (Swift Package Manager)

Full documents: [CYLCURLNetworking.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/CYLCURLNetworking.md) (Alamofire-style API), [cronet-ios.md](https://github.com/ChenYilong/CYLCURLNetworking/blob/master/docs/cronet-ios.md) (`CYLCronet`, the binary).

## Add the package

Xcode: File → Add Package Dependencies → `https://github.com/ChenYilong/CYLCURLNetworking.git`, dependency rule "Up to Next Minor Version" from 0.2.0 (see SKILL.md for the newest; while the version is 0.x, a minor release may break the API). In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", .upToNextMinor(from: "0.2.0")),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "CYLCURLNetworking", package: "CYLCURLNetworking"), // Alamofire-style API
        // or .product(name: "CYLCronet", package: "CYLCURLNetworking"),   // small request API
        // .product(name: "CYLLocalProxy", package: "CYLCURLNetworking"),  // WebView HTTPDNS, see webview-proxy.md
    ]),
]
```

- iOS 15 or later. `Cronet.xcframework` is dynamic (about 20 MB in the repository); SPM embeds it.
- The package clone includes the committed binaries; the first resolve takes a while.
- CocoaPods-only apps: there is no podspec for the native library. Add the Swift package in Xcode next to CocoaPods.

### Without the Xcode UI

Edit `<App>.xcodeproj/project.pbxproj`. All five are needed; use new 24-digit hexadecimal ids:

```
<REF> = {isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/ChenYilong/CYLCURLNetworking.git"; requirement = { kind = upToNextMinorVersion; minimumVersion = 0.2.0; }; };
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

Behaviour to know:
- `request` returns a cancellable `CYLCronetTask`; before `start` it returns nil.
- Errors are in `NSURLErrorDomain` (`-1202` certificate name mismatch, `-1003` resolve failure, `-999` cancelled, `-1001` no progress for 60 s); `userInfo[CYLCronet.netErrorKey]` holds Chromium's code.
- Cookies go to `HTTPCookieStorage.shared` and are sent back, redirects included. Redirects are followed. There is no HTTP cache.
- All-lower-case response header names (HTTP/2) are rewritten to the usual case (`Content-Type`).

## Not available

- There is no `URLSession` integration (`install(into:)` was removed with Cronet 107). An app's existing `URLSession` code, and CYLWebViewController's `sessionConfigurationHandler`, cannot be switched to Cronet. Use the APIs above, or `CYLLocalProxy` for traffic that must stay on the system network stack.
- No certificate pinning.
