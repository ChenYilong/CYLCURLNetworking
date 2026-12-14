// swift-tools-version:5.6
//
// Cronet (Chromium network stack) for iOS, distributed as a binary XCFramework.
//
// The XCFramework zips are NOT stored in git: they are attached to this
// repository's GitHub Release `cronet-ios-<version>` and built by
// scripts/cronet-ios/package_prebuilt.py (the SHA-256 below is that script's
// output and must match the uploaded asset byte for byte).
//
// See docs/cronet-ios.md.

import PackageDescription

let cronetVersion = "107.0.5304.114"
let releaseBase = "https://github.com/ChenYilong/CYLCURLNetworking/releases/download/cronet-ios-\(cronetVersion)"

let package = Package(
    name: "Cronet",
    platforms: [
        .iOS(.v12),
    ],
    products: [
        // Dynamic framework (recommended): keeps BoringSSL and other Chromium
        // internals out of the app's global symbol namespace.
        .library(name: "Cronet", targets: ["Cronet"]),
    ],
    targets: [
        .binaryTarget(
            name: "Cronet",
            url: "\(releaseBase)/Cronet.xcframework.zip",
            checksum: "06dc00f4ad68cb61e86e43dd0ff9c0faeac9be226e15608541fd68507d793b34"
        ),
    ]
)
