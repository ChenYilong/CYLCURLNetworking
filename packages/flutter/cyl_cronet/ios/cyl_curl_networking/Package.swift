// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "cyl_curl_networking",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "cyl-curl-networking", targets: ["cyl_curl_networking"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        // CYLCronet (a Swift wrapper) and Cronet.xcframework (Cronet iOS 154.0.8037.49).
        // Flutter links plugins into the app through symlinks, so a relative path to this repository is not used.
        .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", exact: "0.3.0"),
    ],
    targets: [
        .target(
            name: "cyl_curl_networking",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "CYLCronet", package: "CYLCURLNetworking"),
            ]
        )
    ]
)
