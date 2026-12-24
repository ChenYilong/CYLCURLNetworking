// swift-tools-version: 6.1

import PackageDescription

// The CylHttpClient channel (`cyl_http_client`) is off by default. To build it, set the environment variable
// CYL_NETWORKING_ENGINES to `libcurl` or `cronet` (the engine of the CYLCURLNetworking package trait) in the shell that
// runs `flutter build` or `flutter run`; nothing in the pub cache changes, so `flutter pub get` keeps it.
// CylCronetPlugin.register registers the channel when the target is present (`#if canImport`). SwiftPM caches the
// evaluated manifest: after you change the variable, run `flutter clean`.
// The engines are not in release 0.3.0, so with the variable set the package comes from a pinned commit of master
// (the merge of #29, #30 and #31 into the branch of PR #28: the engines, CYLBridgeClient, which only that branch has, and
// the host-mapping fix of PR #29).
let engines = Context.environment["CYL_NETWORKING_ENGINES"]?.lowercased() ?? ""
if !["", "libcurl", "cronet"].contains(engines) {
    fatalError("CYL_NETWORKING_ENGINES must be libcurl or cronet, not \(engines)")
}
let withEngines = !engines.isEmpty

let package = Package(
    name: "cyl_curl_networking",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "cyl-curl-networking", targets: ["cyl_curl_networking"] + (withEngines ? ["cyl_http_client"] : []))
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        // CYLCronet (a Swift wrapper) and Cronet.xcframework (Cronet iOS 154.0.8037.49).
        // Flutter links plugins into the app through symlinks, so a relative path to this repository is not used.
        withEngines
            // Replace the revision with the commit you tested.
            ? .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", revision: "bd8fc87e39d4d82e55985770e1bbb78dcbc2381d",
                       traits: [engines == "cronet" ? "Cronet" : "libcurl"])
            : .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", exact: "0.3.0"),
    ],
    targets: [
        .target(
            name: "cyl_curl_networking",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "CYLCronet", package: "CYLCURLNetworking"),
            ] + (withEngines ? ["cyl_http_client"] : []),
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ] + (withEngines ? [
        .target(
            name: "cyl_http_client",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "CYLBridgeClient", package: "CYLCURLNetworking"),
            ],
            path: "Engines/Sources/cyl_http_client",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ] : [])
)
