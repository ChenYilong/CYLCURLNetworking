// swift-tools-version: 6.1
// UNVERIFIED. The same package as Package.swift plus the CylHttpClient channel. To use it, copy this file over
// Package.swift (the engines are not in release 0.3.0: pin a commit of master). CylCronetPlugin.register registers the
// handler when the `cyl_http_client` target is present (`#if canImport`), so the copy is the only step.
// Choose the engine with the CYLCURLNetworking trait: `libcurl` (default) or `Cronet`.
import PackageDescription

let package = Package(
    name: "cyl_curl_networking",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "cyl-curl-networking", targets: ["cyl_curl_networking", "cyl_http_client"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        // Replace the revision with the commit you tested; add `traits: ["Cronet"]` for Cronet.
        .package(url: "https://github.com/ChenYilong/CYLCURLNetworking.git", revision: "576267b50ca2304c90a2d0ac4948f8acd546fc1a"),
    ],
    targets: [
        .target(
            name: "cyl_curl_networking",
            dependencies: [
                "cyl_http_client",
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "CYLCronet", package: "CYLCURLNetworking"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "cyl_http_client",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "CYLNetworkEngine", package: "CYLCURLNetworking"),
            ],
            path: "Engines/Sources/cyl_http_client",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
