// swift-tools-version:5.6
import PackageDescription

let package = Package(
    name: "CYLCURLNetworking",
    platforms: [.iOS(.v15), .macOS(.v10_15)],
    products: [
        // An Alamofire-like API on Cronet, with per-request SNI mapping.
        .library(name: "CYLCURLNetworking", targets: ["CYLCURLNetworking"]),
        .library(name: "Cronet", targets: ["Cronet"]),
        .library(name: "CYLCronet", targets: ["CYLCronet"]),
        // Local CONNECT proxy for WKWebView HTTPDNS (iOS 17+ proxyConfigurations). No Cronet dependency.
        .library(name: "CYLLocalProxy", targets: ["CYLLocalProxy"]),
    ],
    targets: [
        .target(name: "CYLCURLNetworking", dependencies: ["CYLCronet"], path: "ios/Sources/CYLCURLNetworking"),
        .binaryTarget(name: "Cronet", path: "Binaries/ios/Cronet.xcframework"),
        .target(name: "CYLCronet", dependencies: ["Cronet"], path: "ios/Sources/CYLCronet"),
        .target(name: "CYLLocalProxy", path: "ios/Sources/CYLLocalProxy"),
        .testTarget(name: "CYLLocalProxyTests", dependencies: ["CYLLocalProxy"], path: "ios/Tests/CYLLocalProxyTests"),
    ]
)
