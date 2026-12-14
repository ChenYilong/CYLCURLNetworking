// swift-tools-version:5.6
//
// Cronet (Chromium network stack) for iOS, distributed as a binary XCFramework.
//
// The XCFramework is stored in this repository at Binaries/ios/Cronet.xcframework
// (Cronet 107.0.5304.114, repackaged from Google's official prebuilt builds by
// scripts/cronet-ios/package_prebuilt.py). See docs/cronet-ios.md.

import PackageDescription

let package = Package(
    name: "Cronet",
    platforms: [
        .iOS(.v12),
    ],
    products: [
        // Dynamic framework (recommended): keeps BoringSSL and other Chromium
        // internals out of the app's global symbol namespace.
        .library(name: "Cronet", targets: ["Cronet"]),
        // Objective-C wrapper with the API shared by all platforms (start, setHostMappings, request).
        .library(name: "CYLCronet", targets: ["CYLCronet"]),
    ],
    targets: [
        .binaryTarget(
            name: "Cronet",
            path: "Binaries/ios/Cronet.xcframework"
        ),
        .target(
            name: "CYLCronet",
            dependencies: ["Cronet"],
            path: "ios/Sources/CYLCronet"
        ),
    ]
)
