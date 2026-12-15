# iOS (Swift Package Manager)

## Add the package

Xcode: File → Add Package Dependencies → `https://github.com/ChenYilong/CYLCURLNetworking.git`, rule "Branch" `claude/focused-hypatia-nx219r` (or the team's tag). Or in a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", branch: "claude/focused-hypatia-nx219r"),
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "CYLCronet", package: "CYLCURLNetworking"),      // native requests over Cronet 107
        .product(name: "CYLLocalProxy", package: "CYLCURLNetworking"),  // WebView HTTPDNS, see webview-proxy.md
    ]),
]
```

Products: `Cronet` (the raw `Cronet.xcframework`, dynamic, ~5.8 MB per device slice), `CYLCronet` (Objective-C wrapper, depends on Cronet), `CYLLocalProxy` (no Cronet). The package clones with the binaries (~40 MB of history); that is expected.

CocoaPods-only apps: there is no podspec for the native iOS library. Use SPM in Xcode alongside CocoaPods, or the `spm_dependency` approach in `packages/react-native/react-native-cyl-cronet.podspec`.

## Use CYLCronet

Swift:

```swift
import CYLCronet

let options = CYLCronetOptions()
options.hostMappings = ["api.example.com": "203.0.113.10"]   // first HTTPDNS answers
CYLCronet.start(options: options)                            // once, on the main thread

CYLCronet.request(url: "https://api.example.com/ping", method: "GET", headers: nil, body: nil) { response, error in
    // background queue; response?.status, response?.headers, response?.body
}

CYLCronet.setHostMappings(["api.example.com": "203.0.113.11"]) // when HTTPDNS answers change
```

Objective-C: `@import CYLCronet;` then `[CYLCronet startWithOptions:]`, `+setHostMappings:`, `+requestWithURL:method:headers:body:completion:`.

Existing `URLSession` code: after `start`, call `CYLCronet.install(into: configuration)` on the `URLSessionConfiguration` and build the session from it. Known gap: some delegate callbacks (upload progress) may not fire through Cronet's protocol.

### CYLWebViewController apps

CYLWebViewController's Ajax interception session can be switched to Cronet through `CYLJSBridgeConfig.sessionConfigurationHandler` (CYLWebViewController PR #16):

```swift
CYLJSBridgeConfig.sessionConfigurationHandler = { configuration in
    CYLCronet.install(into: configuration)
}
```

Set it after `CYLCronet.start` and before the first page loads. Cronet follows redirects itself, which bypasses CYLWebViewController's redirect handling (its issue #66); tell the user.

## Notes

- `setHostMappings` uses Cronet's `setHostResolverRulesForTesting:`, present in 107 but not a stable API.
- WKWebView traffic never goes through Cronet (WebKit runs in another process). Use `CYLLocalProxy` for that.
- Cronet 107 is the last iOS build Google published (see SKILL.md rules). Do not try to update it from Chromium source.
- The static `Binaries/ios/Cronet-Static.xcframework.zip` is not wired into SPM on purpose (BoringSSL symbol clashes). Only use it if the user asks.
