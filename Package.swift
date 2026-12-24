// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "CYLCURLNetworking",
    platforms: [.iOS(.v15), .macOS(.v10_15)],
    products: [
        // One entry over both engines; the trait picks the one built in (docs/Network-Engines.md).
        .library(name: "CYLNetworkEngine", targets: ["CYLNetworkEngine"]),
        // libcurl behind NSURLProtocol (modified from EMASCurl, Apache-2.0).
        .library(name: "CYLCurl", targets: ["CYLCurl"]),
        // An Alamofire-like API on Cronet, with per-request SNI mapping.
        .library(name: "CYLCURLNetworking", targets: ["CYLCURLNetworking"]),
        .library(name: "Cronet", targets: ["Cronet"]),
        .library(name: "CYLCronet", targets: ["CYLCronet"]),
        // Local CONNECT proxy for WKWebView HTTPDNS (iOS 17+ proxyConfigurations). No Cronet dependency.
        .library(name: "CYLLocalProxy", targets: ["CYLLocalProxy"]),
        // Shared by the React Native and Flutter bridges in packages/; its API is @_spi(CylBridge), not library API.
        .library(name: "CYLBridgeClient", targets: ["CYLBridgeClient"]),
    ],
    traits: [
        .default(enabledTraits: ["libcurl"]),
        .trait(name: "libcurl", description: "CYLNetworkEngine uses libcurl (the default)."),
        .trait(name: "Cronet", description: "CYLNetworkEngine uses Cronet: traits: [\"Cronet\"]."),
    ],
    targets: [
        .target(name: "CYLNetworkEngine", dependencies: [
            .target(name: "CYLCurl", condition: .when(traits: ["libcurl"])),
            .target(name: "CYLCronet", condition: .when(traits: ["Cronet"])),
        ], path: "ios/Sources/CYLNetworkEngine"),
        .binaryTarget(name: "libcurl", path: "Binaries/ios/libcurl-HTTP2.xcframework"),
        // Non-variadic wrappers for libcurl's variadic C functions, which Swift cannot call.
        .target(name: "CYLCurlShim", dependencies: ["libcurl"], path: "ios/Sources/CYLCurlShim"),
        .target(name: "CYLCurl", dependencies: ["libcurl", "CYLCurlShim"], path: "ios/Sources/CYLCurl",
                exclude: ["LICENSE-EMASCurl"], resources: [.copy("Resources/cacert.pem")],
                linkerSettings: [.linkedLibrary("z"), .linkedFramework("Security"),
                                 .linkedFramework("CoreTelephony"), .linkedFramework("NetworkExtension")]),
        .target(name: "CYLCURLNetworking", dependencies: [
            "CYLCronet",
            .target(name: "CYLCurl", condition: .when(traits: ["libcurl"])),
        ], path: "ios/Sources/CYLCURLNetworking"),
        .binaryTarget(name: "Cronet", path: "Binaries/ios/Cronet.xcframework"),
        .target(name: "CYLCronet", dependencies: ["Cronet"], path: "ios/Sources/CYLCronet"),
        .target(name: "CYLLocalProxy", path: "ios/Sources/CYLLocalProxy"),
        .target(name: "CYLBridgeClient", dependencies: ["CYLNetworkEngine", "CYLCronet"], path: "ios/Sources/CYLBridgeClient"),
        // Needs scripts/verify-ios/httpbin.py on port 8080 (verify-ios/unit.sh), or CYL_TEST_LIVE=1 for the internet.
        .testTarget(name: "CYLCurlTests", dependencies: ["CYLNetworkEngine", "CYLCurl"], path: "ios/Tests/CYLCurlTests"),
        // The Session API on both engines, against scripts/verify-ios/httpbin.py (verify-ios/unit.sh).
        .testTarget(name: "CYLSessionEngineTests", dependencies: ["CYLCURLNetworking", "CYLNetworkEngine", "CYLCurl"], path: "ios/Tests/CYLSessionEngineTests"),
        .testTarget(name: "CYLLocalProxyTests", dependencies: ["CYLLocalProxy"], path: "ios/Tests/CYLLocalProxyTests"),
    ],
    swiftLanguageModes: [.v5]
)
