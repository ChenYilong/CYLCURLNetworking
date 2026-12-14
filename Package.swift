// swift-tools-version:5.6
import PackageDescription

let package = Package(
    name: "Cronet",
    platforms: [.iOS(.v12), .macOS(.v10_15)],
    products: [
        .library(name: "Cronet", targets: ["Cronet"]),
        .library(name: "CYLCronet", targets: ["CYLCronet"]),
        // Local CONNECT proxy for WKWebView HTTPDNS (iOS 17+ proxyConfigurations). No Cronet dependency.
        .library(name: "CYLLocalProxy", targets: ["CYLLocalProxy"]),
    ],
    targets: [
        .binaryTarget(name: "Cronet", path: "Binaries/ios/Cronet.xcframework"),
        .target(name: "CYLCronet", dependencies: ["Cronet"], path: "ios/Sources/CYLCronet"),
        .target(name: "CYLLocalProxy", path: "ios/Sources/CYLLocalProxy"),
        .testTarget(name: "CYLLocalProxyTests", dependencies: ["CYLLocalProxy"], path: "ios/Tests/CYLLocalProxyTests"),
    ]
)
